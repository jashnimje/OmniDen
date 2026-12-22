/// Runs a lesson's or an exercise's check: in the simulator, against the
/// compiled program, or against what the real board printed and what the
/// learner saw and measured.
library;

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../devices/serial_lines.dart';
import 'lesson.dart';

/// One expectation of a check and whether it held.
class CheckLine {
  const CheckLine(this.want, this.ok, this.got);

  /// What the check expects, in words.
  final String want;
  final bool ok;

  /// What happened instead, or what was seen.
  final String got;

  Map<String, Object?> toJson() => {'want': want, 'ok': ok, 'got': got};
}

/// What a check found.
class CheckResult {
  const CheckResult({
    required this.kind,
    required this.passed,
    required this.where,
    this.lines = const [],
    this.serial = '',
    this.problems = const [],
    this.ranMs = 0,
    this.skipped,
    this.todo = const [],
    this.sketchError,
  });

  final String kind;

  /// True or false, or null when the check could not run here ([skipped]
  /// says why) or is waiting on the learner ([todo] says what to do).
  final bool? passed;

  /// `simulator` or `board`.
  final String where;
  final List<CheckLine> lines;
  final String serial;
  final List<Problem> problems;
  final int ranMs;
  final String? skipped;
  final List<String> todo;

  /// Why an edited sketch could not run on the interpreter, or stopped, as
  /// `{message, line, column, kind}`. Line and column are 0 when unknown.
  final Map<String, Object?>? sketchError;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'passed': passed,
    'where': where,
    'expect': [for (final l in lines) l.toJson()],
    if (serial.isNotEmpty)
      'serial': serial.length > 4000
          ? '${serial.substring(0, 4000)}...'
          : serial,
    if (problems.isNotEmpty) 'problems': [for (final p in problems) p.toJson()],
    if (where == 'simulator') 'ranMs': ranMs,
    'skipped': ?skipped,
    if (todo.isNotEmpty) 'todo': todo,
    'sketchError': ?sketchError,
  };
}

/// A sketch problem as a check result carries it.
Map<String, Object?> sketchErrorJson(SketchError e) => {
  'message': e.message,
  'line': e.loc.line,
  'column': e.loc.column,
  'kind': e.kind.name,
  'describe': e.describe,
};

/// The lines of serial text, without their endings.
List<String> serialLinesOf(String text) => [
  for (final l in text.split('\n'))
    if (l.replaceAll('\r', '').trim().isNotEmpty) l.replaceAll('\r', ''),
];

/// Runs [check] on [circuit] (the simulator's format) with the compiled
/// program [hex].
CheckResult runCheckInSimulator(
  LessonCheck check, {
  required String circuit,
  required String hex,
}) {
  if (check.kind == 'manual') {
    return CheckResult(
      kind: check.kind,
      passed: null,
      where: 'simulator',
      todo: [check.prompt ?? 'Tick it when it is done.'],
    );
  }
  final sim = Simulation.load(circuit, hex: hex)..historyLimit = 1 << 20;
  return _judge(_SimRun(sim, check)..go());
}

/// Runs [check] on [circuit] with the sketch [source] on the offline
/// interpreter instead of a compiled program, for code the learner edited
/// on a device with no compiler. The interpreter keeps the board's integer
/// widths; its timing and PWM are approximate, so a duty check reads any
/// PWM above zero as high. A sketch that does not compile fails the check
/// with [CheckResult.sketchError] saying where.
CheckResult runCheckOnInterpreter(
  LessonCheck check, {
  required String circuit,
  required String source,
  String board = 'uno',
}) {
  if (check.kind == 'manual') {
    return CheckResult(
      kind: check.kind,
      passed: null,
      where: 'simulator',
      todo: [check.prompt ?? 'Tick it when it is done.'],
    );
  }
  final sim = Simulation.load(circuit, sketch: source)..historyLimit = 1 << 20;
  if (sim.chip == null) {
    final e = sim.sketchError!;
    return CheckResult(
      kind: check.kind,
      passed: false,
      where: 'simulator',
      lines: [CheckLine('the sketch runs', false, e.describe)],
      sketchError: sketchErrorJson(e),
    );
  }
  return _judge(_SimRun(sim, check)..go());
}

