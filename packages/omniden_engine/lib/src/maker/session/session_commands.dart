/// `session.*`: every live run of a program, for the workbench, a lesson,
/// a sample, the CLI and agents. The engine owns each session wherever it
/// runs, and every event goes out in one envelope on the engine's events.
library;

import 'dart:async';
import 'dart:math' as math;

import '../../api/api_error.dart';
import '../../api/command_args.dart';
import '../../learn/lesson.dart';
import '../../learn/lesson_check.dart';
import '../../learn/lesson_files.dart';
import 'session_core.dart';
import 'session_event.dart';
import 'session_runner.dart';
import 'session_spec.dart';

/// The longest a batch run runs, in simulated milliseconds.
const simRunMaxMs = 60000;

/// The most real time one batch run may take before it is stopped.
const simRunWall = Duration(minutes: 2);

/// The real time an agent's batch run may take, set for it by the agent
/// policy whatever it asks: short, so an agent cannot keep a core busy.
const agentSimRunWall = Duration(seconds: 5);

/// The argument that lowers [simRunWall] for one run, in milliseconds.
const simWallArg = 'wallMs';

/// Who opened a session. An agent's sessions are limited and close when
/// left idle.
const sessionByAgent = 'agent';

/// How many sessions an agent may hold open at once.
const agentSessionLimit = 2;

/// How long an agent's session may sit unused before it is closed.
const agentSessionIdle = Duration(minutes: 2);

/// The `session.*` commands, by the name each is sent with.
abstract final class SessionCommand {
  static const open = 'session.open';
  static const list = 'session.list';
  static const run = 'session.run';
  static const pause = 'session.pause';
  static const step = 'session.step';
  static const reset = 'session.reset';
  static const stop = 'session.stop';
  static const close = 'session.close';
  static const input = 'session.input';
  static const prop = 'session.prop';
  static const serialWrite = 'session.serial.write';
  static const net = 'session.net';
  static const watch = 'session.watch';
  static const speed = 'session.speed';
  static const runFor = 'session.runFor';

  static const all = [
    open,
    list,
    run,
    pause,
    step,
    reset,
    stop,
    close,
    input,
    prop,
    serialWrite,
    net,
    watch,
    speed,
    runFor,
  ];
}

/// A stored circuit with its program, as `session.open {id}` reads it.
typedef CircuitSource = ({
  String circuit,
  String? hex,
  String? sketch,
  String label,
});

class _Session {
  _Session(this.id, this.spec, this.by, {this.lesson, this.exercise});

  final String id;
  final SessionSpec spec;
  final String by;

  /// The lesson the session was opened from, whose check it can run.
  final String? lesson;
  final int? exercise;
  late final SessionRunner runner;
  final opened = DateTime.now().toUtc();
  DateTime lastUse = DateTime.now();
  int seq = 0;
  String state = SessionState.paused;
}

class SessionCommands {
  SessionCommands({
    required this.emit,
    SessionRunnerFactory? runner,
    this.circuits,
    LessonSet? lessons,
    this.agentIdle = agentSessionIdle,
  }) : _runner = runner ?? IsolateSessionRunner.new,
       lessons = lessons ?? builtInLessons;

  /// Puts an event on the engine's stream.
  final void Function(Map<String, Object?> event) emit;
  final SessionRunnerFactory _runner;

  /// Reads a stored circuit and its program by id, for `session.open {id}`.
  final Future<CircuitSource> Function(String id)? circuits;
  final LessonSet lessons;
  final Duration agentIdle;

  final _sessions = <String, _Session>{};
  var _next = 1;
  Timer? _idleTimer;

  Map<String, CommandHandler> get commands => {
    SessionCommand.open: open,
    SessionCommand.list: list,
    SessionCommand.run: (a) => _op(a, SessionOp.run),
    SessionCommand.pause: (a) => _op(a, SessionOp.pause),
    SessionCommand.step: (a) => _op(a, SessionOp.step),
    SessionCommand.reset: (a) => _op(a, SessionOp.reset),
    SessionCommand.stop: (a) => _op(a, SessionOp.stop),
    SessionCommand.close: close,
    SessionCommand.input: input,
    SessionCommand.prop: (a) async {
      stringArg(a, 'part');
      stringArg(a, 'name');
      return _op(a, SessionOp.prop);
    },
    SessionCommand.serialWrite: serialWrite,
    SessionCommand.net: net,
    SessionCommand.watch: watch,
    SessionCommand.speed: (a) => _op(a, SessionOp.speed),
    SessionCommand.runFor: runFor,
  };

  /// The ids of the open sessions.
  Iterable<String> get ids => _sessions.keys;

