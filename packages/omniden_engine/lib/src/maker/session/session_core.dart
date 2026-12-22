/// The part of a session that runs the program: it owns a [Simulation],
/// takes the session's operations, and turns what happens into session
/// events. Pure Dart with no isolate of its own, so the same code runs on a
/// session's isolate, inside a batch run and on a test's own isolate.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:omniden_sim/omniden_sim.dart';

import '../../api/api_error.dart';
import 'session_event.dart';
import 'session_spec.dart';

/// The lifecycle states a session reports in its `state` events.
abstract final class SessionState {
  /// Loaded and waiting: a simulator target loads paused.
  static const paused = 'paused';
  static const running = 'running';

  /// The program stopped on its own: the chip halted or the sketch hit an
  /// error.
  static const halted = 'halted';

  /// The sketch did not compile, so only the circuit runs.
  static const failed = 'failed';

  /// Stopped with `session.stop`. A reset brings it back, paused.
  static const stopped = 'stopped';
  static const closed = 'closed';
}

/// The operations a session's runner takes, by the `session.*` command that
/// sends each.
abstract final class SessionOp {
  static const run = 'run';
  static const pause = 'pause';
  static const step = 'step';
  static const reset = 'reset';
  static const stop = 'stop';
  static const speed = 'speed';
  static const input = 'input';
  static const prop = 'prop';
  static const serial = 'serial';
  static const net = 'net';
  static const watch = 'watch';
  static const runFor = 'runFor';
  static const show = 'show';
}

/// What `step` moves by: one millisecond of simulated time, or one
/// instruction on the chip model.
const stepByMs = 'ms';
const stepByInstruction = 'instruction';
const stepByLine = 'line';

/// The most a single step may move, so a step stays a step.
const stepMaxMs = 1000;

/// The most frames a second a subscriber may ask for.
const sessionMaxFrames = 60;

/// The network actions `session.net` and a batch run's events take: the
/// browser fetches, another device publishes, and the phone connects to,
/// lets go of or writes to the board over Bluetooth LE.
const sessionNetActions = {
  'fetch': ['url'],
  'publish': ['topic', 'payload'],
  'connect': <String>[],
  'disconnect': <String>[],
  'write': ['characteristic', 'value'],
};

/// The most simulated time a run owes before it gives up catching up, so a
/// slow phone runs slower instead of stalling.
const _maxOwedUs = 200000;

/// Simulated time run at once, and the real time one tick may spend, so
/// the runner still answers commands between slices.
const _chunkUs = 2000;
const _tickBudgetUs = 12000;

/// Runs one [Simulation] for a session and turns it into events.
class SessionCore {
  /// A [live] core listens to the simulation for its events. A batch run
  /// or a check reads the simulation when it is done and needs none.
  SessionCore(this.spec, {bool live = true}) : sim = spec.build() {
    if (live) {
      _attach();
    } else {
      _indexElements();
    }
  }

  final SessionSpec spec;
  final Simulation sim;

  String _state = SessionState.paused;
  String get state => _state;

  double _speed = 1;
  bool _running = false;
  int _epoch = 0;

  /// Frames a second the subscriber asked for; none by default.
  int frames = 0;

  /// Whether part changes go out as `part` events. A screen that takes
  /// frames turns them off, as each frame carries every part.
  bool partEvents = true;

  final StringBuffer _serial = StringBuffer();
  final List<Problem> _newProblems = [];
  final Set<int> _watched = {};
  final Map<int, List<int>> _traceTimes = {};
  final Map<int, List<int>> _traceLevels = {};
  final Map<String, PartUpdate> _changedParts = {};
  final List<Map<String, Object?>> _out = [];
  final List<StreamSubscription<Object?>> _subs = [];
  Map<String, List<Element>> _elements = {};
  double _achieved = 0;
  double _owedUs = 0;
  final Stopwatch _tick = Stopwatch();
  int _windowWallUs = 0;
  int _windowSimNs = 0;
  bool _dirty = true;
  int? _networkSent;

