/// Where a session's [SessionCore] runs: on an isolate of its own, so a
/// busy loop never blocks the command table, or on the caller's isolate,
/// where a test's fake time drives it. Both run the same loop.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import '../../api/api_error.dart';
import 'session_core.dart';
import 'session_event.dart';
import 'session_spec.dart';

/// Told each batch of events a session's runner sends, in order.
typedef SessionEvents = void Function(List<Map<String, Object?>> events);

/// Runs one session and passes its operations in and its events out.
abstract interface class SessionRunner {
  /// The session's summary once it has loaded. Throws [ApiError] when the
  /// circuit or the program cannot run, with why.
  Future<Map<String, Object?>> get ready;

  /// Sends operation [op] and answers with the session's reply. Throws
  /// [ApiError] when the session cannot do it.
  Future<Map<String, Object?>> send(String op, Map<String, Object?> args);

  /// Stops the program and frees what the session holds.
  Future<void> close();
}

/// Makes a runner for [spec] that reports to [onEvents].
typedef SessionRunnerFactory = SessionRunner Function(
  SessionSpec spec,
  SessionEvents onEvents,
);

/// How often a session's isolate runs a slice of simulated time.
const _sliceEvery = Duration(milliseconds: 4);

/// The longest the events of a session wait before they go out when no
/// frames are asked for.
const _flushEveryUs = 50000;

/// How far a runner on the caller's isolate moves per timer tick: one
/// screen frame.
const _localTick = Duration(microseconds: 16667);

/// The loop both runners share: run a slice, then send the events and, at
/// the rate the subscriber asked for, a frame.
class _Loop {
  _Loop(this.core, this.post, {required this.minFlushUs});

  final SessionCore core;
  final SessionEvents post;

  /// The least time between two batches of events, so a busy program does
  /// not send a message for every character it prints.
  final int minFlushUs;
  int _nextFrameUs = 0;
  int _nextFlushUs = 0;

  void tick(int nowUs, int wallUs) {
    core.advance(wallUs);
    flush(nowUs);
  }

  int get _frameEveryUs => core.frames > 0 ? 1000000 ~/ core.frames : 0;

  /// The next time on a steady beat of [every] after [due], so a slice
  /// that lands late does not slow the rate. A beat from [now] when it has
  /// fallen behind.
  static int _beat(int due, int now, int every) {
    final next = due + every;
    return next <= now ? now + every : next;
  }

  void flush(int nowUs, {bool force = false}) {
    final frameEvery = _frameEveryUs;
    final flushEvery = min(
      minFlushUs,
      frameEvery > 0 ? frameEvery : _flushEveryUs,
    );
    if (!force && nowUs < _nextFlushUs) return;
    _nextFlushUs = _beat(_nextFlushUs, nowUs, flushEvery);
    final out = core.drain();
    if (frameEvery > 0 && core.hasNews && (force || nowUs >= _nextFrameUs)) {
      _nextFrameUs = force
          ? nowUs + frameEvery
          : _beat(_nextFrameUs, nowUs, frameEvery);
      out.add(core.frame());
    }
    if (out.isNotEmpty) post(out);
  }
}

/// Runs the session on the caller's isolate, one screen frame of real time
/// per timer tick. Tests use it, where fake time drives the timer.
class LocalSessionRunner implements SessionRunner {
  LocalSessionRunner(SessionSpec spec, SessionEvents onEvents) {
    final SessionCore core;
    try {
      core = SessionCore(spec);
    } on ApiError catch (e) {
      _ready = Future.error(e);
      return;
    }
    _core = core;
    final loop = _loop = _Loop(core, onEvents, minFlushUs: 0);
    _timer = Timer.periodic(_localTick, (_) {
      _nowUs += _localTick.inMicroseconds;
      loop.tick(_nowUs, _localTick.inMicroseconds);
    });
    _ready = Future.value(core.summary);
    scheduleMicrotask(() => loop.flush(_nowUs, force: true));
  }

  SessionCore? _core;
  _Loop? _loop;
  Timer? _timer;
  int _nowUs = 0;
  late final Future<Map<String, Object?>> _ready;

  @override
  Future<Map<String, Object?>> get ready => _ready;