/// Runs [check] the way a shipped lesson runs: on the chip model with the
/// compiled [hex] where the board has one, else [source] on the
/// interpreter, as every ESP32-family lesson does.
CheckResult runLessonCheck(
  LessonCheck check, {
  required String circuit,
  String? hex,
  required String source,
}) => hex != null
    ? runCheckInSimulator(check, circuit: circuit, hex: hex)
    : runCheckOnInterpreter(check, circuit: circuit, source: source);

CheckResult _judge(_SimRun run) {
  final check = run.check;
  final sim = run.sim;
  final lines = switch (check.kind) {
    'serial' => _serialLines(check, run.serial),
    'plot' => _plotLines(check, run.serial),
    'meter' => [_meterLine(check, run.meterValue, name: _namer(sim.circuit))],
    'web' => run.webLines(),
    'mqtt' => run.mqttLines(),
    'display' => run.displayLines(),
    _ => run.pinLines(),
  };
  final dangers = [
    for (final p in run.problems)
      if (p.severity == Severity.danger &&
          !check.allowProblems.contains(p.code))
        p,
  ];
  final stopped = run.sketchError;
  final all = [
    ...lines,
    for (final p in dangers) CheckLine('no wiring dangers', false, p.message),
    if (stopped != null) CheckLine('the sketch runs', false, stopped.describe),
  ];
  return CheckResult(
    kind: check.kind,
    passed: all.every((l) => l.ok),
    where: 'simulator',
    lines: all,
    serial: run.serial,
    problems: [
      for (final p in run.problems)
        if (p.severity == Severity.danger || _inCircuit(p, sim)) p,
    ],
    ranMs: run.ranMs,
    sketchError: stopped == null ? null : sketchErrorJson(stopped),
  );
}

/// Whether a warning is about a part or a board pin the circuit wires up.
/// Reading one pin reads its whole port, so the simulator also warns about
/// the unwired pins beside it, which say nothing about this circuit.
bool _inCircuit(Problem p, Simulation sim) {
  final used = <int>{
    for (final n in sim.circuit.nets)
      for (final ref in n.pins)
        if (ref.isBoard) ?sim.board.resolve(ref.pin)?.gpio,
  };
  return p.where.every((w) {
    final ref = PinRef.tryParse(w);
    if (ref == null || !ref.isBoard) return true;
    final gpio = sim.board.resolve(ref.pin)?.gpio;
    return gpio == null || used.contains(gpio);
  });
}

/// Checks [check] against a run on the real board: [serial] is what it
/// printed, [reading] what the learner measured with the meter, and [seen]
/// whether they saw what the prompt describes.
CheckResult checkOnBoard(
  LessonCheck check, {
  String serial = '',
  num? reading,
  bool? seen,
}) {
  final todo = <String>[];
  List<CheckLine> lines = const [];
  bool? passed;
  switch (check.kind) {
    case 'serial':
      lines = _serialLines(check, serial);
      passed = lines.every((l) => l.ok);
    case 'plot':
      lines = _plotLines(check, serial);
      passed = lines.every((l) => l.ok);
    case 'meter':
      if (reading == null) {
        todo.add('${check.prompt} Then give the reading.');
      } else {
        lines = [_meterLine(check, reading.toDouble())];
        passed = lines.single.ok;
      }
    case 'pin':
      if (seen == null) {
        todo.add('${check.prompt} Then say whether you saw it.');
      } else {
        lines = [CheckLine(check.prompt!, seen, seen ? 'seen' : 'not seen')];
        passed = seen;
      }
    default:
      if (seen == null) {
        todo.add(check.prompt ?? 'Tick it when it is done.');
      } else {
        passed = seen;
      }
  }
  return CheckResult(
    kind: check.kind,
    passed: passed,
    where: 'board',
    lines: lines,
    serial: serial,
    todo: todo,
  );
}

