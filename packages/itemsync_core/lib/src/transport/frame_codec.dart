import 'dart:typed_data';

/// 精简后的二进制帧类型（移除已废弃的 pairingStatus 独立端点帧，新增通道绑定双向认证帧）。
enum FrameType {
  authChallenge(1),
  authProof(2),
  ping(3),
  pong(4),
  blobGet(5),
  blobChunk(6),
  blobResult(7),
  error(8),
  notify(9),
  notifyAck(10),
  manifestRequest(11),
  manifestPage(12),
  manifestEnd(13),
  authResult(14),
  trustStatusQuery(15),
  trustStatusReply(16);

  final int code;
  const FrameType(this.code);

  static FrameType fromCode(int code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    throw FormatException('unknown frame type code: $code');
  }
}

final class Frame {
  final FrameType type;
  final Uint8List payload;

  const Frame(this.type, this.payload);
}

/// 长度前缀二进制帧编解码器：
/// `[magic: 4B 'ISYN'][version: 1B][type: 1B][reserved: 2B][length: 4B BE][payload]`。
final class FrameCodec {
  static const int protocolVersion = 1;
  static const int headerLength = 12;
  static const int maxPayloadBytes = 4 * 1024 * 1024;
  static const List<int> _magic = [0x49, 0x53, 0x59, 0x4E]; // ISYN

  static Uint8List encode(Frame frame) {
    if (frame.payload.length > maxPayloadBytes) {
      throw ArgumentError('frame payload too large: ${frame.payload.length}');
    }
    final out = Uint8List(headerLength + frame.payload.length);
    final bd = ByteData.sublistView(out);
    for (var i = 0; i < 4; i++) {
      out[i] = _magic[i];
    }
    out[4] = protocolVersion;
    out[5] = frame.type.code;
    bd.setUint16(6, 0, Endian.big);
    bd.setUint32(8, frame.payload.length, Endian.big);
    out.setRange(headerLength, out.length, frame.payload);
    return out;
  }

  /// 将任意字节流解包为完整 [Frame] 流，正确处理粘包与半包。
  static Stream<Frame> decodeStream(Stream<List<int>> input) async* {
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in input) {
      if (chunk.isEmpty) continue;
      buffer.add(chunk);
      while (buffer.length >= headerLength) {
        final bytes = buffer.toBytes();
        for (var i = 0; i < 4; i++) {
          if (bytes[i] != _magic[i]) {
            throw const FormatException('invalid frame magic');
          }
        }
        final version = bytes[4];
        if (version != protocolVersion) {
          throw FormatException('unsupported protocol version: $version');
        }
        final type = FrameType.fromCode(bytes[5]);
        final bd = ByteData.sublistView(bytes);
        final payloadLen = bd.getUint32(8, Endian.big);
        if (payloadLen > maxPayloadBytes) {
          throw FormatException('frame payload exceeds limit: $payloadLen');
        }
        final totalLen = headerLength + payloadLen;
        if (bytes.length < totalLen) {
          buffer.clear();
          buffer.add(bytes);
          break;
        }
        final payload = Uint8List.fromList(bytes.sublist(headerLength, totalLen));
        buffer.clear();
        if (bytes.length > totalLen) {
          buffer.add(bytes.sublist(totalLen));
        }
        yield Frame(type, payload);
      }
    }
    if (buffer.length > 0) {
      throw const FormatException('truncated frame at end of stream');
    }
  }
}