  bool get running => _running;
  int get epoch => _epoch;

  /// Why the program stopped: the chip's halt, or why the sketch could not
  /// run or stopped on the interpreter.
  String? get halted => sim.sketchError?.describe ?? sim.chip?.halted;

  /// Whether the board or the circuit has a network to report.
  bool get _hasNetwork =>
      (boardById(sim.circuit.board)?.hasWifi ?? false) ||
      sim.circuit.network != null;

  void _attach() {
    _subs
      ..add(sim.serialOutput.listen(_serial.write))
      ..add(sim.problemsFound.listen(_newProblems.add))
      ..add(sim.pinChanges.listen(_onPin))
      ..add(sim.partStates.listen((u) => _changedParts[u.id] = u));
    _newProblems.addAll(sim.problems);
    _indexElements();
    if (sim.chip == null && sim.sketchError != null) {
      _setState(SessionState.failed, sim.sketchError!.describe);
    } else {
      _setState(SessionState.paused, 'loaded');
    }
  }

  void _indexElements() {
    final out = <String, List<Element>>{};
    for (final n in sim.wiring.network.nets) {
      for (final e in n.elements) {
        final list = out.putIfAbsent(e.owner, () => []);
        if (!list.contains(e)) list.add(e);
      }
    }
    _elements = out;
  }

  void _onPin(PinChange c) {
    if (!_watched.contains(c.gpio)) return;
    _traceTimes.putIfAbsent(c.gpio, () => []).add(c.time);
    _traceLevels.putIfAbsent(c.gpio, () => []).add(_levelCode(c.level));
  }

  static int _levelCode(bool? level) => level == null ? -1 : (level ? 1 : 0);

  void _setState(String state, [String? why]) {
    if (state == _state && why == null) return;
    _state = state;
    _out.add(
      sessionOut(SessionKind.state, sim.timeNs, {
        'state': state,
        'why': ?why,
        'epoch': _epoch,
      }),
    );
  }

  /// The state the program is in after it ran: halted when it stopped.
  void _settleState() {
    if (_state == SessionState.stopped || _state == SessionState.failed) {
      return;
    }
    final why = halted;
    if (why != null) {
      _running = false;
      if (_state != SessionState.halted) _setState(SessionState.halted, why);
      return;
    }
    final want = _running ? SessionState.running : SessionState.paused;
    if (want != _state) _setState(want);
  }

  /// Runs the program, on the chip model or the interpreter, to [timeNs]
  /// of simulated time.
  void _runTo(int timeNs) {
    if (timeNs > sim.timeNs) sim.runUntilNs(timeNs);
  }

