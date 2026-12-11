import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'device.dart';
import 'device_service.dart';

/// Built-in driver id for the standalone Omni Den presence node.
const presenceDriverId = 'omniden_presence';

/// Default WebSocket push port on the Omni Den presence node.
const presencePushPort = 81;

/// Maps firmware WebSocket event names to manifest capability event keys.
const presenceEventMap = <String, String>{
  'MOTION_OCCUPIED': 'motion_occupied',
  'ROOM_EMPTY': 'room_empty',
  'AUTO_HOME': 'auto_home',
  'INTRUDER_ALERT': 'intruder_alert',
};

/// Opens a WebSocket connection to [url]. Tests override this to avoid real
/// sockets when needed.
typedef WebSocketConnect = Future<WebSocket> Function(String url);

/// Callback fired when a presence node pushes a named event over WebSocket.
typedef PresenceEventCallback = void Function(
  String deviceId,
  String eventKey,
  Map<String, Object?> payload,
);

/// Maintains persistent WebSocket connections (port 81) to added
/// `omniden_presence` nodes so motion, room-empty, auto-home and intruder
/// alerts update state and fire automation triggers immediately without polling.
class PresencePushManager {
  PresencePushManager({
    required this._devices,
    this.onEvent,
    this.port = presencePushPort,
    WebSocketConnect? connect,
    List<Duration>? backoffDelays,
  }) : _connect = connect ?? WebSocket.connect,
       _backoffDelays = backoffDelays ?? _defaultBackoff;

  static const _defaultBackoff = [
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
  ];

  final DeviceService _devices;
  final PresenceEventCallback? onEvent;
  final int port;
  final WebSocketConnect _connect;
  final List<Duration> _backoffDelays;

  final _clients = <String, _PresenceConnection>{};
  final _errors = StreamController<Object>.broadcast();
  var _stopped = false;

  /// Non-fatal connection or parse errors; never stop the manager.
  Stream<Object> get errors => _errors.stream;

  /// Watches every [omniden_presence] device in [devices].
  Future<void> watch(Iterable<Device> devices) async {
    if (_stopped) return;
    final wanted = {
      for (final d in devices)
        if (d.driverId == presenceDriverId) d.id: d,
    };
    for (final id in _clients.keys.toList()) {
      if (!wanted.containsKey(id)) remove(id);
    }
    for (final d in wanted.values) {
      await add(d);
    }
  }

  /// Starts or refreshes the WebSocket listener for [device].
  Future<void> add(Device device) async {
    if (_stopped || device.driverId != presenceDriverId) return;
    final existing = _clients[device.id];
    if (existing != null && existing.host == device.host) return;
    remove(device.id);
    final conn = _PresenceConnection(device.id, device.host);
    _clients[device.id] = conn;
    unawaited(_run(conn));
  }

  /// Stops watching [deviceId].
  void remove(String deviceId) {
    final conn = _clients.remove(deviceId);
    if (conn == null) return;
    conn.closed = true;
    conn.retry?.cancel();
    conn.retry = null;
    unawaited(conn.socket?.close().catchError((Object _) => null));
  }

  /// Closes all WebSocket connections and timers.
  Future<void> stop() async {
    _stopped = true;
    for (final id in _clients.keys.toList()) {
      remove(id);
    }
    await _errors.close();
  }

  Future<void> _run(_PresenceConnection conn) async {
    while (!_stopped && !conn.closed) {
      final latest = await _devices.device(conn.deviceId);
      if (_stopped || conn.closed || latest == null) {
        _clients.remove(conn.deviceId);
        return;
      }
      conn.host = latest.host;
      final url = 'ws://${conn.host}:$port';
      try {
        final ws = await _connect(url).timeout(const Duration(seconds: 5));
        if (_stopped || conn.closed) {
          await ws.close().catchError((Object _) => null);
          return;
        }
        conn.socket = ws;
        conn.failures = 0;
        await for (final frame in ws) {
          if (_stopped || conn.closed) break;
          if (frame is String) {
            await _handleFrame(conn.deviceId, frame);
          }
        }
      } on Object catch (e) {
        if (!_errors.isClosed) _errors.add(e);
      } finally {
        final ws = conn.socket;
        conn.socket = null;
        await ws?.close().catchError((Object _) => null);
      }
      if (_stopped || conn.closed) return;
      final delay =
          _backoffDelays[conn.failures.clamp(0, _backoffDelays.length - 1)];
      conn.failures++;
      final waited = Completer<void>();
      conn.retry = Timer(delay, () {
        if (!waited.isCompleted) waited.complete();
      });
      await waited.future;
      conn.retry = null;
    }
  }

  Future<void> _handleFrame(String deviceId, String raw) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final payload = Map<String, Object?>.from(decoded);
    if (payload.containsKey('mode') ||
        payload.containsKey('occupied') ||
        payload.containsKey('alarm')) {
      try {
        await _devices.applyPush(deviceId, payload);
      } on Object catch (e) {
        if (!_errors.isClosed) _errors.add(e);
      }
    }
    final rawEvent = payload['event'];
    if (rawEvent is String) {
      final eventKey = presenceEventMap[rawEvent];
      if (eventKey != null) {
        onEvent?.call(deviceId, eventKey, payload);
      }
    }
  }
}

class _PresenceConnection {
  _PresenceConnection(this.deviceId, this.host);

  final String deviceId;
  String host;
  WebSocket? socket;
  Timer? retry;
  var failures = 0;
  var closed = false;
}
