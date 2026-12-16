import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';
import '../store/blob_store.dart';
import '../sync/sync_engine.dart';
import 'frame_codec.dart';
import 'frame_payloads.dart';

typedef ManifestLookup = Future<List<ManifestEntry>> Function(GroupId groupId);
typedef NotifyCallback = void Function(GroupId groupId, SyncRunId runId, LogicalClock clock);

/// 计算 X.509 证书 DER 字节的 SHA-256 小写十六进制指纹（用于 TLS 指纹固定）。
String certificateFingerprint(X509Certificate cert) =>
    sha256.convert(cert.der).toString().toLowerCase();

/// 同步协议帧服务端：处理 `PING`、`MANIFEST_REQUEST`、`BLOB_GET` 与 `NOTIFY`。
final class SyncTransportServer {
  static const int _pageSize = 500;
  static const int _chunkSize = 64 * 1024;

  final ManifestLookup _manifests;
  final BlobStore _blobs;
  final NotifyCallback? _onNotify;
  final Set<Socket> _clients = {};
  ServerSocket? _tcpServer;
  SecureServerSocket? _tlsServer;

  SyncTransportServer({
    required ManifestLookup manifests,
    required BlobStore blobs,
    NotifyCallback? onNotify,
  })  : _manifests = manifests,
        _blobs = blobs,
        _onNotify = onNotify;

  int get port => _tlsServer?.port ?? _tcpServer?.port ?? 0;

  /// 启动监听；提供 [securityContext] 时启用 TLS，否则使用普通 TCP（便于本地测试）。
  Future<int> start({
    InternetAddress? address,
    int port = 0,
    SecurityContext? securityContext,
    bool requireClientCertificate = false,
  }) async {
    final bindAddr = address ?? InternetAddress.loopbackIPv4;
    if (securityContext != null) {
      final server = await SecureServerSocket.bind(
        bindAddr,
        port,
        securityContext,
        requestClientCertificate: requireClientCertificate,
      );
      _tlsServer = server;
      server.listen(_handleClient, onError: (_) {});
      return server.port;
    } else {
      final server = await ServerSocket.bind(bindAddr, port);
      _tcpServer = server;
      server.listen(_handleClient, onError: (_) {});
      return server.port;
    }
  }

  Future<void> close() async {
    for (final client in List<Socket>.from(_clients)) {
      try {
        client.destroy();
      } catch (_) {}
    }
    _clients.clear();
    await _tlsServer?.close();
    _tlsServer = null;
    await _tcpServer?.close();
    _tcpServer = null;
  }

  void _handleClient(Socket socket) {
    _clients.add(socket);
    () async {
      try {
        await for (final frame in FrameCodec.decodeStream(socket)) {
          await _dispatch(socket, frame);
        }
      } catch (_) {
        // 客户端断开或帧异常时关闭连接
      } finally {
        _clients.remove(socket);
        try {
          socket.destroy();
        } catch (_) {}
      }
    }();
  }

