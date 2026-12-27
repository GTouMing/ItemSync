import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';
import '../security/node_identity.dart';
import '../store/blob_store.dart';
import '../sync/sync_engine.dart';
import 'frame_codec.dart';
import 'frame_payloads.dart';

typedef ManifestLookup = Future<List<ManifestEntry>> Function(GroupId groupId);
typedef NotifyCallback = void Function(GroupId groupId, SyncRunId runId, LogicalClock clock);
typedef PeerTrustCheck = bool Function(GroupId groupId, String peerFingerprint);

/// 计算 X.509 证书 DER 字节的 SHA-256 小写十六进制指纹（用于 TLS 指纹固定）。
String certificateFingerprint(X509Certificate cert) =>
    sha256.convert(cert.der).toString().toLowerCase();

/// 同步协议帧服务端：
/// - 启用 [NodeIdentity] 时使用 TLS 加密并通过 `AUTH_CHALLENGE` / `AUTH_PROOF` 完成通道绑定双向证书认证；
/// - 同步数据帧（`MANIFEST_REQUEST`、`BLOB_GET`、`NOTIFY`）严格校验对端证书指纹在当前组已受本机信任；
/// - `TRUST_STATUS_QUERY` 只读返回“本机是否信任该已认证对端”，不暴露同步清单与文件内容。
final class SyncTransportServer {
  static const int _pageSize = 500;
  static const int _chunkSize = 64 * 1024;

  final ManifestLookup _manifests;
  final BlobStore _blobs;
  final NotifyCallback? _onNotify;
  final PeerTrustCheck? _isPeerTrusted;
  final Random _random = Random.secure();

  final Set<Socket> _clients = {};
  NodeIdentity? _identity;
  ServerSocket? _tcpServer;
  SecureServerSocket? _tlsServer;

  SyncTransportServer({
    required ManifestLookup manifests,
    required BlobStore blobs,
    NotifyCallback? onNotify,
    PeerTrustCheck? isPeerTrusted,
  })  : _manifests = manifests,
        _blobs = blobs,
        _onNotify = onNotify,
        _isPeerTrusted = isPeerTrusted;

  int get port => _tlsServer?.port ?? _tcpServer?.port ?? 0;