  @override
  Future<Map<String, Object?>> send(String op, Map<String, Object?> args) {
    final core = _core;
    if (core == null) {
      return Future.error(ApiError('unavailable', 'the session did not start'));
    }
    final Map<String, Object?> reply;
    try {
      reply = core.handle(op, args);
    } on ApiError catch (e) {
      return Future.error(e);
    }
    // Problems and serial text arrive on the simulation's streams a
    // microtask later, so the events wait for them.
    scheduleMicrotask(
      () => scheduleMicrotask(() => _loop?.flush(_nowUs, force: true)),
    );
    return Future.value(reply);
  }

  @override
  Future<void> close() async {
    _timer?.cancel();
    _timer = null;
    final core = _core;
    _core = null;
    _loop = null;
    await core?.dispose();
  }
}

/// Runs the session on an isolate of its own.
class IsolateSessionRunner implements SessionRunner {
  IsolateSessionRunner(SessionSpec spec, this._onEvents) {
    _port.handler = _onMessage;
    unawaited(_start(spec));
  }

  final SessionEvents _onEvents;
  final _port = RawReceivePort();
  final _ready = Completer<Map<String, Object?>>();
  final _replies = <int, Completer<Map<String, Object?>>>{};
  SendPort? _to;
  Isolate? _isolate;
  var _next = 0;
  var _closed = false;

  @override
  Future<Map<String, Object?>> get ready => _ready.future;

  Future<void> _start(SessionSpec spec) async {
    try {
      _isolate = await Isolate.spawn(
        _main,
        (_port.sendPort, spec.toJson()),
        onExit: _port.sendPort,
        onError: _port.sendPort,
        errorsAreFatal: true,
        debugName: 'session',
      );
      if (_closed) _isolate?.kill(priority: Isolate.immediate);
    } on Object catch (e) {
      _fail(ApiError('unavailable', 'the session did not start: $e'));
    }
  }

  void _onMessage(Object? m) {
    switch (m) {
      case {'port': final SendPort to, 'summary': final Map summary}:
        _to = to;
        if (!_ready.isCompleted) {
          _ready.complete(summary.cast<String, Object?>());
        }
      case {'failed': final Map error}:
        _fail(ApiError('${error['type']}', '${error['message']}'));
      case {'r': final int id, 'ok': final Map result}:
        _replies.remove(id)?.complete(result.cast<String, Object?>());
      case {'r': final int id, 'error': final Map error}:
        _replies
            .remove(id)
            ?.completeError(
              ApiError('${error['type']}', '${error['message']}'),
            );
      case {'e': final List events}:
        _onEvents([for (final e in events) (e as Map).cast<String, Object?>()]);
      case [final Object error, _]:
        // The isolate died outside an operation: onError sends a list.
        final why = ApiError('unavailable', 'the session stopped: $error');
        if (_ready.isCompleted) {
          _onEvents([
            sessionOut(SessionKind.error, 0, why.toJson()),
            sessionOut(SessionKind.state, 0, {
              'state': SessionState.closed,
              'why': why.message,
            }),
          ]);
        }
        _fail(why);
      case null:
        // The isolate exited.
        _fail(ApiError('unavailable', 'the session is closed'));
        _port.close();
    }
  }

  void _fail(ApiError e) {
    if (!_ready.isCompleted) _ready.completeError(e);
    for (final r in _replies.values) {
      r.completeError(e);
    }
    _replies.clear();
    _closed = true;
  }

  @override
  Future<Map<String, Object?>> send(String op, Map<String, Object?> args) {
    final to = _to;
    if (_closed || to == null) {
      return Future.error(ApiError('unavailable', 'the session is closed'));
    }
    final id = _next++;
    final reply = _replies[id] = Completer<Map<String, Object?>>();
    to.send({'id': id, 'op': op, 'args': args});
    return reply.future;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    final to = _to;
    if (to != null) {
      final id = _next++;
      final reply = _replies[id] = Completer<Map<String, Object?>>();
      to.send({'id': id, 'op': 'close'});
      try {
        await reply.future.timeout(const Duration(seconds: 2));
      } on Object {
        // It did not answer: it is killed below.
      }
    }
    _closed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _port.close();
  }