  Future<void> _dispatch(Socket socket, Frame frame) async {
    try {
      switch (frame.type) {
        case FrameType.ping:
          final nonce = FramePayloads.decodePing(frame.payload);
          _send(socket, Frame(FrameType.pong, FramePayloads.encodePing(nonce)));
        case FrameType.manifestRequest:
          final groupId = FramePayloads.decodeManifestRequest(frame.payload);
          final entries = await _manifests(groupId);
          for (var start = 0; start < entries.length; start += _pageSize) {
            final end = (start + _pageSize).clamp(0, entries.length);
            final page = entries.sublist(start, end);
            final nextCursor = end < entries.length ? page.last.path.value : null;
            _send(
              socket,
              Frame(
                FrameType.manifestPage,
                FramePayloads.encodeManifestPage(page, nextCursor: nextCursor),
              ),
            );
          }
          _send(socket, Frame(FrameType.manifestEnd, FramePayloads.encodeManifestEnd(entries.length)));
        case FrameType.blobGet:
          final req = FramePayloads.decodeBlobGet(frame.payload);
          if (!await _blobs.exists(req.hash)) {
            _send(
              socket,
              Frame(
                FrameType.blobResult,
                FramePayloads.encodeBlobResult(
                  hash: req.hash,
                  ok: false,
                  totalBytes: 0,
                  errorCode: ErrorCode.blobNotFound,
                ),
              ),
            );
            return;
          }
          final bytes = await _blobs.readBytes(req.hash);
          final startOffset = req.offset.clamp(0, bytes.length);
          for (var pos = startOffset; pos < bytes.length; pos += _chunkSize) {
            final end = (pos + _chunkSize).clamp(0, bytes.length);
            _send(
              socket,
              Frame(
                FrameType.blobChunk,
                FramePayloads.encodeBlobChunk(
                  BlobChunkPayload(
                    hash: req.hash,
                    offset: pos,
                    data: Uint8List.sublistView(bytes, pos, end),
                  ),
                ),
              ),
            );
          }
          _send(
            socket,
            Frame(
              FrameType.blobResult,
              FramePayloads.encodeBlobResult(
                hash: req.hash,
                ok: true,
                totalBytes: bytes.length,
              ),
            ),
          );
        case FrameType.notify:
          final notify = FramePayloads.decodeNotify(frame.payload);
          _onNotify?.call(notify.groupId, notify.runId, notify.clock);
          _send(
            socket,
            Frame(
              FrameType.notifyAck,
              FramePayloads.encodeNotifyAck(runId: notify.runId, accepted: true),
            ),
          );
        default:
          _send(
            socket,
            Frame(
              FrameType.error,
              FramePayloads.encodeError(ErrorCode.invalidRequest, 'unsupported frame ${frame.type}'),
            ),
          );
      }
    } catch (e) {
      _send(
        socket,
        Frame(FrameType.error, FramePayloads.encodeError(ErrorCode.transferFailed, e.toString())),
      );
    }
  }

  static void _send(Socket socket, Frame frame) {
    socket.add(FrameCodec.encode(frame));
  }
}

/// 跨 Socket 实现的 [RemotePeer]，支持可选 TLS + 证书指纹固定校验。
final class SocketRemotePeer implements RemotePeer {
  @override
  final NodeId nodeId;
  final Socket _socket;
  final Duration _timeout;

  Completer<List<ManifestEntry>>? _manifestCompleter;
  List<ManifestEntry> _manifestBuffer = [];

  Completer<Uint8List>? _blobCompleter;
  BytesBuilder? _blobBuffer;
  BlobHash? _blobExpectedHash;

  bool _closed = false;

  SocketRemotePeer._(this.nodeId, this._socket, this._timeout) {
    FrameCodec.decodeStream(_socket).listen(
      _onFrame,
      onError: (Object err) => _failPending(err),
      onDone: () {
        _closed = true;
        _failPending(const SocketException('peer connection closed'));
      },
    );
  }

