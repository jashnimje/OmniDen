/// The part of the simulator that runs the program: it owns a
/// [Simulation], takes commands, and gathers what the screen draws into one
/// frame at a time. Pure Dart, so it runs in a background isolate in the
/// app and on the test's own isolate in widget tests.
library;

import 'dart:async';
import 'dart:math';

import 'package:omniden_engine/omniden_engine.dart' show SimHal;
import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// What a simulator block runs: a circuit and, for a board with a chip
/// model, its compiled program, or a sketch's source for the offline
/// interpreter.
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

  /// Whether the program runs on the interpreter rather than a chip model.
  bool get interpreted => hex == null && sketch != null;

  /// What the simulator leaves out or stands in for, in a line.
  final String? note;
}

/// The commands the screen sends.
abstract final class SimOp {
  static const run = 'run';
  static const pause = 'pause';
  static const step = 'step';
  static const reset = 'reset';
  static const speed = 'speed';
  static const control = 'control';
  static const serial = 'serial';
  static const watch = 'watch';
  static const measure = 'measure';

  /// `{part, name, value}`: a part property while it runs.
  static const prop = 'prop';
}

/// How far one tap on Step runs.
const stepDuration = Duration(milliseconds: 1);

/// The most simulated time a run owes before it gives up catching up, so a
/// slow phone runs slower instead of stalling.
const _maxOwedUs = 200000;

/// Simulated time run at once, and the real time one tick may spend, so
/// the isolate still answers commands between slices.
const _chunkUs = 2000;
const _tickBudgetUs = 12000;

/// Runs one [Simulation] and turns it into frames.
class SimCore {
  SimCore(this.source)
    : sim = Simulation.load(source.circuit, hex: source.hex) {
    _attach();
    if (source.interpreted) {
      try {
        _sketch = Sketch.compile(
          source.sketch!,
          board: Board.byId(sim.circuit.board) ?? Board.uno,
        );
      } on SketchError catch (e) {
        _sketchError = e;
      }
      _startSketch();
    }
  }

  final SimSource source;
  final Simulation sim;

  /// The interpreted sketch, its board hardware and its run, when the
  /// program is source rather than a compiled program.
  Sketch? _sketch;
  SimHal? _hal;
  SketchRun? _run;
  SketchError? _sketchError;
  final _eeprom = List.filled(1024, 0xff);

  void _startSketch() {
    final sketch = _sketch;
    if (sketch == null) return;
    _hal = SimHal(sim, _eeprom);
    _run = sketch.start(_hal!);
  }

  /// Why the program stopped: the chip's halt, or the sketch's error.
  String? get _halted => sim.chip?.halted ?? _sketchError?.describe;

  /// Runs the program to [timeNs] of simulated time: the interpreter first,
  /// then the circuit on its own for whatever the sketch did not run.
  void _runTo(int timeNs) {
    final run = _run;
    if (run != null && run.state == RunState.running && timeNs > sim.timeNs) {
      run.runForMicros((timeNs - sim.timeNs) ~/ nsPerUs);
      if (run.error case final e?) {
        _sketchError ??= e;
      }
      _drainSketchSerial();
    }
    if (timeNs > sim.timeNs) sim.runUntilNs(timeNs);
  }

  void _drainSketchSerial() {
    final hal = _hal;
    if (hal == null || hal.serial.isEmpty) return;
    _serial.write(hal.serial);
    hal.serial.clear();
  }

  double _speed = 1;
  bool _running = false;
  int _epoch = 0;
  final StringBuffer _serial = StringBuffer();
  final List<Problem> _newProblems = [];
  final Set<int> _watched = {};
  final Map<int, List<int>> _traceTimes = {};
  final Map<int, List<int>> _traceLevels = {};
  final List<StreamSubscription<Object?>> _subs = [];
  Map<String, List<Element>> _elements = {};
  double _achieved = 0;
  double _owedUs = 0;
  final Stopwatch _tick = Stopwatch();
  int _windowWallUs = 0;
  int _windowSimNs = 0;
  String? _measured;
  bool _dirty = true;

  bool get running => _running;

  void _attach() {
    _subs
      ..add(sim.serialOutput.listen(_serial.write))
      ..add(sim.problemsFound.listen(_newProblems.add))
      ..add(sim.pinChanges.listen(_onPin));
    _newProblems.addAll(sim.problems);
    _indexElements();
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
    final times = _traceTimes.putIfAbsent(c.gpio, () => []);
    final levels = _traceLevels.putIfAbsent(c.gpio, () => []);
    times.add(c.time);
    levels.add(_levelCode(c.level));
  }

  static int _levelCode(bool? level) => level == null ? -1 : (level ? 1 : 0);