List<CheckLine> _serialLines(LessonCheck check, String serial) {
  final printed = serialLinesOf(serial);
  final out = <CheckLine>[];
  var at = 0;
  for (final want in check.lines) {
    final found = printed.indexWhere((l) => serialLineMatches(want, l), at);
    if (found < 0) {
      final last = printed.isEmpty ? 'nothing was printed' : printed.last;
      out.add(
        CheckLine(
          'prints "$want"',
          false,
          at >= printed.length
              ? 'nothing more was printed after the lines before it'
              : 'not printed after the lines before it; the last line was '
                    '"${last.trim()}"',
        ),
      );
      at = printed.length;
    } else {
      out.add(CheckLine('prints "$want"', true, printed[found].trim()));
      at = found + 1;
    }
  }
  return out;
}

List<CheckLine> _plotLines(LessonCheck check, String serial) {
  final values = <double>[
    for (final line in serialLinesOf(serial))
      for (final v in serialPlotValues(line))
        if (v.name == check.value) v.value,
  ];
  final lo = check.min!, hi = check.max!;
  final want =
      '${check.samples} or more values of ${check.value}, each from $lo to $hi';
  if (values.length < check.samples) {
    return [
      CheckLine(
        want,
        false,
        values.isEmpty
            ? 'no ${check.value} values were printed'
            : 'only ${values.length} arrived',
      ),
    ];
  }
  final out = values.where((v) => v < lo || v > hi).toList();
  return [
    CheckLine(
      want,
      out.isEmpty,
      out.isEmpty
          ? '${values.length} values, from ${_fmt(_min(values))} to '
                '${_fmt(_max(values))}'
          : '${out.length} of ${values.length} out of range, such as '
                '${_fmt(out.first)}',
    ),
  ];
}

/// A part or pin of [c] by the name the learner sees: a part's label (the
/// Blue LED rather than led1), and a board pin as the board names it.
String Function(String) _namer(Circuit c) => (ref) {
  final dot = ref.indexOf('.');
  final owner = dot < 0 ? ref : ref.substring(0, dot);
  final pin = dot < 0 ? null : ref.substring(dot + 1);
  if (owner == 'board') return pin ?? ref;
  final label = c.part(owner)?.label;
  if (label == null) return ref;
  return pin == null ? 'the $label' : 'the $label $pin';
};

CheckLine _meterLine(
  LessonCheck check,
  double? value, {
  String Function(String)? name,
}) {
  final n = name ?? (String r) => r;
  final unit = check.measure == 'volts' ? 'V' : 'mA';
  final what = check.measure == 'volts'
      ? 'volts from ${n(check.between![0])} to ${n(check.between![1])}'
      : 'current through ${n(check.through!)}';
  return CheckLine(
    '$what between ${check.min} and ${check.max} $unit',
    value != null && value >= check.min! && value <= check.max!,
    value == null ? 'no reading' : '${_fmt(value)} $unit',
  );
}

double _min(List<double> v) => v.reduce((a, b) => a < b ? a : b);
double _max(List<double> v) => v.reduce((a, b) => a > b ? a : b);
String _fmt(num v) => v == v.roundToDouble() && v.abs() < 1e6
    ? v.toStringAsFixed(0)
    : v.toStringAsFixed(v.abs() < 10 ? 3 : 1);

/// One run of a check in the simulator, across any resets it makes.
class _SimRun {
  _SimRun(this.sim, this.check);

  final Simulation sim;
  final LessonCheck check;
  SketchError? sketchError;
  BrowserRequest? _fetch;
  List<String>? _shown;

  final _serial = StringBuffer();
  final _problems = <String, Problem>{};

  /// Pin changes so far, with times on the check's own timeline.
  final Map<int, List<(int, bool?)>> _changes = {};
  final Map<int, bool?> _startLevel = {};
  int _base = 0;
  double? meterValue;

  String get serial => _serial.toString();
  List<Problem> get problems => _problems.values.toList();
  int get ranMs => (_base + sim.timeNs) ~/ nsPerMs;

  late final _gpios = {for (final p in check.pins) p.pin: _gpio(p.pin)};