  static void _main((SendPort, Map<String, Object?>) args) {
    final (out, specJson) = args;
    final SessionCore core;
    try {
      core = SessionCore(SessionSpec.fromJson(specJson));
    } on ApiError catch (e) {
      out.send({'failed': e.toJson()});
      return;
    } on Object catch (e) {
      out.send({
        'failed': {'type': 'invalid', 'message': '$e'},
      });
      return;
    }
    final loop = _Loop(
      core,
      (events) => out.send({'e': events}),
      minFlushUs: _flushEveryUs,
    );
    final wall = Stopwatch()..start();
    var last = 0;
    final timer = Timer.periodic(_sliceEvery, (_) {
      final now = wall.elapsedMicroseconds;
      loop.tick(now, now - last);
      last = now;
    });
    final inbox = RawReceivePort();
    inbox.handler = (Object? m) {
      if (m is! Map) return;
      final id = m['id'] as int;
      final op = m['op'] as String;
      if (op == 'close') {
        timer.cancel();
        loop.flush(wall.elapsedMicroseconds, force: true);
        unawaited(
          core.dispose().whenComplete(() {
            out.send({'r': id, 'ok': const <String, Object?>{}});
            inbox.close();
          }),
        );
        return;
      }
      final wasRunning = core.running;
      try {
        final r = core.handle(
          op,
          (m['args'] as Map? ?? const {}).cast<String, Object?>(),
        );
        out.send({'r': id, 'ok': r});
      } on ApiError catch (e) {
        out.send({'r': id, 'error': e.toJson()});
      } on Object catch (e) {
        out.send({
          'r': id,
          'error': {'type': 'invalid', 'message': '$e'},
        });
      }
      // Start the clock afresh, so time spent paused is not caught up.
      if (!wasRunning && core.running) last = wall.elapsedMicroseconds;
      // A command answers at once, not at the next frame. Problems and
      // serial text reach the core a microtask later.
      scheduleMicrotask(
        () => scheduleMicrotask(
          () => loop.flush(wall.elapsedMicroseconds, force: true),
        ),
      );
    };
    out.send({'port': inbox.sendPort, 'summary': core.summary});
    scheduleMicrotask(() => loop.flush(0, force: true));
  }
}

/// Runs [work] on a session isolate of its own, for a batch run, so the
/// engine keeps answering while it computes, and stops it when it takes
/// longer than [within] of real time, when given. [what] names the work
/// in the timeout's words: "The simulation took longer than 5 s".
///
/// What [work] throws comes back as it was thrown, an [ApiError] included.
Future<R> runOnSessionIsolate<R>(
  FutureOr<R> Function() work, {
  required Duration? within,
  required String what,
}) async {
  final port = RawReceivePort();
  final done = Completer<R>();
  port.handler = (Object? message) {
    port.close();
    if (done.isCompleted) return;
    switch (message) {
      case (true, final Object? value):
        done.complete(value as R);
      case (false, final Object error, final StackTrace stack):
        done.completeError(error, stack);
      case [final Object error, final Object? stack]:
        // The isolate died outside [work]: onError sends a list.
        done.completeError(error, StackTrace.fromString('${stack ?? ''}'));
      default:
        done.completeError(ApiError('unavailable', '$what stopped early'));
    }
  };
  final Isolate isolate;
  try {
    isolate = await Isolate.spawn(
      _runAndSend<R>,
      (port.sendPort, work),
      onError: port.sendPort,
      onExit: port.sendPort,
      errorsAreFatal: true,
      debugName: what,
    );
  } catch (_) {
    port.close();
    rethrow;
  }
  final timer = within == null
      ? null
      : Timer(within, () {
          if (done.isCompleted) return;
          isolate.kill(priority: Isolate.immediate);
          port.close();
          done.completeError(
            ApiError(
              'timeout',
              '$what took longer than ${_seconds(within)} of real time, so it was '
                  'stopped. Ask for a shorter run',
            ),
          );
        });
  try {
    return await done.future;
  } finally {
    timer?.cancel();
  }
}

Future<void> _runAndSend<R>((SendPort, FutureOr<R> Function()) job) async {
  final (reply, work) = job;
  try {
    final value = await work();
    Isolate.exit(reply, (true, value));
  } catch (e, st) {
    Isolate.exit(reply, (false, e, st));
  }
}

String _seconds(Duration d) => d.inMilliseconds % 1000 == 0
    ? '${d.inSeconds} s'
    : '${d.inMilliseconds} ms';
