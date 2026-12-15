/// Where the simulation runs: a background isolate in the app, so the
/// screen keeps its frame rate, or the screen's own isolate in tests.
library;

import 'dart:async';
import 'dart:isolate';

import 'sim_core.dart';

/// Runs a [SimCore] somewhere and passes commands in and frames out. A
/// frame comes at most once per screen frame, and only when something
/// changed.
abstract class SimHost {
  /// Frames, as [SimCore.frame] builds them.
  Stream<Map<String, Object?>> get frames;

  /// Set when the program could not start, with why.
  String? get failure;

  void send(Map<String, Object?> command);

  Future<void> dispose();
}

typedef SimHostFactory = SimHost Function(SimSource source);

/// How often the core runs a slice and how often it sends a frame.
const _sliceEvery = Duration(milliseconds: 4);
const _frameEvery = Duration(microseconds: 16667);

/// The app's host: the simulation runs in its own isolate.
class IsolateSimHost implements SimHost {
  IsolateSimHost(SimSource source) {
    unawaited(_start(source));
  }

  final _frames = StreamController<Map<String, Object?>>.broadcast();
  final _pending = <Map<String, Object?>>[];
  final _fromIsolate = ReceivePort();
  SendPort? _toIsolate;
  Isolate? _isolate;
  String? _failure;
  bool _disposed = false;

  @override
  Stream<Map<String, Object?>> get frames => _frames.stream;

  @override
  String? get failure => _failure;

  Future<void> _start(SimSource source) async {
    _fromIsolate.listen((m) {
      if (m is SendPort) {
        _toIsolate = m;
        _pending.forEach(m.send);
        _pending.clear();
      } else if (m is Map) {
        if (m['failure'] case final String why) _failure = why;
        if (!_frames.isClosed) _frames.add(m.cast<String, Object?>());
      }
    });
    try {
      _isolate = await Isolate.spawn(_main, (
        _fromIsolate.sendPort,
        source.circuit,
        source.hex,
        source.sketch,
        source.note,
      ), debugName: 'simulator');
      if (_disposed) _isolate?.kill(priority: Isolate.immediate);
    } on Object catch (e) {
      _failure = 'The simulator did not start: $e';
      _frames.add({'failure': _failure});
    }
  }

  @override
  void send(Map<String, Object?> command) {
    final port = _toIsolate;
    if (port == null) {
      _pending.add(command);
    } else {
      port.send(command);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _toIsolate?.send({'op': 'close'});
    _isolate?.kill();
    _fromIsolate.close();
    await _frames.close();
  }

  static void _main((SendPort, String, String?, String?, String?) args) {
    final (out, circuit, hex, sketch, note) = args;
    final SimCore core;
    try {
      core = SimCore(
        SimSource(circuit: circuit, hex: hex, sketch: sketch, note: note),
      );
    } on Object catch (e) {
      out.send({'failure': '$e'});
      return;
    }
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    final wall = Stopwatch()..start();
    var lastSlice = 0;
    var lastFrame = -_frameEvery.inMicroseconds;
    void tick() {
      final now = wall.elapsedMicroseconds;
      core.advance(now - lastSlice);
      lastSlice = now;
      if (now - lastFrame >= _frameEvery.inMicroseconds && core.hasNews) {
        lastFrame = now;
        out.send(core.frame());
      }
    }

    final timer = Timer.periodic(_sliceEvery, (_) => tick());
    inbox.listen((m) {
      if (m is! Map) return;
      if (m['op'] == 'close') {
        timer.cancel();
        inbox.close();
        unawaited(core.dispose());
        return;
      }
      final wasRunning = core.running;
      core.handle(m.cast<String, Object?>());
      if (!wasRunning && core.running) {
        // Start the clock afresh, so time spent paused is not caught up.
        lastSlice = wall.elapsedMicroseconds;
      }
      // A command answers at once, not at the next frame.
      lastFrame = wall.elapsedMicroseconds;
      out.send(core.frame());
    });
    out.send(core.frame());
  }
}

/// Runs the core on this isolate, a fixed slice of real time per timer
/// tick. Widget tests use it, where fake time drives the timer.
class LocalSimHost implements SimHost {
  LocalSimHost(SimSource source) {
    try {
      _core = SimCore(source);
    } on Object catch (e) {
      _failure = '$e';
    }
    _timer = Timer.periodic(_frameEvery, (_) => _tick());
    scheduleMicrotask(_emit);
  }

  SimCore? _core;
  String? _failure;
  late final Timer _timer;
  final _frames = StreamController<Map<String, Object?>>.broadcast();

  @override
  Stream<Map<String, Object?>> get frames => _frames.stream;

  @override
  String? get failure => _failure;

  void _tick() {
    final core = _core;
    if (core == null) return;
    core.advance(_frameEvery.inMicroseconds);
    if (core.hasNews) _emit();
  }

  void _emit() {
    if (_frames.isClosed) return;
    final core = _core;
    _frames.add(core == null ? {'failure': _failure} : core.frame());
  }

  @override
  void send(Map<String, Object?> command) {
    _core?.handle(command);
    // Problems and serial text arrive on the core's streams a microtask
    // later, so the answer waits for them.
    scheduleMicrotask(() => scheduleMicrotask(_emit));
  }

  @override
  Future<void> dispose() async {
    _timer.cancel();
    await _core?.dispose();
    await _frames.close();
  }
}
