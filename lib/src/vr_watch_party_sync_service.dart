import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:vrlizate_commons/vrlizate_commons.dart';

/// Role of this device inside a LAN Watch Party session.
enum VrWatchPartyRole { idle, host, guest }

/// Immutable broadcast packet shared over LAN UDP between smartphones (mix of
/// `2D` visor and `1D` handheld) watching the same YouTube 360°/180° or Cinema
/// stream together.
class VrWatchPartyPacket {
  const VrWatchPartyPacket({
    required this.roomCode,
    required this.hostName,
    required this.mediaKind,
    required this.videoId,
    required this.title,
    required this.formatId,
    required this.playing,
    required this.positionSeconds,
    required this.sentAtMs,
    this.peerCount = 1,
  });

  final String roomCode;
  final String hostName;
  final String mediaKind;
  final String videoId;
  final String title;
  final String formatId;
  final bool playing;
  final double positionSeconds;
  final int sentAtMs;
  final int peerCount;

  /// Drift-compensated playback position at [nowMs] while playing.
  double effectivePositionSeconds({int? nowMs}) {
    if (!playing) return positionSeconds.clamp(0.0, 86400.0);
    final elapsed =
        ((nowMs ?? DateTime.now().millisecondsSinceEpoch) - sentAtMs) / 1000.0;
    final clampedElapsed = elapsed.clamp(0.0, 10.0);
    return (positionSeconds + clampedElapsed).clamp(0.0, 86400.0);
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'v': 1,
    'type': 'vrlizate_watch_party',
    'roomCode': roomCode,
    'hostName': hostName,
    'mediaKind': mediaKind,
    'videoId': videoId,
    'title': title,
    'formatId': formatId,
    'playing': playing,
    'positionSeconds': positionSeconds,
    'sentAtMs': sentAtMs,
    'peerCount': peerCount,
  };

  static VrWatchPartyPacket? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['type'] != 'vrlizate_watch_party') return null;
    final roomCode = raw['roomCode']?.toString().trim().toUpperCase() ?? '';
    final videoId = raw['videoId']?.toString().trim() ?? '';
    if (roomCode.length < 3 || roomCode.length > 8) return null;
    return VrWatchPartyPacket(
      roomCode: roomCode,
      hostName: raw['hostName']?.toString().trim().isNotEmpty == true
          ? raw['hostName']!.toString().trim()
          : 'Anfitrión VRlizate',
      mediaKind: raw['mediaKind']?.toString().trim() ?? 'youtube360',
      videoId: videoId,
      title: raw['title']?.toString().trim() ?? '',
      formatId: raw['formatId']?.toString().trim() ?? 'sphere360',
      playing: raw['playing'] == true,
      positionSeconds: (raw['positionSeconds'] is num)
          ? (raw['positionSeconds'] as num).toDouble()
          : 0.0,
      sentAtMs: (raw['sentAtMs'] is num)
          ? (raw['sentAtMs'] as num).toInt()
          : DateTime.now().millisecondsSinceEpoch,
      peerCount: (raw['peerCount'] is num)
          ? (raw['peerCount'] as num).toInt().clamp(1, 32)
          : 1,
    );
  }
}

/// Pluggable transport seam (production UDP broadcast vs deterministic test bus).
abstract class VrWatchPartyTransport {
  Stream<String> get incoming;
  Future<void> open();
  Future<void> broadcast(String payload);
  Future<void> close();
}

/// Real LAN UDP broadcast transport on port `41936`.
class UdpVrWatchPartyTransport implements VrWatchPartyTransport {
  UdpVrWatchPartyTransport({this.port = 41936});

  final int port;
  final StreamController<String> _incoming =
      StreamController<String>.broadcast();
  RawDatagramSocket? _socket;

  @override
  Stream<String> get incoming => _incoming.stream;

  @override
  Future<void> open() async {
    if (_socket != null) return;
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
      reusePort: !Platform.isWindows,
    );
    socket.broadcastEnabled = true;
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      try {
        final msg = utf8.decode(datagram.data, allowMalformed: true);
        if (!_incoming.isClosed) _incoming.add(msg);
      } catch (_) {}
    });
    _socket = socket;
  }

  @override
  Future<void> broadcast(String payload) async {
    final socket = _socket;
    if (socket == null) return;
    final data = utf8.encode(payload);
    try {
      socket.send(data, InternetAddress('255.255.255.255'), port);
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    _socket?.close();
    _socket = null;
    if (!_incoming.isClosed) await _incoming.close();
  }
}

