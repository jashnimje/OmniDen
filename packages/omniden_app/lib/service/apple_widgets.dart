import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../api/engine_calls.dart';
import '../api/engine_client.dart';
import '../api/widget_calls.dart';

/// The Favourites widgets and system controls on iOS and macOS. The engine
/// runs inside the app there, so a widget cannot ask it anything: the app
/// writes what the widgets draw into the shared store (`setFavourites`),
/// and a tap on a widget queues its toggle there and opens the app, which
/// sends it (`takePending`).
///
/// What is written: Home's Favourites in Home's order (`favourites`), and
/// every device as a tile (`all`), so a widget given its own list can draw
/// any of them.
class AppleWidgets {
  AppleWidgets(
    this._engine, {
    this._channel = const MethodChannel(channelName),
    this._resumed,
    this.settle = const Duration(milliseconds: 800),
  });

  static const channelName = 'omniden/apple_widgets';

  /// The events after which the widgets draw again.
  static const events = {EngineCalls.stateChangedEvent, 'device.changed'};

  /// Starts it on iOS and macOS only. Elsewhere it does nothing.
  static AppleWidgets? startOnApple(EngineClient engine) {
    if (kIsWeb || !(Platform.isIOS || Platform.isMacOS)) return null;
    return AppleWidgets(engine)..start();
  }

  final EngineClient _engine;
  final MethodChannel _channel;
  final Stream<void>? _resumed;

  /// How long a burst of changes waits before one write.
  final Duration settle;

  StreamSubscription<Map<String, Object?>>? _sub;
  StreamSubscription<void>? _resumeSub;
  AppLifecycleListener? _lifecycle;
  Timer? _pending;
  Future<void> _last = Future<void>.value();

  void start() {
    // A widget tapped while the app is open queues its toggle and says so.
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'pendingChanged') unawaited(drain());
      return null;
    });
    _sub ??= _engine.events.listen((e) {
      if (!events.contains(e['event'])) return;
      _pending?.cancel();
      _pending = Timer(settle, () => unawaited(push()));
    });
    if (_resumed case final resumed?) {
      _resumeSub ??= resumed.listen((_) => unawaited(drain()));
    } else {
      _lifecycle ??= AppLifecycleListener(onResume: () => unawaited(drain()));
    }
    // The app just opened, perhaps from a widget tap: send what waits, then
    // draw what the engine holds.
    unawaited(drain());
  }

  Future<void> stop() async {
    _channel.setMethodCallHandler(null);
    _pending?.cancel();
    _pending = null;
    await _sub?.cancel();
    _sub = null;
    await _resumeSub?.cancel();
    _resumeSub = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  /// Writes Home's Favourites and every device for the widgets. One write
  /// at a time.
  Future<void> push() => _last = _last.then((_) => _push());

  Future<void> _push() async {
    final favourites = await _engine.call(
      WidgetCalls.favouriteTiles,
      WidgetCalls.tilesArgs(),
    );
    if (favourites['ok'] != true) return;
    final devices = await _engine.call(EngineCalls.deviceList);
    final ids = [
      for (final d in (devices['devices'] as List? ?? const []))
        if (d is Map && d['id'] is String) d['id'] as String,
    ];
    final all = ids.isEmpty
        ? const <String, Object?>{'tiles': <Object?>[]}
        : await _engine.call(
            WidgetCalls.favouriteTiles,
            WidgetCalls.tilesArgs(ids: ids),
          );
    await _invoke('setFavourites', {
      'favourites': favourites['tiles'] ?? const <Object?>[],
      'all': all['tiles'] ?? const <Object?>[],
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Sends every toggle a widget queued, in the order they were tapped,
  /// then draws again. Only a request the system authenticated (a lock or
  /// a door, behind the phone's unlock) is sent as unlocked. One drain at
  /// a time, so a resume and a note together send each toggle once.
  Future<void> drain() => _draining = _draining.then((_) => _drain());

  Future<void> _draining = Future<void>.value();

  Future<void> _drain() async {
    final queued = await _invoke('takePending', null);
    if (queued is List) {
      for (final request in queued) {
        if (request is! Map || request['id'] is! String) continue;
        final on = request['on'];
        await _engine.call(
          WidgetCalls.favouriteToggle,
          WidgetCalls.toggleArgs(
            request['id'] as String,
            on: on is bool ? on : null,
            unlocked: request['authenticated'] == true,
          ),
        );
      }
    }
    await push();
  }

  Future<Object?> _invoke(String method, Object? args) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      // No widget extension on this build.
    } on PlatformException catch (e) {
      debugPrint('Omni Den widgets: ${e.message}');
    }
    return null;
  }
}