  /// Handles one operation and returns its answer. Throws [ApiError] for an
  /// operation the session cannot do, with the reason.
  Map<String, Object?> handle(String op, Map<String, Object?> args) {
    _dirty = true;
    switch (op) {
      case SessionOp.run:
        if (_state == SessionState.stopped) {
          throw ApiError(
            'invalid',
            'the session is stopped. Reset it to run it again',
          );
        }
        if (args['speed'] case final num s) _speed = _clampSpeed(s);
        _owedUs = 0;
        _running = halted == null;
        _settleState();
      case SessionOp.pause:
        _running = false;
        _settleState();
      case SessionOp.step:
        _step(args);
      case SessionOp.reset:
        sim.reset();
        _afterReset();
        if (sim.chip == null && sim.sketchError != null) {
          _setState(SessionState.failed, sim.sketchError!.describe);
        } else {
          _setState(SessionState.paused, 'reset');
        }
      case SessionOp.stop:
        _running = false;
        sim.pause();
        _setState(SessionState.stopped, '${args['why'] ?? 'stopped'}');
      case SessionOp.speed:
        if (args['value'] case final num v) _speed = _clampSpeed(v);
        if (args['measure'] == true) {
          return {..._summary(), 'measured': measureSessionSpeed(spec)};
        }
      case SessionOp.input:
        final part = _part(args);
        sim.control(part, '${args['name']}', args['value']);
      case SessionOp.prop:
        final part = _part(args);
        // A property with no live path powers the circuit off and on.
        if (!sim.setProp(part, '${args['name']}', args['value'])) {
          _afterReset();
          _setState(SessionState.paused, 'a property changed');
        }
      case SessionOp.serial:
        sim.writeSerial('${args['text'] ?? ''}');
      case SessionOp.net:
        final action = '${args['action']}';
        if (!sessionNetActions.containsKey(action)) {
          throw ApiError(
            'invalid',
            'action is ${sessionNetActions.keys.join(', ')}',
          );
        }
        final done = sim.networkAction(action, args);
        return {..._summary(), 'done': done, if (!done) 'why': whyNot(action)};
      case SessionOp.watch:
        if (args['frames'] case final num f) {
          frames = f.toInt().clamp(0, sessionMaxFrames);
        }
        if (args['parts'] case final bool p) partEvents = p;
        if (args['pins'] case final List pins) {
          _watched
            ..clear()
            ..addAll([for (final p in pins) _gpio(p)]);
          _traceTimes.clear();
          _traceLevels.clear();
          _seedWatched();
        }
      case SessionOp.runFor:
        return runFor(
          (args['ms'] as num?)?.toInt() ?? 1000,
          events: [
            for (final e in (args['events'] as List? ?? const []))
              (e as Map).cast<String, Object?>(),
          ],
          wallMs: (args['wallMs'] as num?)?.toInt(),
        );
      case SessionOp.show:
        break;
      default:
        throw ApiError('invalid', 'no session operation $op');
    }
    return _summary();
  }

  static double _clampSpeed(num v) => v.toDouble().clamp(0.25, 10.0);

  String _part(Map<String, Object?> args) {
    final id = '${args['part']}';
    if (sim.wiring.parts.containsKey(id)) return id;
    throw ApiError(
      'not_found',
      'no part $id. Parts: ${sim.wiring.parts.keys.join(', ')}',
    );
  }

  int _gpio(Object? pin) {
    if (pin is int) return pin;
    final g = sim.board.resolve('$pin')?.gpio;
    if (g == null) {
      throw ApiError('invalid', '${sim.board.name} has no pin $pin');
    }
    return g;
  }

  void _step(Map<String, Object?> args) {
    if (_state == SessionState.stopped) {
      throw ApiError('invalid', 'the session is stopped. Reset it to step it');
    }
    final by = '${args['by'] ?? stepByMs}';
    final count = (args['count'] as num?)?.toInt() ?? 1;
    if (count < 1) throw ApiError('invalid', 'count is at least 1');
    _running = false;
    switch (by) {
      case stepByMs:
        if (count > stepMaxMs) {
          throw ApiError(
            'invalid',
            'a step moves at most $stepMaxMs ms. Run it for longer',
          );
        }
        _runTo(sim.timeNs + count * nsPerMs);
      case stepByInstruction:
        if (spec.target != SessionTarget.chip) {
          throw ApiError(
            'unsupported',
            'stepping by instruction needs the chip model. The interpreter '
                'runs your source, so step by ms',
          );
        }
        if (count > 100000) {
          throw ApiError('invalid', 'a step runs at most 100000 instructions');
        }
        for (var i = 0; i < count && halted == null; i++) {
          sim.step();
        }
      case stepByLine:
        throw ApiError(
          'unsupported',
          'stepping by line comes with the debugger. Step by ms for now',
        );
      default:
        throw ApiError('invalid', 'by is ms, instruction or line');
    }
    _settleState();
  }

  void _afterReset() {
    sim.pause();
    _running = false;
    _epoch++;
    _serial.clear();
    // The checks run again on the rebuilt circuit and report through the
    // problems stream.
    _newProblems.clear();
    _changedParts.clear();
    _traceTimes.clear();
    _traceLevels.clear();
    _indexElements();
    _seedWatched();
  }

