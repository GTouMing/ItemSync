import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';

/// 节点自签名 X.509 证书与私钥身份（ECDSA P-256），对齐 Syncthing 证书即身份模型。
final class NodeIdentity {
  final Uint8List certDer;
  final Uint8List certPemBytes;
  final Uint8List keyPemBytes;
  final String fingerprint;
  final ECPrivateKey _privateKey;

  NodeIdentity._({
    required this.certDer,
    required this.certPemBytes,
    required this.keyPemBytes,
    required this.fingerprint,
    required ECPrivateKey privateKey,
  }) : _privateKey = privateKey;

  /// 从 `<dataDir>/identity/{cert.pem, key.pem}` 加载或首次生成并原子持久化。
  static Future<NodeIdentity> loadOrCreate(
    Directory dataDir, {
    required String commonName,
  }) async {
    final dir = Directory(p.join(dataDir.path, 'identity'));
    final certFile = File(p.join(dir.path, 'cert.pem'));
    final keyFile = File(p.join(dir.path, 'key.pem'));

    if (await certFile.exists() && await keyFile.exists()) {
      final certPem = await certFile.readAsString();
      final keyPem = await keyFile.readAsString();
      final certDer = _decodePem(certPem, 'CERTIFICATE');
      final keyDer = _decodePem(keyPem, 'PRIVATE KEY');
      final privKey = _parsePkcs8EcPrivateKey(keyDer);
      return NodeIdentity._(
        certDer: certDer,
        certPemBytes: Uint8List.fromList(utf8.encode(certPem)),
        keyPemBytes: Uint8List.fromList(utf8.encode(keyPem)),
        fingerprint: sha256.convert(certDer).toString().toLowerCase(),
        privateKey: privKey,
      );
    }

    final created = generate(commonName: commonName);
    await dir.create(recursive: true);
    await _writeAtomically(certFile, created.certPemBytes);
    await _writeAtomically(keyFile, created.keyPemBytes);
    return created;
  }

  /// 生成新的 ECDSA P-256 密钥对与自签名 X.509 v3 证书。
  static NodeIdentity generate({required String commonName, DateTime? now}) {
    final random = _createSecureRandom();
    final keyGen = ECKeyGenerator()
      ..init(ParametersWithRandom(ECKeyGeneratorParameters(ECCurve_secp256r1()), random));
    final pair = keyGen.generateKeyPair();
    final pub = pair.publicKey as ECPublicKey;
    final priv = pair.privateKey as ECPrivateKey;

    final pubPointBytes = _encodeUncompressedPoint(pub.Q!);
    final privKeyBytes = _bigIntToFixedBytes(priv.d!, 32);

    final pkcs8Der = _encodePkcs8EcPrivateKey(privKeyBytes, pubPointBytes);
    final certDer = _buildSelfSignedCertDer(
      commonName: commonName,
      priv: priv,
      pubPointBytes: pubPointBytes,
      now: (now ?? DateTime.now()).toUtc(),
    );

    final certPem = _encodePem('CERTIFICATE', certDer);
    final keyPem = _encodePem('PRIVATE KEY', pkcs8Der);

    return NodeIdentity._(
      certDer: certDer,
      certPemBytes: Uint8List.fromList(utf8.encode(certPem)),
      keyPemBytes: Uint8List.fromList(utf8.encode(keyPem)),
      fingerprint: sha256.convert(certDer).toString().toLowerCase(),
      privateKey: priv,
    );
  }

  /// 创建携带本机证书与私钥的 TLS [SecurityContext]。
  SecurityContext createSecurityContext() {
    final ctx = SecurityContext(withTrustedRoots: false);
    ctx.useCertificateChainBytes(certPemBytes);
    ctx.usePrivateKeyBytes(keyPemBytes);
    return ctx;
  }