  /// 启动监听；提供 [identity] 或 [securityContext] 时启用 TLS，否则使用普通 TCP（仅用于单元测试）。
  Future<int> start({
    InternetAddress? address,
    int port = 0,
    NodeIdentity? identity,
    SecurityContext? securityContext,
  }) async {
    final bindAddr = address ?? InternetAddress.loopbackIPv4;
    _identity = identity;
    final ctx = securityContext ?? identity?.createSecurityContext();
    if (ctx != null) {
      final server = await SecureServerSocket.bind(bindAddr, port, ctx);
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
    final session = _ClientSession(
      requiresAuth: _identity != null,
      challengeNonceB64: _identity == null ? null : _nextNonceB64(),
    );
    () async {
      try {
        if (session.requiresAuth) {
          _send(
            socket,
            Frame(
              FrameType.authChallenge,
              FramePayloads.encodeAuthChallenge(
                nonceB64: session.challengeNonceB64!,
                serverFingerprint: _identity!.fingerprint,
              ),
            ),
          );
        }
        await for (final frame in FrameCodec.decodeStream(socket)) {
          await _dispatch(socket, frame, session);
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

  Future<void> _dispatch(Socket socket, Frame frame, _ClientSession session) async {
    try {
      if (frame.type == FrameType.ping) {
        final nonce = FramePayloads.decodePing(frame.payload);
        _send(socket, Frame(FrameType.pong, FramePayloads.encodePing(nonce)));
        return;
      }

      if (frame.type == FrameType.authProof) {
        if (!session.requiresAuth || session.challengeNonceB64 == null) {
          _send(
            socket,
            Frame(FrameType.authResult, FramePayloads.encodeAuthResult(ok: true, trusted: true)),
          );
          return;
        }
        final proof = FramePayloads.decodeAuthProof(frame.payload);
        final signInput = FramePayloads.buildAuthSignInput(
          serverFingerprint: _identity!.fingerprint,
          challengeB64: session.challengeNonceB64!,
          groupId: proof.groupId,
        );
        final verified = NodeIdentity.verifySignatureWithCertDer(
          certDer: proof.certDer,
          message: signInput,
          signatureDer: proof.signatureDer,
        );
        if (!verified) {
          _send(
            socket,
            Frame(
              FrameType.error,
              FramePayloads.encodeError(ErrorCode.unauthorized, 'invalid client certificate proof'),
            ),
          );
          socket.destroy();
          return;
        }
        final clientFp = NodeIdentity.fingerprintOfDer(proof.certDer);
        session.authenticatedGroup = proof.groupId;
        session.peerFingerprint = clientFp;
        final trusted = _isPeerTrusted?.call(proof.groupId, clientFp) ?? true;
        session.trustedForGroup = trusted;
        _send(
          socket,
          Frame(FrameType.authResult, FramePayloads.encodeAuthResult(ok: true, trusted: trusted)),
        );
        return;
      }

      if (session.requiresAuth && session.peerFingerprint == null) {
        _send(
          socket,
          Frame(
            FrameType.error,
            FramePayloads.encodeError(ErrorCode.unauthorized, 'client authentication required'),
          ),
        );
        socket.destroy();
        return;
      }

      if (frame.type == FrameType.trustStatusQuery) {
        final groupId = FramePayloads.decodeTrustStatusQuery(frame.payload);
        if (session.requiresAuth && session.authenticatedGroup != groupId) {
          _send(
            socket,
            Frame(
              FrameType.error,
              FramePayloads.encodeError(ErrorCode.unauthorized, 'group mismatch on session'),
            ),
          );
          return;
        }
        final trusted = session.requiresAuth
            ? (_isPeerTrusted?.call(groupId, session.peerFingerprint!) ?? false)
            : true;
        _send(
          socket,
          Frame(
            FrameType.trustStatusReply,
            FramePayloads.encodeTrustStatusReply(groupId: groupId, trusted: trusted),
          ),
        );
        return;
      }

      // 所有同步数据帧均检查按组双向信任
      if (!_authorizeDataFrame(socket, session, _frameGroupId(frame))) {
        return;
      }

      switch (frame.type) {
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
          final totalSize = await _blobs.size(req.hash);
          if (totalSize == null) {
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
          await _streamBlobChunks(socket, req.hash, req.offset, totalSize);
          _send(
            socket,
            Frame(
              FrameType.blobResult,
              FramePayloads.encodeBlobResult(
                hash: req.hash,
                ok: true,
                totalBytes: totalSize,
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

  /// 按 64 KiB 流式读取并分块发送 Blob，避免大文件整块载入服务端内存。
  Future<void> _streamBlobChunks(
    Socket socket,
    BlobHash hash,
    int startOffset,
    int totalSize,
  ) async {
    final skipTarget = startOffset.clamp(0, totalSize);
    var skipped = 0;
    var offset = skipTarget;
    final pending = BytesBuilder(copy: false);

    await for (final chunk in _blobs.openRead(hash)) {
      var sliceStart = 0;
      if (skipped < skipTarget) {
        final needSkip = skipTarget - skipped;
        if (chunk.length <= needSkip) {
          skipped += chunk.length;
          continue;
        }
        sliceStart = needSkip;
        skipped = skipTarget;
      }

      if (sliceStart > 0) {
        pending.add(chunk.sublist(sliceStart));
      } else {
        pending.add(chunk);
      }

      while (pending.length >= _chunkSize) {
        final buf = pending.takeBytes();
        final piece = Uint8List.sublistView(buf, 0, _chunkSize);
        _send(
          socket,
          Frame(
            FrameType.blobChunk,
            FramePayloads.encodeBlobChunk(BlobChunkPayload(hash: hash, offset: offset, data: piece)),
          ),
        );
        offset += piece.length;
        if (buf.length > _chunkSize) {
          pending.add(Uint8List.sublistView(buf, _chunkSize));
        }
        await socket.flush();
      }
    }

    if (pending.length > 0) {
      final tail = pending.takeBytes();
      _send(
        socket,
        Frame(
          FrameType.blobChunk,
          FramePayloads.encodeBlobChunk(BlobChunkPayload(hash: hash, offset: offset, data: tail)),
        ),
      );
      await socket.flush();
    }
  }

  GroupId? _frameGroupId(Frame frame) {
    if (frame.type == FrameType.manifestRequest) {
      return FramePayloads.decodeManifestRequest(frame.payload);
    }
    if (frame.type == FrameType.notify) {
      return FramePayloads.decodeNotify(frame.payload).groupId;
    }
    return null;
  }

  bool _authorizeDataFrame(Socket socket, _ClientSession session, GroupId? requestedGroup) {
    if (!session.requiresAuth) return true;
    final boundGroup = session.authenticatedGroup;
    final fp = session.peerFingerprint;
    if (boundGroup == null || fp == null) {
      _send(
        socket,
        Frame(
          FrameType.error,
          FramePayloads.encodeError(ErrorCode.unauthorized, 'unauthenticated peer'),
        ),
      );
      return false;
    }
    if (requestedGroup != null && requestedGroup != boundGroup) {
      _send(
        socket,
        Frame(
          FrameType.error,
          FramePayloads.encodeError(ErrorCode.unauthorized, 'cross-group access denied'),
        ),
      );
      return false;
    }
    // 实时复查信任表，确保撤销信任立即生效
    final stillTrusted = _isPeerTrusted?.call(boundGroup, fp) ?? true;
    if (!stillTrusted) {
      _send(
        socket,
        Frame(
          FrameType.error,
          FramePayloads.encodeError(ErrorCode.unauthorized, 'peer is not trusted in group'),
        ),
      );
      return false;
    }
    return true;
  }

  String _nextNonceB64() {
    final bytes = Uint8List.fromList(List<int>.generate(32, (_) => _random.nextInt(256)));
    return base64UrlEncode(bytes);
  }

  static void _send(Socket socket, Frame frame) {
    socket.add(FrameCodec.encode(frame));
  }
}

final class _ClientSession {
  final bool requiresAuth;
  final String? challengeNonceB64;
  GroupId? authenticatedGroup;
  String? peerFingerprint;
  bool trustedForGroup = false;

  _ClientSession({required this.requiresAuth, required this.challengeNonceB64});
}

/// 跨 Socket 实现的 [RemotePeer]：
/// - 支持 TLS + 服务器证书指纹固定 + 基于私钥签名的通道绑定双向认证；
/// - `openBlob` 以真实异步流逐块产出数据，不把大文件整块缓存在内存中。
final class SocketRemotePeer implements RemotePeer {
  @override
  final NodeId nodeId;
  final Socket _socket;
  final Duration _timeout;

  Completer<({String nonceB64, String serverFingerprint})>? _challengeCompleter;
  Completer<({bool ok, bool trusted})>? _authResultCompleter;
  Completer<bool>? _trustStatusCompleter;

  Completer<List<ManifestEntry>>? _manifestCompleter;
  List<ManifestEntry> _manifestBuffer = [];

  StreamController<List<int>>? _blobController;
  BlobHash? _blobExpectedHash;
  Timer? _blobIdleTimer;

  bool _remoteTrustsUs = false;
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

  bool get remoteTrustsUs => _remoteTrustsUs;

  static Future<SocketRemotePeer> connect({
    required String host,
    required int port,
    required NodeId remoteNodeId,
    NodeIdentity? localIdentity,
    GroupId? groupId,
    SecurityContext? securityContext,
    String? expectedServerFingerprint,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final Socket socket;
    final ctx = securityContext ?? localIdentity?.createSecurityContext();
    if (ctx != null || expectedServerFingerprint != null) {
      final expected = expectedServerFingerprint?.trim().toLowerCase();
      socket = await SecureSocket.connect(
        host,
        port,
        context: ctx,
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

    final peer = SocketRemotePeer._(remoteNodeId, socket, timeout);
    if (localIdentity != null && groupId != null) {
      try {
        final serverCert = socket is SecureSocket ? socket.peerCertificate : null;
        if (serverCert == null) {
          throw const HandshakeException('missing TLS server certificate');
        }
        final actualServerFp = certificateFingerprint(serverCert);
        await peer._authenticate(
          localIdentity: localIdentity,
          groupId: groupId,
          actualServerFingerprint: actualServerFp,
        );
      } catch (_) {
        await peer.close();
        rethrow;
      }
    }
    return peer;
  }

  Future<void> _authenticate({
    required NodeIdentity localIdentity,
    required GroupId groupId,
    required String actualServerFingerprint,
  }) async {
    final challengeCompleter = Completer<({String nonceB64, String serverFingerprint})>();
    _challengeCompleter = challengeCompleter;
    final challenge = await challengeCompleter.future.timeout(_timeout);
    _challengeCompleter = null;

    if (challenge.serverFingerprint.toLowerCase() != actualServerFingerprint) {
      throw const HandshakeException('challenge server fingerprint does not match TLS certificate');
    }

    final signInput = FramePayloads.buildAuthSignInput(
      serverFingerprint: actualServerFingerprint,
      challengeB64: challenge.nonceB64,
      groupId: groupId,
    );
    final sig = localIdentity.sign(signInput);

    final resultCompleter = Completer<({bool ok, bool trusted})>();
    _authResultCompleter = resultCompleter;
    _socket.add(FrameCodec.encode(
      Frame(
        FrameType.authProof,
        FramePayloads.encodeAuthProof(
          groupId: groupId,
          certDer: localIdentity.certDer,
          signatureDer: sig,
        ),
      ),
    ));
    final result = await resultCompleter.future.timeout(_timeout);
    _authResultCompleter = null;
    if (!result.ok) {
      throw const HandshakeException('peer rejected client authentication');
    }
    _remoteTrustsUs = result.trusted;
  }

  bool get isConnected => !_closed;

  Future<bool> queryRemoteTrust(GroupId groupId) async {
    _ensureOpen();
    final completer = Completer<bool>();
    _trustStatusCompleter = completer;
    try {
      _socket.add(FrameCodec.encode(
        Frame(FrameType.trustStatusQuery, FramePayloads.encodeTrustStatusQuery(groupId)),
      ));
      final trusted = await completer.future.timeout(_timeout);
      _remoteTrustsUs = trusted;
      return trusted;
    } finally {
      _trustStatusCompleter = null;
    }
  }

  Future<void> sendNotify(GroupId groupId, SyncRunId runId, LogicalClock clock) async {
    _ensureOpen();
    _socket.add(FrameCodec.encode(
      Frame(
        FrameType.notify,
        FramePayloads.encodeNotify(runId: runId, groupId: groupId, clock: clock),
      ),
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

  /// 流式拉取远端 Blob，按 64 KiB 分块直接推送给下游消费者（避免大文件整块驻留内存）。
  @override
  Stream<List<int>> openBlob(BlobHash hash) {
    _ensureOpen();
    if (_blobController != null) {
      throw StateError('blob download already in flight');
    }
    late final StreamController<List<int>> controller;
    controller = StreamController<List<int>>(
      onListen: () {
        _blobExpectedHash = hash;
        _resetBlobIdleTimer();
        _socket.add(FrameCodec.encode(
          Frame(FrameType.blobGet, FramePayloads.encodeBlobGet(hash)),
        ));
      },
      onCancel: () {
        _clearBlobTransfer();
      },
    );
    _blobController = controller;
    return controller.stream;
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
      case FrameType.authChallenge:
        final c = _challengeCompleter;
        if (c != null && !c.isCompleted) {
          c.complete(FramePayloads.decodeAuthChallenge(frame.payload));
        }
      case FrameType.authResult:
        final c = _authResultCompleter;
        if (c != null && !c.isCompleted) {
          c.complete(FramePayloads.decodeAuthResult(frame.payload));
        }
      case FrameType.trustStatusReply:
        final reply = FramePayloads.decodeTrustStatusReply(frame.payload);
        final c = _trustStatusCompleter;
        if (c != null && !c.isCompleted) {
          c.complete(reply.trusted);
        }
      case FrameType.manifestPage:
        final page = FramePayloads.decodeManifestPage(frame.payload);
        _manifestBuffer.addAll(page.entries);
      case FrameType.manifestEnd:
        final total = FramePayloads.decodeManifestEnd(frame.payload);
        final c = _manifestCompleter;
        if (c == null || c.isCompleted) return;
        if (total != _manifestBuffer.length) {
          c.completeError(
            FormatException('manifest size mismatch: $total vs ${_manifestBuffer.length}'),
          );
        } else {
          c.complete(List.unmodifiable(_manifestBuffer));
        }
      case FrameType.blobChunk:
        final chunk = FramePayloads.decodeBlobChunk(frame.payload);
        final ctrl = _blobController;
        if (ctrl != null && !ctrl.isClosed && chunk.hash == _blobExpectedHash) {
          _resetBlobIdleTimer();
          ctrl.add(chunk.data);
        }
      case FrameType.blobResult:
        final res = FramePayloads.decodeBlobResult(frame.payload);
        final ctrl = _blobController;
        _clearBlobTransfer();
        if (ctrl == null || ctrl.isClosed) return;
        if (!res.ok) {
          ctrl.addError(FileSystemException('remote blob error: ${res.errorCode}', res.hash.hex));
        }
        ctrl.close();
      case FrameType.error:
        final err = FramePayloads.decodeError(frame.payload);
        _failPending(StateError('peer error ${err.code.name}: ${err.message}'));
      default:
        break;
    }
  }

  void _resetBlobIdleTimer() {
    _blobIdleTimer?.cancel();
    _blobIdleTimer = Timer(_timeout, () {
      final ctrl = _blobController;
      _clearBlobTransfer();
      if (ctrl != null && !ctrl.isClosed) {
        ctrl.addError(TimeoutException('blob transfer timed out', _timeout));
        ctrl.close();
      }
    });
  }

  void _clearBlobTransfer() {
    _blobIdleTimer?.cancel();
    _blobIdleTimer = null;
    _blobController = null;
    _blobExpectedHash = null;
  }

  void _ensureOpen() {
    if (_closed) throw const SocketException('remote peer is closed');
  }

  void _failPending(Object error) {
    if (_challengeCompleter != null && !_challengeCompleter!.isCompleted) {
      _challengeCompleter!.completeError(error);
    }
    if (_authResultCompleter != null && !_authResultCompleter!.isCompleted) {
      _authResultCompleter!.completeError(error);
    }
    if (_trustStatusCompleter != null && !_trustStatusCompleter!.isCompleted) {
      _trustStatusCompleter!.completeError(error);
    }
    if (_manifestCompleter != null && !_manifestCompleter!.isCompleted) {
      _manifestCompleter!.completeError(error);
    }
    final ctrl = _blobController;
    _clearBlobTransfer();
    if (ctrl != null && !ctrl.isClosed) {
      ctrl.addError(error);
      ctrl.close();
    }
  }
}