/// Deterministic in-memory LAN bus for unit & widget tests.
class InMemoryVrWatchPartyBus {
  final List<InMemoryVrWatchPartyTransport> _peers = [];

  InMemoryVrWatchPartyTransport attachPeer() {
    final peer = InMemoryVrWatchPartyTransport(this);
    _peers.add(peer);
    return peer;
  }

  void _deliver(InMemoryVrWatchPartyTransport sender, String payload) {
    for (final peer in List<InMemoryVrWatchPartyTransport>.from(_peers)) {
      if (!identical(peer, sender)) {
        peer._receive(payload);
      }
    }
  }

  void _detach(InMemoryVrWatchPartyTransport peer) {
    _peers.remove(peer);
  }
}

class InMemoryVrWatchPartyTransport implements VrWatchPartyTransport {
  InMemoryVrWatchPartyTransport(this._bus);

  final InMemoryVrWatchPartyBus _bus;
  final StreamController<String> _incoming =
      StreamController<String>.broadcast(sync: true);
  bool _open = false;

  @override
  Stream<String> get incoming => _incoming.stream;

  @override
  Future<void> open() async {
    _open = true;
  }

  @override
  Future<void> broadcast(String payload) async {
    if (!_open) return;
    _bus._deliver(this, payload);
  }

  void _receive(String payload) {
    if (_open && !_incoming.isClosed) {
      _incoming.add(payload);
    }
  }

  @override
  Future<void> close() async {
    _open = false;
    _bus._detach(this);
    if (!_incoming.isClosed) await _incoming.close();
  }
}

/// Coordinates **LAN Watch Parties** across smartphones on the same Wi-Fi
/// (combining `2D` visor users and `1D` handheld friends in the same room).
class VrWatchPartySyncService extends ChangeNotifier with VrSintReactiveMixin {
  VrWatchPartySyncService({
    VrWatchPartyTransport? transport,
    this.broadcastInterval = const Duration(seconds: 2),
  }) : _transport = transport ?? UdpVrWatchPartyTransport();

  static const String _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const double seekDriftToleranceSeconds = 1.5;

  final VrWatchPartyTransport _transport;
  final Duration broadcastInterval;

  VrWatchPartyRole _role = VrWatchPartyRole.idle;
  String? _roomCode;
  String _hostName = 'Anfitrión VRlizate';
  VrWatchPartyPacket? _latestHostedState;
  VrWatchPartyPacket? _latestJoinedState;
  final Map<String, VrWatchPartyPacket> _discoveredRooms =
      <String, VrWatchPartyPacket>{};

  StreamSubscription<String>? _sub;
  Timer? _heartbeatTimer;
  bool _transportOpen = false;
  bool _disposed = false;

  void Function(VrWatchPartyPacket state)? onRemoteSync;

  VrWatchPartyRole get role => _role;
  String? get roomCode => _roomCode;
  bool get isActive => _role != VrWatchPartyRole.idle;
  bool get isHosting => _role == VrWatchPartyRole.host;
  bool get isGuest => _role == VrWatchPartyRole.guest;
  VrWatchPartyPacket? get latestJoinedState => _latestJoinedState;

  List<VrWatchPartyPacket> get discoveredRooms {
    final cutoffMs = DateTime.now().millisecondsSinceEpoch - 12000;
    _discoveredRooms.removeWhere((_, pkt) => pkt.sentAtMs < cutoffMs);
    return List<VrWatchPartyPacket>.unmodifiable(_discoveredRooms.values);
  }

  static String generateRoomCode([math.Random? rng]) {
    final r = rng ?? math.Random.secure();
    return List<String>.generate(
      4,
      (_) => _codeAlphabet[r.nextInt(_codeAlphabet.length)],
    ).join();
  }

  Future<bool> _ensureTransportOpen() async {
    if (_transportOpen) return true;
    try {
      await _transport.open();
      _sub = _transport.incoming.listen(_onIncomingPayload);
      _transportOpen = true;
      return true;
    } catch (error) {
      debugPrint('[VrWatchPartySync] LAN socket unavailable: $error');
      return false;
    }
  }