  /// 使用本机 ECDSA P-256 私钥对消息做 RFC 6979 确定性 SHA-256 签名（DER 编码）。
  Uint8List sign(Uint8List message) {
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(_privateKey));
    final sig = signer.generateSignature(message) as ECSignature;
    return _derSequence([_derInteger(sig.r), _derInteger(sig.s)]);
  }

  /// 计算证书 DER 字节的 SHA-256 小写十六进制指纹。
  static String fingerprintOfDer(Uint8List certDer) =>
      sha256.convert(certDer).toString().toLowerCase();

  /// 从自签名 X.509 证书 DER 提取 P-256 公钥并验证 ECDSA-SHA256 DER 签名。
  static bool verifySignatureWithCertDer({
    required Uint8List certDer,
    required Uint8List message,
    required Uint8List signatureDer,
  }) {
    try {
      final pubKey = _extractEcPublicKeyFromCertDer(certDer);
      final sig = _decodeDerSignature(signatureDer);
      final verifier = ECDSASigner(SHA256Digest(), null)
        ..init(false, PublicKeyParameter<ECPublicKey>(pubKey));
      return verifier.verifySignature(message, sig);
    } catch (_) {
      return false;
    }
  }

  static Future<void> _writeAtomically(File target, Uint8List bytes) async {
    final tmp = File('${target.path}.tmp.${Random.secure().nextInt(1 << 30)}');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  static FortunaRandom _createSecureRandom() {
    final secure = Random.secure();
    final seed = Uint8List.fromList(List<int>.generate(32, (_) => secure.nextInt(256)));
    return FortunaRandom()..seed(KeyParameter(seed));
  }

  static Uint8List _encodeUncompressedPoint(ECPoint point) {
    final x = _bigIntToFixedBytes(point.x!.toBigInteger()!, 32);
    final y = _bigIntToFixedBytes(point.y!.toBigInteger()!, 32);
    final out = Uint8List(65);
    out[0] = 0x04;
    out.setRange(1, 33, x);
    out.setRange(33, 65, y);
    return out;
  }

  static Uint8List _bigIntToFixedBytes(BigInt value, int length) {
    final out = Uint8List(length);
    var v = value;
    for (var i = length - 1; i >= 0; i--) {
      out[i] = (v & BigInt.from(0xff)).toInt();
      v >>= 8;
    }
    return out;
  }

  static Uint8List _encodePkcs8EcPrivateKey(Uint8List privBytes, Uint8List pubPointBytes) {
    final ecPrivateKey = _derSequence([
      _derInteger(BigInt.one),
      _derOctetString(privBytes),
      _derContextExplicit(1, _derBitString(pubPointBytes)),
    ]);
    final algId = _derSequence([
      _derOid([1, 2, 840, 10045, 2, 1]), // id-ecPublicKey
      _derOid([1, 2, 840, 10045, 3, 1, 7]), // prime256v1
    ]);
    return _derSequence([
      _derInteger(BigInt.zero),
      algId,
      _derOctetString(ecPrivateKey),
    ]);
  }

  static ECPrivateKey _parsePkcs8EcPrivateKey(Uint8List pkcs8Der) {
    final top = _readDerNode(pkcs8Der, 0);
    if (top.tag != 0x30) throw const FormatException('invalid PKCS#8 sequence');
    final children = _readDerChildren(pkcs8Der, top.contentOffset, top.contentEnd);
    if (children.length < 3 || children[2].tag != 0x04) {
      throw const FormatException('missing PKCS#8 privateKey octet string');
    }
    final innerBytes = pkcs8Der.sublist(children[2].contentOffset, children[2].contentEnd);
    final ecSeq = _readDerNode(innerBytes, 0);
    final ecChildren = _readDerChildren(innerBytes, ecSeq.contentOffset, ecSeq.contentEnd);
    if (ecChildren.length < 2 || ecChildren[1].tag != 0x04) {
      throw const FormatException('missing ECPrivateKey scalar');
    }
    final dBytes = innerBytes.sublist(ecChildren[1].contentOffset, ecChildren[1].contentEnd);
    return ECPrivateKey(_bytesToBigInt(dBytes), ECCurve_secp256r1());
  }

  static ECPublicKey _extractEcPublicKeyFromCertDer(Uint8List certDer) {
    final certSeq = _readDerNode(certDer, 0);
    final certChildren = _readDerChildren(certDer, certSeq.contentOffset, certSeq.contentEnd);
    final tbs = certChildren[0];
    final tbsChildren = _readDerChildren(certDer, tbs.contentOffset, tbs.contentEnd);
    // TBSCertificate: [0]version, serial, sigAlg, issuer, validity, subject, spki, ...
    final spkiIndex = tbsChildren[0].tag == 0xA0 ? 6 : 5;
    final spki = tbsChildren[spkiIndex];
    final spkiChildren = _readDerChildren(certDer, spki.contentOffset, spki.contentEnd);
    final bitString = spkiChildren[1];
    if (bitString.tag != 0x03 || bitString.contentLength != 66) {
      throw const FormatException('unexpected EC public key bit string');
    }
    final unused = certDer[bitString.contentOffset];
    if (unused != 0) throw const FormatException('unexpected unused bits in public key');
    final pointBytes = certDer.sublist(bitString.contentOffset + 1, bitString.contentEnd);
    final curve = ECCurve_secp256r1();
    final q = curve.curve.decodePoint(pointBytes);
    if (q == null) throw const FormatException('invalid EC public key point');
    return ECPublicKey(q, curve);
  }

  static ECSignature _decodeDerSignature(Uint8List sigDer) {
    final seq = _readDerNode(sigDer, 0);
    if (seq.tag != 0x30) throw const FormatException('invalid DER signature');
    final parts = _readDerChildren(sigDer, seq.contentOffset, seq.contentEnd);
    if (parts.length != 2 || parts[0].tag != 0x02 || parts[1].tag != 0x02) {
      throw const FormatException('invalid ECDSA signature components');
    }
    final r = _bytesToBigInt(sigDer.sublist(parts[0].contentOffset, parts[0].contentEnd));
    final s = _bytesToBigInt(sigDer.sublist(parts[1].contentOffset, parts[1].contentEnd));
    return ECSignature(r, s);
  }

  static Uint8List _buildSelfSignedCertDer({
    required String commonName,
    required ECPrivateKey priv,
    required Uint8List pubPointBytes,
    required DateTime now,
  }) {
    final secure = Random.secure();
    final serialBytes = Uint8List.fromList(List<int>.generate(16, (_) => secure.nextInt(256)));
    serialBytes[0] &= 0x7f;
    if (serialBytes[0] == 0) serialBytes[0] = 1;
    final serial = _bytesToBigInt(serialBytes);

    final sigAlgId = _derSequence([
      _derOid([1, 2, 840, 10045, 4, 3, 2]), // ecdsa-with-SHA256
    ]);
    final name = _derSequence([
      _derSet([
        _derSequence([
          _derOid([2, 5, 4, 3]), // CN
          _derUtf8String(commonName),
        ]),
      ]),
    ]);
    final notBefore = now.subtract(const Duration(days: 1));
    final notAfter =
        DateTime.utc(now.year + 10, now.month, now.day, now.hour, now.minute, now.second);
    final validity = _derSequence([
      _derGeneralizedTime(notBefore),
      _derGeneralizedTime(notAfter),
    ]);
    final spki = _derSequence([
      _derSequence([
        _derOid([1, 2, 840, 10045, 2, 1]), // id-ecPublicKey
        _derOid([1, 2, 840, 10045, 3, 1, 7]), // prime256v1
      ]),
      _derBitString(pubPointBytes),
    ]);

    final extensions = _derContextExplicit(
      3,
      _derSequence([
        _derSequence([
          _derOid([2, 5, 29, 19]),
          _derBoolean(true),
          _derOctetString(_derSequence([_derBoolean(false)])),
        ]),
        _derSequence([
          _derOid([2, 5, 29, 15]),
          _derBoolean(true),
          _derOctetString(_derBitString(Uint8List.fromList([0xA0]), unusedBits: 5)),
        ]),
        _derSequence([
          _derOid([2, 5, 29, 37]),
          _derOctetString(_derSequence([
            _derOid([1, 3, 6, 1, 5, 5, 7, 3, 1]),
            _derOid([1, 3, 6, 1, 5, 5, 7, 3, 2]),
          ])),
        ]),
      ]),
    );

    final tbs = _derSequence([
      _derContextExplicit(0, _derInteger(BigInt.from(2))), // v3
      _derInteger(serial),
      sigAlgId,
      name,
      validity,
      name,
      spki,
      extensions,
    ]);

    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(priv));
    final sig = signer.generateSignature(tbs) as ECSignature;
    final sigDer = _derSequence([
      _derInteger(sig.r),
      _derInteger(sig.s),
    ]);

    return _derSequence([
      tbs,
      sigAlgId,
      _derBitString(sigDer),
    ]);
  }

  static BigInt _bytesToBigInt(Uint8List bytes) {
    var result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b);
    }
    return result;
  }

  static String _encodePem(String label, Uint8List der) {
    final b64 = base64Encode(der);
    final buf = StringBuffer('-----BEGIN $label-----\n');
    for (var i = 0; i < b64.length; i += 64) {
      buf.writeln(b64.substring(i, (i + 64).clamp(0, b64.length)));
    }
    buf.writeln('-----END $label-----');
    return buf.toString();
  }

  static Uint8List _decodePem(String pem, String label) {
    final lines = const LineSplitter()
        .convert(pem)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('-----BEGIN ') && !l.startsWith('-----END '))
        .join();
    if (lines.isEmpty) {
      throw FormatException('invalid PEM for $label');
    }
    return Uint8List.fromList(base64Decode(lines));
  }

  // --- 极简 ASN.1 DER 编解码器 ---

  static _DerNode _readDerNode(Uint8List bytes, int offset) {
    if (offset + 2 > bytes.length) throw const FormatException('truncated DER node');
    final tag = bytes[offset];
    final lenByte = bytes[offset + 1];
    int contentLen;
    int contentOffset;
    if ((lenByte & 0x80) == 0) {
      contentLen = lenByte;
      contentOffset = offset + 2;
    } else {
      final numOctets = lenByte & 0x7f;
      if (numOctets == 0 || numOctets > 4 || offset + 2 + numOctets > bytes.length) {
        throw const FormatException('invalid DER length');
      }
      contentLen = 0;
      for (var i = 0; i < numOctets; i++) {
        contentLen = (contentLen << 8) | bytes[offset + 2 + i];
      }
      contentOffset = offset + 2 + numOctets;
    }
    final contentEnd = contentOffset + contentLen;
    if (contentEnd > bytes.length) throw const FormatException('DER node exceeds buffer');
    return _DerNode(tag, contentOffset, contentLen, contentEnd);
  }

  static List<_DerNode> _readDerChildren(Uint8List bytes, int start, int end) {
    final nodes = <_DerNode>[];
    var pos = start;
    while (pos < end) {
      final node = _readDerNode(bytes, pos);
      nodes.add(node);
      pos = node.contentEnd;
    }
    return nodes;
  }

  static Uint8List _derTag(int tag, Uint8List content) {
    final lenBytes = _derLength(content.length);
    final out = Uint8List(1 + lenBytes.length + content.length);
    out[0] = tag;
    out.setRange(1, 1 + lenBytes.length, lenBytes);
    out.setRange(1 + lenBytes.length, out.length, content);
    return out;
  }

  static Uint8List _derLength(int length) {
    if (length < 0x80) return Uint8List.fromList([length]);
    final bytes = <int>[];
    var v = length;
    while (v > 0) {
      bytes.insert(0, v & 0xff);
      v >>= 8;
    }
    return Uint8List.fromList([0x80 | bytes.length, ...bytes]);
  }

  static Uint8List _derConcat(List<Uint8List> items) {
    final builder = BytesBuilder(copy: false);
    for (final item in items) {
      builder.add(item);
    }
    return builder.takeBytes();
  }

  static Uint8List _derSequence(List<Uint8List> items) => _derTag(0x30, _derConcat(items));
  static Uint8List _derSet(List<Uint8List> items) => _derTag(0x31, _derConcat(items));
  static Uint8List _derContextExplicit(int tagNo, Uint8List inner) => _derTag(0xA0 | tagNo, inner);
  static Uint8List _derBoolean(bool value) =>
      _derTag(0x01, Uint8List.fromList([value ? 0xff : 0x00]));
  static Uint8List _derOctetString(Uint8List bytes) => _derTag(0x04, bytes);
  static Uint8List _derUtf8String(String value) =>
      _derTag(0x0C, Uint8List.fromList(utf8.encode(value)));

  static Uint8List _derBitString(Uint8List bytes, {int unusedBits = 0}) {
    final out = Uint8List(bytes.length + 1);
    out[0] = unusedBits;
    out.setRange(1, out.length, bytes);
    return _derTag(0x03, out);
  }

  static Uint8List _derInteger(BigInt value) {
    if (value == BigInt.zero) return _derTag(0x02, Uint8List.fromList([0]));
    final bytes = <int>[];
    var v = value;
    while (v > BigInt.zero) {
      bytes.insert(0, (v & BigInt.from(0xff)).toInt());
      v >>= 8;
    }
    if ((bytes.first & 0x80) != 0) {
      bytes.insert(0, 0);
    }
    return _derTag(0x02, Uint8List.fromList(bytes));
  }

  static Uint8List _derOid(List<int> arcs) {
    final out = <int>[arcs[0] * 40 + arcs[1]];
    for (var i = 2; i < arcs.length; i++) {
      var v = arcs[i];
      if (v == 0) {
        out.add(0);
        continue;
      }
      final parts = <int>[];
      while (v > 0) {
        parts.insert(0, v & 0x7f);
        v >>= 7;
      }
      for (var j = 0; j < parts.length - 1; j++) {
        out.add(parts[j] | 0x80);
      }
      out.add(parts.last);
    }
    return _derTag(0x06, Uint8List.fromList(out));
  }

  static Uint8List _derGeneralizedTime(DateTime utc) {
    String p2(int n) => n.toString().padLeft(2, '0');
    final s = '${utc.year.toString().padLeft(4, '0')}'
        '${p2(utc.month)}${p2(utc.day)}${p2(utc.hour)}${p2(utc.minute)}${p2(utc.second)}Z';
    return _derTag(0x18, Uint8List.fromList(ascii.encode(s)));
  }
}

final class _DerNode {
  final int tag;
  final int contentOffset;
  final int contentLength;
  final int contentEnd;

  const _DerNode(this.tag, this.contentOffset, this.contentLength, this.contentEnd);
}