  _Session _get(Map<String, Object?> args) {
    final id = stringArg(args, 'session');
    final s = _sessions[id];
    if (s == null) {
      throw ApiError(
        'not_found',
        'no session $id. omni session list shows the open ones',
      );
    }
    s.lastUse = DateTime.now();
    return s;
  }

  void _post(_Session s, List<Map<String, Object?>> events) {
    for (final out in events) {
      if (out['kind'] == SessionKind.state) {
        s.state = '${(out['data'] as Map)['state']}';
      }
      emit(sessionEnvelope(s.id, s.seq++, out));
    }
  }

  /// The program to run, from a circuit's text, a stored circuit's id or a
  /// lesson, with the program given beside it put first.
  Future<SessionSpec> _spec(Map<String, Object?> args) async {
    var circuit = optStringArg(args, 'circuit');
    var hex = optStringArg(args, 'hex');
    var sketch = optStringArg(args, 'sketch');
    var label = optStringArg(args, 'label');
    final given = hex != null || sketch != null;
    if (optStringArg(args, 'id') case final id?) {
      final read = circuits;
      if (read == null) throw ApiError('invalid', 'no stored circuits here');
      final c = await read(id);
      circuit = c.circuit;
      if (!given) {
        hex = c.hex;
        sketch = c.sketch;
      }
      label ??= c.label;
    } else if (args['lesson'] != null) {
      final (l, e) = _lesson(args);
      circuit = e?.circuit ?? l.circuit;
      if (!given) {
        hex = e == null ? l.hex : e.answerHex;
        sketch = e?.answer ?? l.sketch;
      }
      label ??= e == null ? l.title : '${l.title}: ${e.title}';
    }
    if (circuit == null) {
      throw ApiError('invalid', 'give circuit (its text), id or lesson');
    }
    return SessionSpec.resolve(
      circuit: circuit,
      hex: hex,
      sketch: sketch,
      target: optStringArg(args, 'target'),
      note: optStringArg(args, 'note'),
      label: label,
    );
  }

  (Lesson, Exercise?) _lesson(Map<String, Object?> args) {
    final ref = '${args['lesson']}';
    final l = lessons.find(ref);
    if (l == null) {
      throw ApiError('not_found', 'no lesson $ref, such as uno-06');
    }
    final n = optIntArg(args, 'exercise');
    if (n == null) return (l, null);
    final e = l.exercises.where((e) => e.number == n).firstOrNull;
    if (e == null) {
      throw ApiError(
        'not_found',
        '${l.id} has exercises 1 to ${l.exercises.length}, not $n',
      );
    }
    return (l, e);
  }

  /// `{circuit | id | lesson, exercise?, hex?, sketch?, target?, note?,
  /// label?, frames?, pins?, parts?, owner?}`: opens a session, paused, and
  /// answers with its id, its target, how exact that is and what the
  /// target can do.
  Future<Map<String, Object?>> open(Map<String, Object?> args) async {
    final by = args['owner'] == sessionByAgent ? sessionByAgent : 'user';
    if (by == sessionByAgent &&
        _sessions.values.where((s) => s.by == sessionByAgent).length >=
            agentSessionLimit) {
      throw ApiError(
        'invalid',
        'an agent may hold $agentSessionLimit open sessions. Close one with '
            'session.close',
      );
    }
    final spec = await _spec(args);
    final id = 's${_next++}';
    final s = _Session(
      id,
      spec,
      by,
      lesson: args['lesson'] == null ? null : '${args['lesson']}',
      exercise: optIntArg(args, 'exercise'),
    );
    s.runner = _runner(spec, (events) => _post(s, events));
    final Map<String, Object?> summary;
    try {
      summary = await s.runner.ready;
    } on Object {
      await s.runner.close();
      rethrow;
    }
    _sessions[id] = s;
    if (by == sessionByAgent) _watchIdle();
    var shown = summary;
    final watch = {
      'frames': ?args['frames'],
      'pins': ?args['pins'],
      'parts': ?args['parts'],
    };
    if (watch.isNotEmpty) shown = await s.runner.send(SessionOp.watch, watch);
    return {
      'session': {
        'id': id,
        ...shown,
        'owner': by,
        'capabilities': sessionCapabilities(spec.target),
      },
    };
  }

  /// `{}`: the open sessions, with what each runs and where it is.
  Future<Map<String, Object?>> list(Map<String, Object?> args) async => {
    'sessions': [
      for (final s in [..._sessions.values])
        {
          'id': s.id,
          ...await s.runner
              .send(SessionOp.show, const {})
              .catchError((Object _) => <String, Object?>{'state': s.state}),
          'owner': s.by,
          'opened': s.opened.toIso8601String(),
        },
    ],
  };

