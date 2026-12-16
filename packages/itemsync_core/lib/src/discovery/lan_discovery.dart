import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/identities.dart';

/// 局域网广播的节点通告（仅使用 `groupIds` 多组列表，最多 5 组）。
final class PeerAnnouncement {
  static const int maxGroups = 5;
  static const int protocolVersion = 1;

  final NodeId nodeId;
  final DeviceId deviceId;
  final String displayName;
  final Set<GroupId> groupIds;
  final String fingerprint;
  final int syncPort;
  final String host;

  PeerAnnouncement({
    required this.nodeId,
    required this.deviceId,
    required this.displayName,
    required Set<GroupId> groupIds,
    required this.fingerprint,
    required this.syncPort,
    required this.host,
  }) : groupIds = Set.unmodifiable(groupIds) {
    if (groupIds.isEmpty || groupIds.length > maxGroups) {
      throw ArgumentError('groupIds count must be 1..$maxGroups, got ${groupIds.length}');
    }
    if (syncPort <= 0 || syncPort > 65535) {
      throw ArgumentError('syncPort out of range: $syncPort');
    }
  }

  Map<String, Object?> toJson() => {
        'v': protocolVersion,
        'nodeId': nodeId.value,
        'deviceId': deviceId.value,
        'name': displayName,
        'groupIds': groupIds.map((g) => g.value).toList(),
        'fingerprint': fingerprint,
        'port': syncPort,
      };

  static PeerAnnouncement? tryParse(String raw, String sourceHost) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      if (map['v'] != protocolVersion) return null;
      final rawGroups = map['groupIds'];
      if (rawGroups is! List || rawGroups.isEmpty || rawGroups.length > maxGroups) return null;
      final groups = rawGroups.map((e) => GroupId.parse(e as String)).toSet();
      return PeerAnnouncement(
        nodeId: NodeId(map['nodeId'] as String),
        deviceId: DeviceId(map['deviceId'] as String),
        displayName: (map['name'] as String?) ?? (map['deviceId'] as String),
        groupIds: groups,
        fingerprint: map['fingerprint'] as String,
        syncPort: map['port'] as int,
        host: sourceHost,
      );
    } catch (_) {
      return null;
    }
  }
}

final class PeerPresence {
  final PeerAnnouncement peer;
  final DateTime lastSeen;

  const PeerPresence(this.peer, this.lastSeen);
}

/// 按同步组跟踪在线节点并自动淘汰超时离线节点。
final class PresenceTracker {
  final GroupId groupId;
  final NodeId localNodeId;
  final Duration ttl;
  final DateTime Function() _clock;
  final Map<String, PeerPresence> _byDevice = {};

  PresenceTracker({
    required this.groupId,
    required this.localNodeId,
    this.ttl = const Duration(seconds: 20),
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  void observe(PeerAnnouncement peer) {
    if (peer.nodeId == localNodeId) return;
    if (!peer.groupIds.contains(groupId)) {
      _byDevice.remove(peer.deviceId.value);
      return;
    }
    _byDevice[peer.deviceId.value] = PeerPresence(peer, _clock().toUtc());
  }

  List<PeerPresence> online() {
    final now = _clock().toUtc();
    _byDevice.removeWhere((_, p) => now.difference(p.lastSeen) > ttl);
    return List.unmodifiable(_byDevice.values);
  }
}

/// 基于 UDP 组播的纯 Dart 局域网节点发现（Android 端需配合原生 MulticastLock）。
final class LanDiscovery {
  static final InternetAddress multicastAddress = InternetAddress('239.255.77.77');
  static const int defaultPort = 47809;

  final int port;
  final Duration announceInterval;
  final void Function(PeerAnnouncement peer) onPeer;

  RawDatagramSocket? _socket;
  Timer? _timer;
  PeerAnnouncement? _self;

  LanDiscovery({
    this.port = defaultPort,
    this.announceInterval = const Duration(seconds: 5),
    required this.onPeer,
  });

  Future<void> start(PeerAnnouncement? selfAnnouncement) async {
    _self = selfAnnouncement;
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    try {
      socket.joinMulticast(multicastAddress);
    } on SocketException {
      // 部分无组播路由的测试环境允许退化为仅监听
    }
    _socket = socket;
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null) return;
      final peer = PeerAnnouncement.tryParse(utf8.decode(dg.data), dg.address.address);
      if (peer != null) onPeer(peer);
    });
    _broadcastNow();
    _timer = Timer.periodic(announceInterval, (_) => _broadcastNow());
  }

  void updateAnnouncement(PeerAnnouncement? next) {
    _self = next;
    _broadcastNow();
  }

  void _broadcastNow() {
    final current = _self;
    final socket = _socket;
    if (current == null || socket == null) return;
    final payload = utf8.encode(jsonEncode(current.toJson()));
    try {
      socket.send(payload, multicastAddress, port);
    } on SocketException {
      // 网络暂不可用时等待下一轮心跳
    }
  }

  Future<void> close() async {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
  }
}