  /// Starts each watched pin's trace with the level it has now.
  void _seedWatched() {
    for (final g in _watched) {
      final pin = sim.wiring.pins[g];
      if (pin == null) continue;
      _traceTimes.putIfAbsent(g, () => []).add(sim.timeNs);
      _traceLevels.putIfAbsent(g, () => []).add(_levelCode(pin.level));
    }
  }

  /// Runs [wallUs] microseconds of real time at the chosen speed, when
  /// running.
  void advance(int wallUs) {
    if (!_running) return;
    _owedUs = min(_owedUs + wallUs * _speed, _maxOwedUs * _speed);
    final before = sim.timeNs;
    _tick
      ..reset()
      ..start();
    while (_owedUs >= 1 && _tick.elapsedMicroseconds < _tickBudgetUs) {
      final run = min(_owedUs, _chunkUs.toDouble());
      _runTo(sim.timeNs + (run * nsPerUs).round());
      _owedUs -= run;
      if (halted != null) break;
    }
    _windowWallUs += wallUs;
    _windowSimNs += sim.timeNs - before;
    if (_windowWallUs >= 500000) {
      _achieved = _windowSimNs / (_windowWallUs * nsPerUs);
      _windowWallUs = 0;
      _windowSimNs = 0;
    }
    _settleState();
    _dirty = true;
  }

  /// Whether a frame has anything new since the last one.
  bool get hasNews => _dirty || _running;

  /// The events since the last call, lifecycle first: serial text, problems,
  /// pin changes, part changes and the network.
  List<Map<String, Object?>> drain() {
    final t = sim.timeNs;
    final out = [..._out];
    _out.clear();
    if (_serial.isNotEmpty) {
      out.add(
        sessionOut(SessionKind.serial, t, {
          'port': 'uart0',
          'text': _serial.toString(),
        }),
      );
      _serial.clear();
    }
    for (final p in _newProblems) {
      out.add(sessionOut(SessionKind.problem, p.time, _plainMap(p.toJson())));
    }
    _newProblems.clear();
    for (final g in _traceTimes.keys) {
      out.add(
        sessionOut(SessionKind.pin, t, {
          'gpio': g,
          'pin': sim.board.labelOf(g),
          'times': _traceTimes[g]!,
          'levels': _traceLevels[g]!,
        }),
      );
    }
    _traceTimes.clear();
    _traceLevels.clear();
    if (partEvents) {
      for (final u in _changedParts.values) {
        out.add(
          sessionOut(SessionKind.part, u.time, {
            'part': u.id,
            'kind': u.kind,
            'state': _plainMap(u.state),
          }),
        );
      }
    }
    _changedParts.clear();
    if (_hasNetwork) {
      final version = Object.hash(_epoch, sim.network.version);
      if (version != _networkSent) {
        _networkSent = version;
        out.add(
          sessionOut(SessionKind.net, t, {
            'network': _plainMap(sim.network.view()),
          }),
        );
      }
    }
    return out;
  }

  /// Queues an event of [kind] to go out with the next [drain].
  void queue(String kind, Map<String, Object?> data) =>
      _out.add(sessionOut(kind, sim.timeNs, data));

  Map<String, Object?>? get _sketchErrorJson => switch (sim.sketchError) {
    null => null,
    final e => {
      'message': e.message,
      'line': e.loc.line,
      'column': e.loc.column,
      'describe': e.describe,
    },
  };

