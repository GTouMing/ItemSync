import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 纯 Dart PBKDF2-HMAC-SHA256 本机密码哈希与常量时间校验。
abstract final class LocalPassword {
  static const int _iterations = 100000;
  static const int _saltBytes = 16;
  static const int _keyBytes = 32;

  static String hash(String password, {int iterations = _iterations, Random? random}) {
    if (password.isEmpty) throw ArgumentError('password must not be empty');
    final rng = random ?? Random.secure();
    final salt = Uint8List.fromList(List<int>.generate(_saltBytes, (_) => rng.nextInt(256)));
    final derived = _pbkdf2(utf8.encode(password), salt, iterations, _keyBytes);
    return 'pbkdf2-sha256\$$iterations\$${base64UrlEncode(salt)}\$${base64UrlEncode(derived)}';
  }

  static bool verify(String password, String encodedHash) {
    if (password.isEmpty || encodedHash.isEmpty) return false;
    final parts = encodedHash.split(r'$');
    if (parts.length != 4 || parts[0] != 'pbkdf2-sha256') return false;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations <= 0) return false;
    try {
      final salt = base64Url.decode(parts[2]);
      final expected = base64Url.decode(parts[3]);
      final actual = _pbkdf2(utf8.encode(password), salt, iterations, expected.length);
      return _constantTimeEquals(actual, expected);
    } catch (_) {
      return false;
    }
  }

  static Uint8List _pbkdf2(List<int> password, List<int> salt, int iterations, int keyLength) {
    final hmac = Hmac(sha256, password);
    const hashLen = 32;
    final blocks = (keyLength + hashLen - 1) ~/ hashLen;
    final out = Uint8List(blocks * hashLen);

    for (var block = 1; block <= blocks; block++) {
      final blockBytes = Uint8List(salt.length + 4)..setAll(0, salt);
      ByteData.sublistView(blockBytes).setUint32(salt.length, block, Endian.big);

      var u = Uint8List.fromList(hmac.convert(blockBytes).bytes);
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < hashLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.setRange((block - 1) * hashLen, block * hashLen, t);
    }
    return Uint8List.sublistView(out, 0, keyLength);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
