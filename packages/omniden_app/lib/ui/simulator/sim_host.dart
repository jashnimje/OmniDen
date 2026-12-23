/// How a simulator screen reaches its run: a session the engine owns, opened
/// and driven through `session.*` (`lib/api/session_calls.dart`), with its
/// events read off the engine's event stream. The app runs no simulation of
/// its own.
library;

import 'dart:async';

import 'package:omniden_engine/omniden_engine.dart'
    show sessionEventName, SessionKind;
import 'package:omniden_sim/omniden_sim.dart' show Circuit;

import '../../api/engine_client.dart';
import '../../api/local_sessions.dart';
import '../../api/session_calls.dart';

/// What a simulator block runs: a circuit and, for a board with a chip
/// model, its compiled program, or a sketch's source for the interpreter.
class SimSource {
  /// [circuit] is the circuit text (YAML or JSON). [hex] is the Intel HEX
  /// arduino-cli writes. [sketch] is sketch source, run on the interpreter
  /// when there is no [hex], as for code edited on a device with no
  /// compiler.
  const SimSource({required this.circuit, this.hex, this.sketch, this.note});

  /// A circuit already read, with its program as HEX text.
  SimSource.parsed(Circuit circuit, {String? hex, String? note})
    : this(circuit: circuit.toJsonString(), hex: hex, note: note);

  final String circuit;
  final String? hex;
  final String? sketch;

  /// Whether only sketch source was given, so the program runs on the
  /// interpreter whatever the board. With both, the board decides.
  bool get interpreted => hex == null && sketch != null;

  /// What the simulator leaves out or stands in for, in a line.
  final String? note;
}

/// One run of a [SimSource], as a screen drives it.
abstract class SimHost {
  /// The session's events, each `{kind, t, seq, data}` as the engine sends
  /// them in their `session.event` envelope. An `error` event with `fatal`
  /// set says the session never opened.
  Stream<Map<String, Object?>> get events;

  /// Set when the session could not open, with why.
  String? get failure;

  /// Sends session command [command] with [args]; the session's id is
  /// added. Commands sent before the session has opened wait for it, in
  /// order. Answers the engine's reply.
  Future<Map<String, Object?>> send(
    String command, [
    Map<String, Object?> args = const {},
  ]);

  Future<void> dispose();
}

typedef SimHostFactory = SimHost Function(SimSource source);

/// The kind of the one event a host adds itself: the session opened, with
/// the engine's `session.open` answer as its data (its target, how exact
/// it is, and what its controls can do).
const simHostOpened = 'opened';

/// A session in the engine [client] reaches: the engine in the app, in the
/// Android service or on the hub.
class SessionSimHost implements SimHost {
  SessionSimHost(this._client, SimSource source, {this.onClose}) {
    _sub = _client.events.listen(_onEngineEvent);
    unawaited(_open(source));
  }

  final EngineClient _client;

  /// Runs once the session is closed, for a client the host owns.
  final Future<void> Function()? onClose;
  late final StreamSubscription<Map<String, Object?>> _sub;
  final _events = StreamController<Map<String, Object?>>.broadcast();
  final _early = <Map<String, Object?>>[];
  final _waiting =
      <(String, Map<String, Object?>, Completer<Map<String, Object?>>)>[];
  String? _id;
  String? _failure;
  bool _opening = true;
  bool _disposed = false;

  /// The session's id once it has opened.
  String? get id => _id;

  @override
  Stream<Map<String, Object?>> get events => _events.stream;

  @override
  String? get failure => _failure;

  void _onEngineEvent(Map<String, Object?> e) {
    if (e['event'] != sessionEventName) return;
    if (_opening) {
      _early.add(e);
    } else if (e['session'] == _id) {
      _add(e);
    }
  }

  void _add(Map<String, Object?> e) {
    if (!_events.isClosed) _events.add(e);
  }

  Future<void> _open(SimSource source) async {
    final r = await _client.call(
      SessionCalls.open,
      SessionCalls.openArgs(
        circuit: source.circuit,
        hex: source.hex,
        sketch: source.sketch,
        note: source.note,
      ),
    );
    _opening = false;
    final session = r['session'];
    if (r['ok'] != true || session is! Map) {
      // An engine with no sessions answers without one.
      final error =
          (r['error'] as Map?) ??
          const {
            'type': 'unsupported',
            'message': 'this engine runs no sessions',
          };
      _failure = '${error['message'] ?? 'the session did not open'}';
      _add({
        'kind': SessionKind.error,
        'fatal': true,
        'data': {'type': error['type'], 'message': _failure},
      });
      for (final (_, _, done) in _waiting) {
        done.complete(r);
      }
      _waiting.clear();
      return;
    }
    final id = _id = '${session['id']}';
    _add({'kind': simHostOpened, 'session': id, 'data': session});
    for (final e in _early) {
      if (e['session'] == id) _add(e);
    }
    _early.clear();
    if (_disposed) {
      await _close();
      return;
    }
    for (final (command, args, done) in _waiting) {
      done.complete(_client.call(command, {...args, 'session': id}));
    }
    _waiting.clear();
  }

  @override
  Future<Map<String, Object?>> send(
    String command, [
    Map<String, Object?> args = const {},
  ]) {
    if (_disposed) return Future.value(const {'ok': false});
    final id = _id;
    if (id != null) return _client.call(command, {...args, 'session': id});
    if (_failure != null) {
      return Future.value({
        'ok': false,
        'error': {'type': 'unavailable', 'message': _failure},
      });
    }
    final done = Completer<Map<String, Object?>>();
    _waiting.add((command, args, done));
    return done.future;
  }

  Future<void> _close() async {
    final id = _id;
    if (id != null) {
      _id = null;
      await _client.call(SessionCalls.close, {'session': id});
    }
    await onClose?.call();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final (_, _, done) in _waiting) {
      done.complete(const {'ok': false});
    }
    _waiting.clear();
    // The close is sent before anything waits, so a session on this
    // isolate stops its timer at once.
    final closing = _opening ? null : _close();
    await _sub.cancel();
    await _events.close();
    await closing;
  }
}

/// A session run on the engine's session code on this isolate, with no
/// engine around it. Widget tests use it, where fake time drives the run.
class LocalSimHost extends SessionSimHost {
  factory LocalSimHost(SimSource source) =>
      LocalSimHost._(LocalSessions(), source);

  LocalSimHost._(LocalSessions super.client, super.source)
    : super(onClose: client.close);
}