  int _gpio(String pin) {
    final g = sim.board.resolve(pin)?.gpio;
    if (g == null) throw ArgumentError('${sim.board.name} has no pin $pin');
    return g;
  }

  void go() {
    for (final g in _gpios.values) {
      _startLevel[g] = sim.wiring.pins[g]?.level;
    }
    final events = <(int, void Function())>[
      for (final s in check.steps) (s.atMs, () => _apply(s)),
      if (check.kind == 'meter' && check.atMs != null)
        (check.atMs!, _readMeter),
      if (check.kind == 'web') (check.atMs!, _fetchPage),
      if (check.kind == 'display' && check.atMs != null)
        (check.atMs!, _readDisplay),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (atMs, act) in events) {
      _runTo(atMs);
      act();
    }
    _runTo(check.runMs);
    if (check.kind == 'meter' && check.atMs == null) _readMeter();
    if (check.kind == 'display' && check.atMs == null) _readDisplay();
    _keep();
  }

  void _runTo(int atMs) {
    final target = atMs * nsPerMs - _base;
    // A stopped sketch leaves the circuit running on its own; a halted
    // chip model stops the run.
    if (target > sim.timeNs && (sim.interpreted || sim.chip?.halted == null)) {
      sim.runUntilNs(target);
    }
    sketchError ??= sim.sketchError;
  }

  void _fetchPage() => _fetch = sim.network.browser.fetch(
    check.url!,
    nowMs: sim.timeNs ~/ nsPerMs,
  );

  void _readDisplay() {
    final p = sim.wiring.parts[check.part];
    _shown = switch (p) {
      Ssd1306Model() => [
        for (final t in check.contains)
          if (p.shows(t)) t,
      ],
      LcdI2cModel() => [...(p.state['lines'] as List).cast<String>()],
      _ => const [],
    };
  }

  void _apply(CheckStep s) {
    switch (s.action) {
      case 'press':
        sim.control(s.part!, 'pressed', true);
      case 'release':
        sim.control(s.part!, 'pressed', false);
      case 'send':
        sim.writeSerial(s.text!);
      case 'fetch':
        sim.network.browser.fetch(s.text!, nowMs: sim.timeNs ~/ nsPerMs);
      case 'publish':
        sim.network.broker?.publish(
          s.part!,
          s.text!,
          timeMs: sim.timeNs ~/ nsPerMs,
        );
      case 'set':
        sim.control(s.part!, s.control!, s.value);
      case 'reset':
        _keep();
        _base += sim.timeNs;
        sim.reset();
    }
  }

  /// Keeps what this power-on printed, changed and found, before a reset
  /// clears it.
  final _published = <BrokerMessage>[];

  void _keep() {
    _serial.write(sim.serialText);
    final topic = check.topic;
    if (topic != null) {
      _published.addAll(sim.network.broker?.fromBoardOn(topic) ?? const []);
    }
    for (final p in sim.problems) {
      _problems.putIfAbsent(p.key, () => p);
    }
    for (final g in _gpios.values) {
      final list = _changes.putIfAbsent(g, () => []);
      for (final c in sim.history(g)) {
        list.add((_base + c.time, c.level));
      }
    }
  }

  void _readMeter() {
    if (check.measure == 'current_ma') {
      final v = sim.partState(check.through!)['current_ma'];
      meterValue = v is num ? v.abs().toDouble() : null;
      return;
    }
    final a = _net(check.between![0]);
    final b = _net(check.between![1]);
    meterValue = a.voltage - b.voltage;
  }

  Net _net(String pin) {
    final ref = PinRef.tryParse(pin)!;
    if (!ref.isBoard) return sim.wiring.netOf(ref.owner, ref.pin);
    final r = sim.board.resolve(ref.pin)!;
    return r.gpio != null
        ? sim.wiring.pins[r.gpio]!.net
        : sim.wiring.rails[r.rail]!;
  }

  List<CheckLine> pinLines() => [for (final p in check.pins) _pinLine(p)];