  /// Everything a screen needs to draw now, as one `frame` event.
  Map<String, Object?> frame() {
    _dirty = false;
    final w = sim.wiring;
    final nets = w.network.nets;
    return sessionOut(SessionKind.frame, sim.timeNs, {
      'epoch': _epoch,
      'state': _state,
      'running': _running,
      'speed': _speed,
      'achieved': _achieved,
      'halted': halted,
      'runsOn': runsOn,
      'sketchError': ?_sketchErrorJson,
      'parts': {for (final p in w.parts.values) p.id: _plain(p.state)},
      'volts': [for (final n in nets) n.voltage],
      'floating': [for (final n in nets) n.floating && !n.isRail],
      'amps': {
        for (final MapEntry(key: id, value: els) in _elements.entries)
          id: els.fold<double>(
            0,
            (m, e) => e.current.abs() > m ? e.current.abs() : m,
          ),
      },
      'pins': {
        for (final MapEntry(key: g, value: p) in w.pins.entries)
          '$g': [p.drive.index, _levelCode(p.level)],
      },
    });
  }

  /// How the code runs here, in a line.
  String get runsOn => sim.simulatorNote;

  Map<String, Object?> _summary() => {
    'state': _state,
    'target': spec.target,
    'fidelity': spec.fidelity,
    'board': sim.circuit.board,
    'runsOn': runsOn,
    't': sim.timeNs,
    'running': _running,
    'speed': _speed,
    'epoch': _epoch,
    'frames': frames,
    'halted': ?halted,
    'label': ?spec.label,
    'note': ?spec.note,
  };

  /// What a session reports about itself.
  Map<String, Object?> get summary => _summary();

  /// Runs [ms] of simulated time from now as fast as it can, with [events]
  /// part way (`{at, do, ...}`, times from now), and says what it printed,
  /// what was wrong, how each wired pin moved and, on a board with a radio,
  /// its network. With [wallMs], stops with a timeout once that much real
  /// time has gone.
  Map<String, Object?> runFor(
    int ms, {
    List<Map<String, Object?>> events = const [],
    int? wallMs,
  }) {
    final wasRunning = _running;
    _running = false;
    final start = sim.timeNs;
    final end = start + ms * nsPerMs;
    final serialFrom = sim.serialText.length;
    final board = sim.board;
    final gpios = <int>{
      for (final n in sim.circuit.nets)
        for (final p in n.pins)
          if (p.isBoard) ?board.resolve(p.pin)?.gpio,
    }.toList()..sort();
    final limit = sim.historyLimit;
    sim.historyLimit = max(limit, 1 << 22);
    final changesFrom = {for (final g in gpios) g: sim.history(g).length};
    final wall = Stopwatch()..start();
    void runTo(int t) {
      while (sim.timeNs < t) {
        final next = min(t, sim.timeNs + 10 * nsPerMs);
        sim.runUntilNs(next);
        if (wallMs != null && wall.elapsedMilliseconds > wallMs) {
          sim.historyLimit = limit;
          throw ApiError(
            'timeout',
            'The simulation took longer than $wallMs ms of real time, so it '
                'was stopped. Ask for a shorter run',
          );
        }
      }
    }

    // What happens part way, in time order: a line typed into serial, a page
    // fetched, a message published, the phone over Bluetooth LE.
    final steps = [...events]
      ..sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));
    final missed = <String>[];
    for (final e in steps) {
      runTo(min(start + (e['at'] as int) * nsPerMs, end));
      final what = '${e['do']}';
      if (what == 'serial') {
        sim.writeSerial('${e['text']}\n');
      } else if (!sim.networkAction(what, e)) {
        missed.add('At ${e['at']} ms, $what did not happen: ${whyNot(what)}');
      }
    }
    runTo(end);
    final halt = halted;
    final result = {
      'ms': ms,
      'serial': sim.serialText.substring(serialFrom),
      'problems': [for (final p in sim.problems) p.toJson()],
      'pins': {
        for (final g in gpios)
          board.labelOf(g): {
            'changes': sim.history(g).length - changesFrom[g]!,
            'level': switch (sim.wiring.pins[g]?.level) {
              true => 'high',
              false => 'low',
              null => 'floating',
            },
          },
      },
      'parts': {for (final p in sim.wiring.parts.values) p.id: p.state},
      'halted': ?halt,
      'runs_on': sim.simulatorNote,
      if (_hasNetwork) 'network': sim.network.view(),
      if (missed.isNotEmpty) 'missed': missed,
    };
    sim.historyLimit = limit;
    _running = wasRunning && halt == null;
    _dirty = true;
    _settleState();
    return jsonDecode(jsonEncode(result)) as Map<String, Object?>;
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await sim.dispose();
  }
}