  static Future<SocketRemotePeer> connect({
    required String host,
    required int port,
    required NodeId remoteNodeId,
    SecurityContext? securityContext,
    String? expectedServerFingerprint,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final Socket socket;
    if (securityContext != null || expectedServerFingerprint != null) {
      final expected = expectedServerFingerprint?.trim().toLowerCase();
      socket = await SecureSocket.connect(
        host,
        port,
        context: securityContext,
        timeout: timeout,
        onBadCertificate: (cert) {
          if (expected == null) return false;
          return certificateFingerprint(cert) == expected;
        },
      );
      if (expected != null && socket is SecureSocket) {
        final peerCert = socket.peerCertificate;
        if (peerCert == null || certificateFingerprint(peerCert) != expected) {
          socket.destroy();
          throw const HandshakeException('server certificate fingerprint mismatch');
        }
      }
    } else {
      socket = await Socket.connect(host, port, timeout: timeout);
    }
    return SocketRemotePeer._(remoteNodeId, socket, timeout);
  }

  bool get isConnected => !_closed;

  Future<void> sendNotify(GroupId groupId, SyncRunId runId, LogicalClock clock) async {
    _ensureOpen();
    _socket.add(FrameCodec.encode(
      Frame(FrameType.notify, FramePayloads.encodeNotify(runId: runId, groupId: groupId, clock: clock)),
    ));
    await _socket.flush();
  }

  @override
  Future<List<ManifestEntry>> manifest(GroupId groupId) async {
    _ensureOpen();
    if (_manifestCompleter != null) {
      throw StateError('manifest request already in flight');
    }
    final completer = Completer<List<ManifestEntry>>();
    _manifestCompleter = completer;
    _manifestBuffer = [];
    try {
      _socket.add(FrameCodec.encode(
        Frame(FrameType.manifestRequest, FramePayloads.encodeManifestRequest(groupId)),
      ));
      return await completer.future.timeout(_timeout);
    } finally {
      _manifestCompleter = null;
      _manifestBuffer = [];
    }
  }

  @override
  Stream<List<int>> openBlob(BlobHash hash) async* {
    final bytes = await _fetchBlob(hash);
    yield bytes;
  }

  Future<Uint8List> _fetchBlob(BlobHash hash) async {
    _ensureOpen();
    if (_blobCompleter != null) {
      throw StateError('blob download already in flight');
    }
    final completer = Completer<Uint8List>();
    _blobCompleter = completer;
    _blobBuffer = BytesBuilder(copy: false);
    _blobExpectedHash = hash;
    try {
      _socket.add(FrameCodec.encode(
        Frame(FrameType.blobGet, FramePayloads.encodeBlobGet(hash)),
      ));
      return await completer.future.timeout(_timeout);
    } finally {
      _blobCompleter = null;
      _blobBuffer = null;
      _blobExpectedHash = null;
    }
  }

  Future<void> close() async {
    _closed = true;
    _failPending(const SocketException('remote peer closed'));
    try {
      _socket.destroy();
    } catch (_) {}
  }

  void _onFrame(Frame frame) {
    switch (frame.type) {
      case FrameType.manifestPage:
        final page = FramePayloads.decodeManifestPage(frame.payload);
        _manifestBuffer.addAll(page.entries);
      case FrameType.manifestEnd:
        final total = FramePayloads.decodeManifestEnd(frame.payload);
        final c = _manifestCompleter;
        if (c == null || c.isCompleted) return;
        if (total != _manifestBuffer.length) {
          c.completeError(FormatException('manifest size mismatch: $total vs ${_manifestBuffer.length}'));
        } else {
          c.complete(List.unmodifiable(_manifestBuffer));
        }
      case FrameType.blobChunk:
        final chunk = FramePayloads.decodeBlobChunk(frame.payload);
        if (chunk.hash == _blobExpectedHash) {
          _blobBuffer?.add(chunk.data);
        }
      case FrameType.blobResult:
        final res = FramePayloads.decodeBlobResult(frame.payload);
        final c = _blobCompleter;
        if (c == null || c.isCompleted) return;
        if (!res.ok) {
          c.completeError(FileSystemException('remote blob error: ${res.errorCode}', res.hash.hex));
        } else {
          c.complete(_blobBuffer?.takeBytes() ?? Uint8List(0));
        }
      case FrameType.error:
        final err = FramePayloads.decodeError(frame.payload);
        _failPending(StateError('peer error ${err.code.name}: ${err.message}'));
      default:
        break;
    }
  }

  void _ensureOpen() {
    if (_closed) throw const SocketException('remote peer is closed');
  }

  void _failPending(Object error) {
    if (_manifestCompleter != null && !_manifestCompleter!.isCompleted) {
      _manifestCompleter!.completeError(error);
    }
    if (_blobCompleter != null && !_blobCompleter!.isCompleted) {
      _blobCompleter!.completeError(error);
    }
  }
}
