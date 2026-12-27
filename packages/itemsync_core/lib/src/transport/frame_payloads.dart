import 'dart:convert';
import 'dart:typed_data';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';

final class BlobChunkPayload {
  final BlobHash hash;
  final int offset;
  final Uint8List data;

  const BlobChunkPayload({required this.hash, required this.offset, required this.data});
}

/// 帧载荷编解码器（JSON 控制帧 + 二进制分块数据帧）。
abstract final class FramePayloads {
  static Uint8List encodeJson(Map<String, Object?> data) =>
      Uint8List.fromList(utf8.encode(jsonEncode(data)));

  static Map<String, dynamic> decodeJson(Uint8List payload) {
    final decoded = jsonDecode(utf8.decode(payload));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('frame payload must be a json object');
    }
    return decoded;
  }

  /// 构造客户端身份证明的待签名消息（绑定服务端证书指纹、随机 challenge 与组 ID）。
  static Uint8List buildAuthSignInput({
    required String serverFingerprint,
    required String challengeB64,
    required GroupId groupId,
  }) =>
      Uint8List.fromList(
        utf8.encode('itemsync-auth-v1\n$serverFingerprint\n$challengeB64\n${groupId.value}'),
      );

  static Uint8List encodeAuthChallenge({
    required String nonceB64,
    required String serverFingerprint,
  }) =>
      encodeJson({'nonce': nonceB64, 'serverFingerprint': serverFingerprint});

  static ({String nonceB64, String serverFingerprint}) decodeAuthChallenge(Uint8List payload) {
    final m = decodeJson(payload);
    return (
      nonceB64: _reqString(m, 'nonce'),
      serverFingerprint: _reqString(m, 'serverFingerprint'),
    );
  }

  static Uint8List encodeAuthProof({
    required GroupId groupId,
    required Uint8List certDer,
    required Uint8List signatureDer,
  }) =>
      encodeJson({
        'groupId': groupId.value,
        'certDer': base64Encode(certDer),
        'signature': base64Encode(signatureDer),
      });

  static ({GroupId groupId, Uint8List certDer, Uint8List signatureDer}) decodeAuthProof(
    Uint8List payload,
  ) {
    final m = decodeJson(payload);
    return (
      groupId: GroupId.parse(_reqString(m, 'groupId')),
      certDer: Uint8List.fromList(base64Decode(_reqString(m, 'certDer'))),
      signatureDer: Uint8List.fromList(base64Decode(_reqString(m, 'signature'))),
    );
  }

  static Uint8List encodeAuthResult({required bool ok, required bool trusted}) =>
      encodeJson({'ok': ok, 'trusted': trusted});

  static ({bool ok, bool trusted}) decodeAuthResult(Uint8List payload) {
    final m = decodeJson(payload);
    return (ok: _reqBool(m, 'ok'), trusted: _reqBool(m, 'trusted'));
  }

  static Uint8List encodeTrustStatusQuery(GroupId groupId) =>
      encodeJson({'groupId': groupId.value});

  static GroupId decodeTrustStatusQuery(Uint8List payload) =>
      GroupId.parse(_reqString(decodeJson(payload), 'groupId'));

  static Uint8List encodeTrustStatusReply({required GroupId groupId, required bool trusted}) =>
      encodeJson({'groupId': groupId.value, 'trusted': trusted});

  static ({GroupId groupId, bool trusted}) decodeTrustStatusReply(Uint8List payload) {
    final m = decodeJson(payload);
    return (groupId: GroupId.parse(_reqString(m, 'groupId')), trusted: _reqBool(m, 'trusted'));
  }

  static Uint8List encodePing(int nonce) => encodeJson({'nonce': nonce});
  static int decodePing(Uint8List payload) => _reqInt(decodeJson(payload), 'nonce');

  static Uint8List encodeError(ErrorCode code, String message) =>
      encodeJson({'code': code.name, 'message': message});

  static ({ErrorCode code, String message}) decodeError(Uint8List payload) {
    final m = decodeJson(payload);
    final rawCode = _reqString(m, 'code');
    final code = ErrorCode.values.firstWhere(
      (c) => c.name == rawCode,
      orElse: () => ErrorCode.unknown,
    );
    return (code: code, message: _reqString(m, 'message'));
  }

  static Uint8List encodeNotify({
    required SyncRunId runId,
    required GroupId groupId,
    required LogicalClock clock,
  }) =>
      encodeJson({
        'runId': runId.value,
        'groupId': groupId.value,
        'clock': clock.value,
      });

  static ({SyncRunId runId, GroupId groupId, LogicalClock clock}) decodeNotify(
    Uint8List payload,
  ) {
    final m = decodeJson(payload);
    return (
      runId: SyncRunId(_reqString(m, 'runId')),
      groupId: GroupId.parse(_reqString(m, 'groupId')),
      clock: LogicalClock(_reqInt(m, 'clock')),
    );
  }

  static Uint8List encodeNotifyAck({required SyncRunId runId, required bool accepted}) =>
      encodeJson({'runId': runId.value, 'accepted': accepted});

  static ({SyncRunId runId, bool accepted}) decodeNotifyAck(Uint8List payload) {
    final m = decodeJson(payload);
    return (runId: SyncRunId(_reqString(m, 'runId')), accepted: _reqBool(m, 'accepted'));
  }

  static Uint8List encodeManifestRequest(GroupId groupId) =>
      encodeJson({'groupId': groupId.value});

  static GroupId decodeManifestRequest(Uint8List payload) =>
      GroupId.parse(_reqString(decodeJson(payload), 'groupId'));

  static Uint8List encodeManifestPage(List<ManifestEntry> entries, {String? nextCursor}) =>
      encodeJson({
        'entries': entries.map(_entryToJson).toList(),
        if (nextCursor != null) 'nextCursor': nextCursor,
      });

  static ({List<ManifestEntry> entries, String? nextCursor}) decodeManifestPage(
    Uint8List payload,
  ) {
    final m = decodeJson(payload);
    final rawEntries = m['entries'];
    if (rawEntries is! List) throw const FormatException('missing entries array');
    final entries = rawEntries.map((e) {
      if (e is! Map<String, dynamic>) throw const FormatException('invalid manifest entry');
      return _entryFromJson(e);
    }).toList();
    return (entries: entries, nextCursor: m['nextCursor'] as String?);
  }

  static Uint8List encodeManifestEnd(int totalEntries) =>
      encodeJson({'totalEntries': totalEntries});

  static int decodeManifestEnd(Uint8List payload) {
    final total = _reqInt(decodeJson(payload), 'totalEntries');
    if (total < 0) throw FormatException('negative totalEntries: $total');
    return total;
  }

  static Uint8List encodeBlobGet(BlobHash hash, {int offset = 0}) =>
      encodeJson({'hash': hash.hex, 'offset': offset});

  static ({BlobHash hash, int offset}) decodeBlobGet(Uint8List payload) {
    final m = decodeJson(payload);
    final offset = _reqInt(m, 'offset');
    if (offset < 0) throw FormatException('negative blob offset: $offset');
    return (hash: BlobHash.parse(_reqString(m, 'hash')), offset: offset);
  }

  /// 二进制分块：`[hash: 64B ASCII][offset: 8B BE][data]`。
  static Uint8List encodeBlobChunk(BlobChunkPayload chunk) {
    final hashBytes = ascii.encode(chunk.hash.hex);
    final out = Uint8List(64 + 8 + chunk.data.length);
    out.setRange(0, 64, hashBytes);
    ByteData.sublistView(out).setInt64(64, chunk.offset, Endian.big);
    out.setRange(72, out.length, chunk.data);
    return out;
  }

  static BlobChunkPayload decodeBlobChunk(Uint8List payload) {
    if (payload.length <= 72) throw const FormatException('truncated blob chunk');
    final hash = BlobHash.parse(ascii.decode(payload.sublist(0, 64)));
    final offset = ByteData.sublistView(payload).getInt64(64, Endian.big);
    if (offset < 0) throw FormatException('negative chunk offset: $offset');
    return BlobChunkPayload(hash: hash, offset: offset, data: payload.sublist(72));
  }

  static Uint8List encodeBlobResult({
    required BlobHash hash,
    required bool ok,
    required int totalBytes,
    ErrorCode? errorCode,
  }) =>
      encodeJson({
        'hash': hash.hex,
        'ok': ok,
        'totalBytes': totalBytes,
        if (errorCode != null) 'errorCode': errorCode.name,
      });

  static ({BlobHash hash, bool ok, int totalBytes, ErrorCode? errorCode}) decodeBlobResult(
    Uint8List payload,
  ) {
    final m = decodeJson(payload);
    final rawErr = m['errorCode'] as String?;
    return (
      hash: BlobHash.parse(_reqString(m, 'hash')),
      ok: _reqBool(m, 'ok'),
      totalBytes: _reqInt(m, 'totalBytes'),
      errorCode: rawErr == null
          ? null
          : ErrorCode.values.firstWhere((c) => c.name == rawErr, orElse: () => ErrorCode.unknown),
    );
  }

  static Map<String, Object?> _entryToJson(ManifestEntry entry) => {
        'path': entry.path.value,
        'kind': entry.kind.name,
        if (entry.hash != null) 'hash': entry.hash!.hex,
        'size': entry.size,
        'mtime': entry.mtime.millisecondsSinceEpoch,
        'vector': entry.vector.toMap(),
        'deleted': entry.deleted,
      };

  static ManifestEntry _entryFromJson(Map<String, dynamic> m) {
    final rawVec = m['vector'];
    if (rawVec is! Map<String, dynamic>) throw const FormatException('missing vector');
    final vecMap = <NodeId, int>{};
    for (final e in rawVec.entries) {
      if (e.value is! int) throw const FormatException('vector counter must be int');
      vecMap[NodeId(e.key)] = e.value as int;
    }
    final rawHash = m['hash'] as String?;
    return ManifestEntry(
      path: LogicalPath(_reqString(m, 'path')),
      kind: ItemKind.values.byName(_reqString(m, 'kind')),
      hash: rawHash == null ? null : BlobHash.parse(rawHash),
      size: _reqInt(m, 'size'),
      mtime: DateTime.fromMillisecondsSinceEpoch(_reqInt(m, 'mtime'), isUtc: true),
      vector: VersionVector.of(vecMap),
      deleted: _reqBool(m, 'deleted'),
    );
  }

  static String _reqString(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v is! String) throw FormatException('missing string field: $key');
    return v;
  }

  static int _reqInt(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v is! int) throw FormatException('missing int field: $key');
    return v;
  }

  static bool _reqBool(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v is! bool) throw FormatException('missing bool field: $key');
    return v;
  }
}