  Future<Map<String, Object?>> _op(
    Map<String, Object?> args,
    String op, [
    Map<String, Object?>? opArgs,
  ]) async {
    final s = _get(args);
    final Map<String, Object?> reply;
    try {
      reply = await s.runner.send(
        op,
        opArgs ??
            ({...args}..removeWhere((k, _) => k == 'session' || k == 'owner')),
      );
    } on ApiError catch (e) {
      // Whoever watches the session sees why the command ended too.
      _post(s, [
        sessionOut(SessionKind.error, 0, {...e.toJson(), 'op': op}),
      ]);
      rethrow;
    }
    return {
      'session': {'id': s.id, ...reply},
    };
  }

  /// `{session}`: stops the program and closes the session.
  Future<Map<String, Object?>> close(Map<String, Object?> args) async {
    final s = _get(args);
    await _close(s, 'closed');
    return {'closed': s.id};
  }

  Future<void> _close(_Session s, String why) async {
    _sessions.remove(s.id);
    await s.runner.close();
    _post(s, [
      sessionOut(SessionKind.state, 0, {
        'state': SessionState.closed,
        'why': why,
      }),
    ]);
    if (!_sessions.values.any((s) => s.by == sessionByAgent)) {
      _idleTimer?.cancel();
      _idleTimer = null;
    }
  }

  /// `{session, part, action?, name?, value?}`: works a part's control.
  /// `press` and `release` work a button; `set` turns a knob or sets a
  /// sensor's value, with [name] the control.
  Future<Map<String, Object?>> input(Map<String, Object?> args) async {
    final part = stringArg(args, 'part');
    final action =
        optStringArg(args, 'action') ??
        (args.containsKey('value') ? 'set' : 'press');
    final Map<String, Object?> op = switch (action) {
      'press' => {'part': part, 'name': 'pressed', 'value': true},
      'release' => {'part': part, 'name': 'pressed', 'value': false},
      'set' => {
        'part': part,
        'name': stringArg(args, 'name'),
        'value': args['value'],
      },
      _ => throw ApiError('invalid', 'action is press, release or set'),
    };
    return _op(args, SessionOp.input, op);
  }

  /// `{session, text, newline?}`: types [text] on the program's serial
  /// input, with a newline after it when [newline] is true.
  Future<Map<String, Object?>> serialWrite(Map<String, Object?> args) async {
    final text = stringArg(args, 'text');
    return _op(args, SessionOp.serial, {
      'text': args['newline'] == true ? '$text\n' : text,
    });
  }

  /// `{session, action, ...}`: something else on the simulated network
  /// acts, as the Network tool makes it: `fetch` with `url` (and
  /// `method`), `publish` with `topic` and `payload`, or the phone over
  /// Bluetooth LE: `connect`, `disconnect`, or `write` with
  /// `characteristic` (`service/char`) and `value`.
  Future<Map<String, Object?>> net(Map<String, Object?> args) async {
    final action = stringArg(args, 'action');
    final needs = sessionNetActions[action];
    if (needs == null) {
      throw ApiError(
        'invalid',
        'action is ${sessionNetActions.keys.join(', ')}',
      );
    }
    for (final k in needs) {
      if (args[k] == null) throw ApiError('invalid', '$action needs $k');
    }
    return _op(args, SessionOp.net);
  }

  /// `{session, frames?, pins?, parts?}`: what the subscriber takes:
  /// [frames] a second (0 to 60, none by default), the [pins] whose level
  /// changes go out as `pin` events (GPIO numbers or board pin names), and
  /// whether part changes go out as `part` events.
  Future<Map<String, Object?>> watch(Map<String, Object?> args) async {
    if (args['frames'] != null && args['frames'] is! num) {
      throw ApiError('invalid', 'frames is a number, 0 to $sessionMaxFrames');
    }
    if (args['pins'] != null && args['pins'] is! List) {
      throw ApiError('invalid', 'pins is a list of pins');
    }
    return _op(args, SessionOp.watch);
  }

  /// `{session | circuit | id | lesson, ms?, events?, wallMs?, check?}`:
  /// runs headless for [ms] of simulated time and answers with what it
  /// printed, its problems and each wired pin's history. On an open
  /// session it runs that session on from where it is. Otherwise it runs
  /// a fresh copy on a session isolate of its own and closes it. With a
  /// lesson and [check], it runs the lesson's check instead, and on a
  /// named session each check line goes out as a `check` event.
  Future<Map<String, Object?>> runFor(Map<String, Object?> args) async {
    final ms = optIntArg(args, 'ms') ?? 1000;
    if (ms < 1 || ms > simRunMaxMs) {
      throw ApiError('invalid', 'ms is 1 to $simRunMaxMs');
    }
    final events = sessionRunEvents(args['events'], ms);
    final wall = math.min(
      optIntArg(args, simWallArg) ?? simRunWall.inMilliseconds,
      simRunWall.inMilliseconds,
    );
    if (wall < 1) throw ApiError('invalid', '$simWallArg is at least 1');
    if (args['check'] == true) return _check(args, wall);
    if (args['session'] != null) {
      return _op(args, SessionOp.runFor, {
        'ms': ms,
        'events': events,
        simWallArg: wall,
      });
    }
    final spec = await _spec(args);
    final result = await runSpecFor(
      spec,
      ms: ms,
      events: events,
      within: Duration(milliseconds: wall),
    );
    return {...result, 'target': spec.target, 'fidelity': spec.fidelity};
  }