  List<CheckLine> webLines() {
    final r = _fetch;
    final want = 'the page at ${check.url} answers ${check.status}';
    if (r == null || !r.done) {
      return [CheckLine(want, false, 'the board never answered')];
    }
    return [
      CheckLine(
        want,
        r.status == check.status,
        r.status == -1 ? r.error ?? 'refused' : 'answered ${r.status}',
      ),
      for (final t in check.contains)
        CheckLine(
          'the page holds "$t"',
          _textHas(r.responseBody, t),
          r.responseBody.length > 80
              ? '${r.responseBody.substring(0, 80)}...'
              : r.responseBody,
        ),
    ];
  }

  List<CheckLine> mqttLines() {
    final got = [for (final m in _published) m.text];
    final topic = check.topic!;
    final out = <CheckLine>[
      CheckLine(
        'publishes ${check.samples} or more messages on $topic',
        got.length >= check.samples,
        '${got.length} arrived',
      ),
    ];
    var at = 0;
    for (final want in check.contains) {
      final i = got.indexWhere((g) => serialLineMatches(want, g), at);
      out.add(
        CheckLine(
          'publishes "$want" on $topic',
          i >= 0,
          i >= 0
              ? got[i]
              : (got.isEmpty ? 'nothing' : 'last was "${got.last}"'),
        ),
      );
      if (i >= 0) at = i + 1;
    }
    return out;
  }

  List<CheckLine> displayLines() {
    final shown = _shown ?? const [];
    final isLcd = sim.wiring.parts[check.part] is LcdI2cModel;
    return [
      for (final t in check.contains)
        CheckLine(
          '${check.part} shows "$t"',
          isLcd ? shown.any((l) => _textHas(l, t)) : shown.contains(t),
          isLcd
              ? shown.map((l) => l.trimRight()).join(' / ')
              : (shown.contains(t) ? 'shown' : 'not found'),
        ),
    ];
  }

  static bool _textHas(String text, String want) =>
      want.length >= 2 && want.startsWith('/') && want.endsWith('/')
      ? RegExp(want.substring(1, want.length - 1)).hasMatch(text)
      : text.contains(want);

  CheckLine _pinLine(PinExpect p) {
    final g = _gpios[p.pin]!;
    final changes = _changes[g] ?? const [];
    if (p.atMs != null) {
      final t = p.atMs! * nsPerMs;
      bool? level = _startLevel[g];
      for (final (time, l) in changes) {
        if (time > t) break;
        level = l;
      }
      final word = p.level! ? 'high' : 'low';
      return CheckLine(
        '${p.pin} is $word at ${p.atMs} ms',
        level == p.level,
        level == null ? 'floating' : (level ? 'high' : 'low'),
      );
    }
    final from = p.fromMs! * nsPerMs, to = p.toMs! * nsPerMs;
    bool? level = _startLevel[g];
    var lastTime = from;
    var highNs = 0;
    var rising = 0;
    for (final (time, l) in changes) {
      if (time <= from) {
        level = l;
        continue;
      }
      if (time > to) break;
      if (level == true) highNs += time - lastTime;
      if (l == true && level != true) rising++;
      level = l;
      lastTime = time;
    }
    if (level == true) highNs += to - lastTime;
    final seconds = (to - from) / nsPerSecond;
    final window = 'from ${p.fromMs} to ${p.toMs} ms';
    if (p.edges case (final lo, final hi)) {
      return CheckLine(
        '${p.pin} rises $lo to $hi times $window',
        rising >= lo && rising <= hi,
        'rose $rising times',
      );
    }
    if (p.duty case (final lo, final hi)) {
      final duty = highNs / (to - from);
      return CheckLine(
        '${p.pin} is high ${_pct(lo)} to ${_pct(hi)} of the time $window',
        duty >= lo && duty <= hi,
        'high ${_pct(duty)} of the time',
      );
    }
    final (lo, hi) = p.hz!;
    final hz = rising / seconds;
    return CheckLine(
      '${p.pin} toggles at $lo to $hi Hz $window',
      hz >= lo && hz <= hi,
      '${_fmt(hz)} Hz',
    );
  }

  static String _pct(num share) => '${(share * 100).toStringAsFixed(0)}%';
}