/// Why a network action did not happen, in a line.
String whyNot(String action) => switch (action) {
  'publish' => 'the circuit has no MQTT broker.',
  'connect' => 'the board is not advertising over Bluetooth LE.',
  'fetch' => 'the browser could not reach the board.',
  _ => 'the phone is not connected, or that characteristic takes no writes.',
};

/// Checks the `events` of a batch run, each `{at, do, ...}`: `do` is
/// `serial` with `text`, or a network action. Throws with what is wrong.
List<Map<String, Object?>> sessionRunEvents(Object? raw, int ms) {
  if (raw == null) return const [];
  if (raw is! List) throw ApiError('invalid', 'events is a list');
  final kinds = {
    'serial': ['text'],
    ...sessionNetActions,
  };
  return [
    for (final e in raw)
      if (e is! Map || e['at'] is! int || !kinds.containsKey(e['do']))
        throw ApiError(
          'invalid',
          'each event is {at: ms, do: ${kinds.keys.join(' | ')}, ...}',
        )
      else if ((e['at'] as int) < 0 || (e['at'] as int) > ms)
        throw ApiError(
          'invalid',
          'an event at ${e['at']} ms is outside the run of $ms ms',
        )
      else if (kinds[e['do']]!.where((k) => e[k] == null).firstOrNull
          case final k?)
        throw ApiError('invalid', '${e['do']} needs $k')
      else
        e.cast<String, Object?>(),
  ];
}

/// Part states are plain maps already, but a list inside may be a typed
/// or unmodifiable view; copying keeps them sendable between isolates.
Object? _plain(Object? v) => switch (v) {
  Map() => {for (final e in v.entries) '${e.key}': _plain(e.value)},
  List() => [for (final x in v) _plain(x)],
  _ => v,
};

Map<String, Object?> _plainMap(Map<String, Object?> v) =>
    _plain(v)! as Map<String, Object?>;

/// Runs a fresh copy of [spec] flat out for one second of real time and
/// says how many times faster than real time it went, as
/// "9.2 x real time, 145 million instructions a second".
String measureSessionSpeed(
  SessionSpec spec, {
  Duration wall = const Duration(seconds: 1),
}) {
  final sim = spec.build();
  try {
    if (sim.chip == null || sim.interpreted) {
      final clock = Stopwatch()..start();
      while (clock.elapsed < wall &&
          (sim.sketchError?.describe ?? sim.chip?.halted) == null) {
        sim.runUntilNs(sim.timeNs + 5 * nsPerMs);
      }
      clock.stop();
      final factor = sim.timeNs / (clock.elapsedMicroseconds * nsPerUs);
      // A sketch that stopped at once never ran, so there is no speed.
      if (!factor.isFinite || sim.timeNs == 0) {
        return 'The code stopped before it ran, so there is no speed to give.';
      }
      return '${factor.toStringAsFixed(1)} x real time on the interpreter';
    }
    final clock = Stopwatch()..start();
    final startInstr = sim.chip?.instructions ?? 0;
    while (clock.elapsed < wall) {
      sim.runFor(const Duration(milliseconds: 5));
      if (sim.chip?.halted != null) break;
    }
    clock.stop();
    final factor = sim.timeNs / (clock.elapsedMicroseconds * nsPerUs);
    final instr = (sim.chip?.instructions ?? 0) - startInstr;
    final mips = instr / clock.elapsedMicroseconds;
    return '${factor.toStringAsFixed(1)} x real time, '
        '${mips.toStringAsFixed(0)} million instructions a second';
  } finally {
    unawaited(sim.dispose());
  }
}