  /// Begins listening for active LAN Watch Party broadcasts on Wi-Fi.
  Future<bool> startDiscovery() => _ensureTransportOpen();

  /// Starts hosting a LAN Watch Party with [customCode] or a generated 4-char code.
  Future<String?> hostRoom({
    String? customCode,
    String hostName = 'Anfitrión VRlizate',
    String mediaKind = 'youtube360',
    String videoId = '',
    String title = '',
    String formatId = 'sphere360',
    bool playing = false,
    double positionSeconds = 0.0,
  }) async {
    final ok = await _ensureTransportOpen();
    if (!ok) return null;
    final cleanCode = (customCode?.trim().toUpperCase().isNotEmpty == true)
        ? customCode!.trim().toUpperCase()
        : generateRoomCode();
    _role = VrWatchPartyRole.host;
    _roomCode = cleanCode;
    _hostName = hostName;
    _latestJoinedState = null;

    await publishHostState(
      mediaKind: mediaKind,
      videoId: videoId,
      title: title,
      formatId: formatId,
      playing: playing,
      positionSeconds: positionSeconds,
    );

    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(broadcastInterval, (_) {
      final current = _latestHostedState;
      if (current == null || _role != VrWatchPartyRole.host) return;
      final refreshed = VrWatchPartyPacket(
        roomCode: current.roomCode,
        hostName: current.hostName,
        mediaKind: current.mediaKind,
        videoId: current.videoId,
        title: current.title,
        formatId: current.formatId,
        playing: current.playing,
        positionSeconds: current.effectivePositionSeconds(),
        sentAtMs: DateTime.now().millisecondsSinceEpoch,
        peerCount: current.peerCount,
      );
      _latestHostedState = refreshed;
      unawaited(_transport.broadcast(jsonEncode(refreshed.toJson())));
    });
    notifyListeners();
    return cleanCode;
  }

  /// Publishes an immediate state update from the host (new video, play/pause, seek).
  Future<void> publishHostState({
    String mediaKind = 'youtube360',
    required String videoId,
    required String title,
    required String formatId,
    required bool playing,
    required double positionSeconds,
  }) async {
    if (_role != VrWatchPartyRole.host || _roomCode == null) return;
    final packet = VrWatchPartyPacket(
      roomCode: _roomCode!,
      hostName: _hostName,
      mediaKind: mediaKind,
      videoId: videoId,
      title: title,
      formatId: formatId,
      playing: playing,
      positionSeconds: positionSeconds,
      sentAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _latestHostedState = packet;
    await _transport.broadcast(jsonEncode(packet.toJson()));
  }

  /// Joins an active LAN Watch Party room by its 4-character [code].
  Future<bool> joinRoom(String code) async {
    final normalized = code.trim().toUpperCase();
    if (normalized.length < 3) return false;
    final ok = await _ensureTransportOpen();
    if (!ok) return false;
    _heartbeatTimer?.cancel();
    _role = VrWatchPartyRole.guest;
    _roomCode = normalized;
    _latestHostedState = null;

    final cached = _discoveredRooms[normalized];
    if (cached != null) {
      _latestJoinedState = cached;
      onRemoteSync?.call(cached);
    }
    notifyListeners();
    return true;
  }

  /// Leaves the current Watch Party (either host or guest).
  void leaveRoom() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _role = VrWatchPartyRole.idle;
    _roomCode = null;
    _latestHostedState = null;
    _latestJoinedState = null;
    notifyListeners();
  }

  void _onIncomingPayload(String raw) {
    if (_disposed) return;
    try {
      final decoded = jsonDecode(raw);
      final packet = VrWatchPartyPacket.tryFromJson(decoded);
      if (packet == null) return;
      if (_role == VrWatchPartyRole.host && packet.roomCode == _roomCode) {
        return;
      }
      _discoveredRooms[packet.roomCode] = packet;
      if (_role == VrWatchPartyRole.guest && packet.roomCode == _roomCode) {
        _latestJoinedState = packet;
        onRemoteSync?.call(packet);
      }
      notifyListeners();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _heartbeatTimer?.cancel();
    unawaited(_sub?.cancel());
    if (_transportOpen) {
      unawaited(_transport.close());
    }
    super.dispose();
  }
}