  Future<Map<String, Object?>> _check(
    Map<String, Object?> args,
    int wall,
  ) async {
    final named = args['session'] == null ? null : _get(args);
    final lesson = args['lesson'] ?? named?.lesson;
    if (lesson == null) {
      throw ApiError(
        'invalid',
        'check runs a lesson\'s check: give lesson, or a session opened '
            'from one',
      );
    }
    final (l, e) = _lesson({
      ...args,
      'lesson': lesson,
      if (args['exercise'] == null && named?.exercise != null)
        'exercise': named!.exercise,
    });
    final check = e?.check ?? l.check;
    final spec = named?.spec ?? await _spec({...args, 'lesson': l.id});
    final result = await runCheckOnSession(
      check,
      spec,
      within: Duration(milliseconds: wall),
    );
    if (named != null) {
      _post(named, [
        for (final line in result.lines)
          sessionOut(SessionKind.check, 0, line.toJson()),
      ]);
    }
    return {
      'check': result.toJson(),
      'lesson': l.id,
      'exercise': ?e?.number,
      'target': spec.target,
      'fidelity': spec.fidelity,
    };
  }

  void _watchIdle() {
    _idleTimer ??= Timer.periodic(
      Duration(milliseconds: math.max(10, agentIdle.inMilliseconds ~/ 4)),
      (_) {
        final now = DateTime.now();
        for (final s in [..._sessions.values]) {
          if (s.by == sessionByAgent && now.difference(s.lastUse) > agentIdle) {
            unawaited(_close(s, 'an agent left it idle'));
          }
        }
      },
    );
  }

  /// Closes every session, as the engine closes.
  Future<void> closeAll() async {
    _idleTimer?.cancel();
    _idleTimer = null;
    for (final s in [..._sessions.values]) {
      await _close(s, 'the engine closed');
    }
  }
}

/// What each simulator target can do, each `{name, ok, why?}`, until the
/// catalogue's support answer covers the board and the device as well.
List<Map<String, Object?>> sessionCapabilities(String target) {
  final chip = target == SessionTarget.chip;
  Map<String, Object?> yes(String name) => {'name': name, 'ok': true};
  Map<String, Object?> no(String name, String why) => {
    'name': name,
    'ok': false,
    'why': why,
  };
  return [
    yes('run'),
    yes('pause'),
    yes('step_ms'),
    if (chip)
      yes('step_instruction')
    else
      no(
        'step_instruction',
        'The interpreter runs your source, not instructions. Step by ms.',
      ),
    no('step_line', 'Stepping by line comes with the debugger.'),
    yes('reset'),
    yes('speed'),
    yes('controls'),
    yes('serial_monitor'),
    yes('network_world'),
  ];
}

/// Runs [spec] headless for [ms] of simulated time on a session isolate of
/// its own: the batch run `session.runFor` and `sim.run` share.
Future<Map<String, Object?>> runSpecFor(
  SessionSpec spec, {
  required int ms,
  List<Map<String, Object?>> events = const [],
  Duration within = simRunWall,
}) => runOnSessionIsolate(
  () => runSessionFor(spec, ms: ms, events: events),
  within: within,
  what: 'The simulation',
);

/// Runs [spec] headless for [ms] on this isolate: what [runSpecFor] runs
/// on its own isolate.
Future<Map<String, Object?>> runSessionFor(
  SessionSpec spec, {
  required int ms,
  List<Map<String, Object?>> events = const [],
}) async {
  final core = SessionCore(spec, live: false);
  try {
    return core.runFor(ms, events: events);
  } finally {
    await core.dispose();
  }
}

/// Runs a lesson's [check] on [spec] on a session isolate of its own,
/// stopped after [within] of real time when given.
Future<CheckResult> runCheckOnSession(
  LessonCheck check,
  SessionSpec spec, {
  Duration? within,
}) => runOnSessionIsolate(
  () => runCheckOnSpec(check, spec),
  within: within,
  what: 'The check',
);