  /// Handles one command from the screen.
  void handle(Map<String, Object?> m) {
    _dirty = true;
    switch (m['op']) {
      case SimOp.run:
        _owedUs = 0;
        _running = _halted == null;
      case SimOp.pause:
        _running = false;
      case SimOp.step:
        _running = false;
        _runTo(sim.timeNs + stepDuration.inMicroseconds * nsPerUs);
      case SimOp.reset:
        sim.reset();
        _afterReset();
      case SimOp.prop:
        // A property with no live path powers the circuit off and on.
        if (!sim.setProp('${m['part']}', '${m['name']}', m['value'])) {
          _afterReset();
        }
      case SimOp.speed:
        _speed = ((m['value'] as num?) ?? 1).toDouble().clamp(0.25, 10.0);
      case SimOp.control:
        sim.control('${m['part']}', '${m['name']}', m['value']);
      case SimOp.serial:
        if (_hal case final hal?) {
          hal.rx.addAll('${m['text']}'.codeUnits);
        } else {
          sim.writeSerial('${m['text']}');
        }
      case SimOp.watch:
        _watched
          ..clear()
          ..addAll((m['pins'] as List? ?? const []).cast<int>());
        _seedWatched();
      case SimOp.measure:
        _measured = measureSpeed(source);
    }
  }

  void _afterReset() {
    sim.pause();
    _epoch++;
    _serial.clear();
    // The checks run again on the rebuilt circuit and report through the
    // problems stream.
    _newProblems.clear();
    _traceTimes.clear();
    _traceLevels.clear();
    _indexElements();
    _seedWatched();
    if (source.interpreted && _sketch != null) {
      _sketchError = null;
      _startSketch();
    }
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
      if (_halted != null) break;
    }
    _windowWallUs += wallUs;
    _windowSimNs += sim.timeNs - before;
    if (_windowWallUs >= 500000) {
      _achieved = _windowSimNs / (_windowWallUs * nsPerUs);
      _windowWallUs = 0;
      _windowSimNs = 0;
    }
    if (_halted != null) _running = false;
    _dirty = true;
  }

  Map<String, Object?>? get _sketchErrorJson => switch (_sketchError) {
    null => null,
    final e => {
      'message': e.message,
      'line': e.loc.line,
      'column': e.loc.column,
      'describe': e.describe,
    },
  };

  /// Whether a frame has anything new since the last one.
  bool get hasNews => _dirty || _running;

  /// Everything the screen needs to draw now, and what is new since the
  /// last frame (serial text, problems, pin changes).
  Map<String, Object?> frame() {
    _dirty = false;
    final w = sim.wiring;
    final nets = w.network.nets;
    final f = <String, Object?>{
      'epoch': _epoch,
      't': sim.timeNs,
      'running': _running,
      'speed': _speed,
      'achieved': _achieved,
      'halted': _halted,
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
    };
    if (_serial.isNotEmpty) {
      f['serial'] = _serial.toString();
      _serial.clear();
    }
    if (_newProblems.isNotEmpty) {
      f['problems'] = [for (final p in _newProblems) p.toJson()];
      _newProblems.clear();
    }
    if (_traceTimes.isNotEmpty) {
      f['trace'] = {
        for (final g in _traceTimes.keys)
          '$g': [_traceTimes[g]!, _traceLevels[g]!],
      };
      _traceTimes.clear();
      _traceLevels.clear();
    }
    if (_measured case final m?) {
      f['measured'] = m;
      _measured = null;
    }
    return f;
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await sim.dispose();
  }
}

/// Part states are plain maps already, but a list inside may be a typed
/// or unmodifiable view; copying keeps them sendable between isolates.
Object? _plain(Object? v) => switch (v) {
  Map() => {for (final e in v.entries) '${e.key}': _plain(e.value)},
  List() => [for (final x in v) _plain(x)],
  _ => v,
};

/// Runs a fresh copy of [source] flat out for one second of real time and
/// says how many times faster than real time it went, as
/// "9.2 x real time, 145 million instructions a second".
String measureSpeed(
  SimSource source, {
  Duration wall = const Duration(seconds: 1),
}) {
  if (source.interpreted) {
    final core = SimCore(source);
    final clock = Stopwatch()..start();
    while (clock.elapsed < wall && core._halted == null) {
      core._runTo(core.sim.timeNs + 5 * nsPerMs);
    }
    clock.stop();
    final factor = core.sim.timeNs / (clock.elapsedMicroseconds * nsPerUs);
    unawaited(core.dispose());
    // A sketch that stopped at once never ran, so there is no speed.
    if (!factor.isFinite || core.sim.timeNs == 0) {
      return 'The code stopped before it ran, so there is no speed to give.';
    }
    return '${factor.toStringAsFixed(1)} x real time on the interpreter';
  }
  final sim = Simulation.load(source.circuit, hex: source.hex);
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
  unawaited(sim.dispose());
  return '${factor.toStringAsFixed(1)} x real time, '
      '${mips.toStringAsFixed(0)} million instructions a second';
}
