import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/engine_calls.dart';
import '../api/engine_client.dart';

/// Tells the phone's Favourites widgets, tiles and device controls to read
/// the engine again when a favourite or its state changes: a device added,
/// starred or reordered (`device.changed`) or a device reporting a new
/// state (`device.stateChanged`). A burst of changes is one redraw.
class FavouriteWidgetRefresher {
  FavouriteWidgetRefresher(
    this._engine, {
    Future<void> Function()? refresh,
    this.settle = const Duration(milliseconds: 800),
  }) : _refresh = refresh ?? _platformRefresh;

  static const channelName = 'omniden/widgets';
  static const _channel = MethodChannel(channelName);

  /// The events after which the widgets read the engine again.
  static const events = {EngineCalls.stateChangedEvent, 'device.changed'};

  final EngineClient _engine;
  final Future<void> Function() _refresh;

  /// How long a burst of changes waits before one redraw.
  final Duration settle;

  StreamSubscription<Map<String, Object?>>? _sub;
  Timer? _pending;

  static Future<void> _platformRefresh() async {
    try {
      await _channel.invokeMethod<void>('refresh');
    } on MissingPluginException {
      // No widgets on this platform.
    } on PlatformException catch (e) {
      debugPrint('Omni Den widgets not refreshed: ${e.message}');
    }
  }

  void start() {
    _sub ??= _engine.events.listen((e) {
      if (!events.contains(e['event'])) return;
      _pending?.cancel();
      _pending = Timer(settle, () => unawaited(_refresh()));
    });
    // The engine just started: draw what it holds now.
    unawaited(_refresh());
  }

  Future<void> stop() async {
    _pending?.cancel();
    _pending = null;
    await _sub?.cancel();
    _sub = null;
  }
}
