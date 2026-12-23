/// What the simulator screens draw from: the circuit as read, its wiring
/// for the drawing and the meter, and the events of the session the
/// engine runs it in. One controller serves the block and its full-screen
/// view, so opening full screen carries on the same run. Every control
/// is a `session.*` command (`lib/api/session_calls.dart`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show MakerCap;
import 'package:omniden_engine/omniden_engine.dart' show SessionKind;
import 'package:omniden_sim/omniden_sim.dart';

import '../../api/catalog_calls.dart';
import '../../api/session_calls.dart';
import '../../tools/terminal/terminal_text.dart';
import 'sim_host.dart';

export 'sim_host.dart' show SimSource;

/// One problem the simulator found, as the screen shows it.
class SimProblem {
  SimProblem.fromJson(Map<String, Object?> j)
    : code = '${j['code']}',
      danger = j['severity'] == 'danger',
      message = '${j['message']}',
      physics = '${j['physics']}',
      where = [...(j['where'] as List? ?? const []).map((w) => '$w')];

  final String code;
  final bool danger;
  final String message;
  final String physics;

  /// The parts and board pins at fault: "led1", "board.D9".
  final List<String> where;
}

/// Why an edited sketch could not run on the interpreter, with where.
class SketchProblem {
  SketchProblem.fromJson(Map<String, Object?> j)
    : message = '${j['message']}',
      line = (j['line'] as num?)?.toInt() ?? 0,
      column = (j['column'] as num?)?.toInt() ?? 0,
      describe = '${j['describe'] ?? j['message']}';

  final String message;

  /// 1-based, or 0 when it is not known.
  final int line;
  final int column;

  /// "Line 4, column 19: ..." as the screen shows it.
  final String describe;
}

/// The recent level changes on one pin, for the logic view.
class PinTrace {
  final times = <int>[];

  /// 1 high, 0 low, -1 floating.
  final levels = <int>[];

  static const limit = 6000;

  void add(List<int> t, List<int> l) {
    times.addAll(t);
    levels.addAll(l);
    if (times.length > limit) {
      times.removeRange(0, times.length - limit);
      levels.removeRange(0, levels.length - limit);
    }
  }
}

/// What a meter probe touches: a net, or a part.
sealed class ProbeTarget {
  const ProbeTarget();
}

class NetProbe extends ProbeTarget {
  const NetProbe(this.net);
  final int net;

  @override
  bool operator ==(Object other) => other is NetProbe && other.net == net;

  @override
  int get hashCode => net.hashCode;
}

class PartProbe extends ProbeTarget {
  const PartProbe(this.part);
  final String part;

  @override
  bool operator ==(Object other) => other is PartProbe && other.part == part;

  @override
  int get hashCode => part.hashCode;
}

/// A listenable the controller pings.
class SimSignal extends ChangeNotifier {
  void ping() => notifyListeners();
}

class SimController extends ChangeNotifier {
  /// Runs [source] in a session that [host] opens.
  SimController(this.source, {required SimHostFactory host})
    : load = loadCircuit(source.circuit) {
    final c = load.circuit;
    if (!load.ok || c == null) {
      error = load.errors.isEmpty
          ? 'This circuit did not load.'
          : 'This circuit did not load: ${load.errors.first.message}';
      return;
    }
    circuit = c;
    board = boardById(c.board)!;
    wiring = Wiring.build(c);
    _host = host(source);
    _sub = _host!.events.listen(_onEvent);
    watchPins(defaultWatchedPins());
  }

  final SimSource source;
  final CircuitLoad load;
  late final Circuit circuit;
  late final BoardSpec board;

  /// The circuit built on this side too, for net numbers and pin names.
  /// It matches the running one net for net, as both build the same way.
  late final Wiring wiring;
  SimHost? _host;
  StreamSubscription<Map<String, Object?>>? _sub;

  /// Why nothing can run, in plain words.
  String? error;

  /// What the session's controls can do on its board and target from this
  /// device, as the engine answered `session.open`. Nothing is greyed
  /// until it has opened.
  SupportView support = SupportView.unknown;

  /// Where the program runs: `sim.chip` or `sim.interp`, once open.
  String? target;

  /// Why [cap] is greyed on this session, or null when it works.
  String? whyNot(MakerCap cap) => support.whyNot(cap);

  int _epoch = 0;
  int timeNs = 0;
  bool running = false;
  double speed = 1;
  double achieved = 0;
  String? halted;
  String? measured;

  /// Why the interpreted sketch stopped or did not start, when it did.
  SketchProblem? sketchProblem;

  /// The nets a step of the wiring lights, by their index in [wiring].
  Set<int> lit = const {};
  Map<String, Map<String, Object?>> parts = {};
  List<double> volts = const [];
  List<bool> floating = const [];
  Map<String, double> amps = const {};

  /// Each board GPIO's drive (a [Drive] index) and level (1, 0 or -1).
  Map<int, (int, int)> pins = const {};
  final List<SimProblem> problems = [];

  /// The simulated network as the board sees it, on a board with a radio:
  /// its Wi-Fi, the browser's pages, the broker's messages and the phone's
  /// view of its Bluetooth LE ([NetworkView.view]). Null until it reports.
  Map<String, Object?>? network;

  /// Why the Network tool has nothing to show, from the engine's answer:
  /// the board has no radio, or its target simulates none. Null when it
  /// shows the network.
  String? get networkWhyNot {
    final wifi = whyNot(MakerCap.wifi);
    if (wifi == null || whyNot(MakerCap.ble) == null) return null;
    return wifi;
  }

  /// Whether the Network tool has something to show.
  bool get hasNetwork => error == null && networkWhyNot == null;
  final Map<int, PinTrace> traces = {};
  final terminal = TerminalBuffer();
  final plot = PlotData();
  final _serialOut = StreamController<List<int>>.broadcast();
  final StringBuffer _serialText = StringBuffer();

  /// Told when the drawing, the parts' controls or the problems change.
  final drawing = SimSignal();

  /// Told on every frame, for the simulated time and the run bar.
  final clock = SimSignal();

  /// The problem picked to light up in the drawing.
  SimProblem? selected;

  /// What the meter reads, when it is on.
  ProbeTarget? probe;

  /// Whether the run should go on when it is in view.
  bool _wantRun = false;
  final Set<Object> _visible = {};

  /// Serial bytes as the program prints them, for the terminal.
  Stream<List<int>> get serialBytes => _serialOut.stream;

  /// Everything the program printed since the last reset.
  String get serialText => _serialText.toString();

  Duration get time => Duration(microseconds: timeNs ~/ 1000);

  List<int> get watched => List.unmodifiable(_watched);
  final List<int> _watched = [];

  bool get canRun => _host != null;

  /// The GPIOs the circuit wires, lowest first.
  List<int> get usedGpios {
    final out = <int>{};
    for (final n in circuit.nets) {
      for (final p in n.pins) {
        if (!p.isBoard) continue;
        final r = board.resolve(p.pin);
        if (r?.gpio != null) out.add(r!.gpio!);
      }
    }
    return out.toList()..sort();
  }

  /// The pins the logic view shows first: the ones the circuit uses, then
  /// the serial transmit pin.
  List<int> defaultWatchedPins() => usedGpios.take(4).toList();

  /// The net a part pin or a board pin is on.
  Net? netOf(String label) {
    final dot = label.indexOf('.');
    if (dot < 0) return null;
    final owner = label.substring(0, dot);
    final pin = label.substring(dot + 1);
    if (owner == 'board') {
      final r = board.resolve(pin);
      if (r == null) return null;
      if (r.gpio != null) return wiring.pins[r.gpio]?.net;
      if (r.rail != null) return wiring.rails[r.rail];
      return null;
    }
    if (!wiring.parts.containsKey(owner)) return null;
    final def = wiring.parts[owner]!.kind.pin(pin);
    return def == null ? null : wiring.netOf(owner, def.name);
  }

  /// The voltage on net [index] as the last frame had it, or null while it
  /// floats.
  double? voltsOn(int index) {
    if (index >= volts.length) return null;
    if (index < floating.length && floating[index]) return null;
    return volts[index];
  }

  /// One event of the session: a frame to draw, or what is new since the
  /// last one (serial text, a problem, a pin's changes, the network, a new
  /// state).
  void _onEvent(Map<String, Object?> e) {
    final data = (e['data'] as Map?)?.cast<String, Object?>() ?? const {};
    switch (e['kind']) {
      case simHostOpened:
        target = data['target'] as String?;
        support = SupportView({
          for (final c in data['capabilities'] as List? ?? const [])
            if (c is Map) '${c['name']}': SupportAnswer.fromJson(c),
        });
        notifyListeners();
      case SessionKind.error when e['fatal'] == true:
        error = 'The simulator did not start. ${data['message']}';
        notifyListeners();
      case SessionKind.frame:
        _onFrame(data, e['t'] as int?);
      case SessionKind.state:
        final epoch = data['epoch'] as int?;
        final restarted = epoch != null && _restart(epoch);
        final wasRunning = running;
        running = data['state'] == 'running';
        _show(drawn: restarted, clockMoved: running != wasRunning);
      case SessionKind.serial:
        final text = '${data['text'] ?? ''}';
        _serialText.write(text);
        final bytes = text.codeUnits;
        for (final l in terminal.receive(bytes, DateTime.now())) {
          plot.add(l.text);
        }
        _serialOut.add(bytes);
        _show(drawn: true);
      case SessionKind.problem:
        final sp = SimProblem.fromJson(data);
        if (problems.any(
          (q) => q.code == sp.code && listEquals(q.where, sp.where),
        )) {
          return;
        }
        problems.add(sp);
        _show(drawn: true);
      case SessionKind.pin:
        traces
            .putIfAbsent(data['gpio'] as int, PinTrace.new)
            .add(
              (data['times'] as List).cast<int>(),
              (data['levels'] as List).cast<int>(),
            );
        _show(drawn: false);
      case SessionKind.net:
        network = (data['network'] as Map).cast<String, Object?>();
        _show(drawn: true);
    }
  }

  /// Clears what the last power-on showed when [epoch] is a new one.
  bool _restart(int epoch) {
    if (epoch == _epoch) return false;
    _epoch = epoch;
    problems.clear();
    traces.clear();
    terminal.clear();
    plot.clear();
    _serialText.clear();
    selected = null;
    return true;
  }

  void _onFrame(Map<String, Object?> f, int? t) {
    final oldParts = parts;
    final oldPins = pins;
    final oldHalted = halted;
    final restarted = _restart((f['epoch'] as int?) ?? _epoch);
    timeNs = t ?? timeNs;
    final wasRunning = running;
    running = f['running'] == true;
    speed = (f['speed'] as num?)?.toDouble() ?? speed;
    achieved = (f['achieved'] as num?)?.toDouble() ?? achieved;
    halted = f['halted'] as String?;
    sketchProblem = switch (f['sketchError']) {
      final Map e => SketchProblem.fromJson(e.cast<String, Object?>()),
      _ => null,
    };
    // Code that did not compile, or stopped on an error, is not running:
    // the bar offers Run again and the error is what shows.
    if (sketchProblem != null && !running) _wantRun = false;
    if (f['parts'] case final Map raw) {
      parts = {
        for (final e in raw.entries)
          '${e.key}': (e.value as Map).cast<String, Object?>(),
      };
    }
    if (f['volts'] case final List v) {
      volts = [for (final x in v) (x as num).toDouble()];
    }
    if (f['floating'] case final List v) floating = v.cast<bool>();
    if (f['amps'] case final Map a) {
      amps = {
        for (final e in a.entries) '${e.key}': (e.value as num).toDouble(),
      };
    }
    if (f['pins'] case final Map p) {
      pins = {
        for (final e in p.entries)
          int.parse('${e.key}'): (
            ((e.value as List)[0] as num).toInt(),
            ((e.value as List)[1] as num).toInt(),
          ),
      };
    }
    // The drawing repaints only when something on it changed, so a
    // program that waits costs the screen nothing but the clock.
    _show(
      drawn:
          restarted ||
          halted != oldHalted ||
          !mapEquals(oldPins, pins) ||
          !_sameState(oldParts, parts),
      clockMoved: running != wasRunning,
    );
  }

  /// Tells the views: the drawing when [drawn], the clock at most ten
  /// times a second while it runs.
  void _show({required bool drawn, bool clockMoved = false}) {
    if (_disposed) return;
    // The clock's digits change every frame; ten updates a second read
    // the same and spare the screen most of its work. A frame while paused
    // comes from a step or a reset, and no frame follows it, so it always
    // shows.
    if (drawn ||
        clockMoved ||
        !running ||
        _clockShown.elapsedMilliseconds >= 100) {
      _clockShown.reset();
      clock.ping();
    }
    if (drawn) drawing.ping();
    super.notifyListeners();
  }

  final Stopwatch _clockShown = Stopwatch()..start();

  /// Everything else that changes on screen: the drawing as well as the
  /// clock.
  @override
  void notifyListeners() {
    // A view that lets go of a press as it closes can call in after the
    // controller is gone.
    if (_disposed) return;
    drawing.ping();
    clock.ping();
    super.notifyListeners();
  }

  static bool _sameState(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final e in a.entries) {
        if (!b.containsKey(e.key) || !_sameState(e.value, b[e.key])) {
          return false;
        }
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_sameState(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  Future<Map<String, Object?>> _send(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final host = _host;
    if (host == null || _disposed) return const {'ok': false};
    final r = await host.send(command, args);
    if (r['ok'] == false && r['error'] is Map && !_disposed) {
      debugPrint('Simulator: $command: ${(r['error'] as Map)['message']}');
    }
    return r;
  }

  /// Runs while in view; [pause] stops it.
  void run() {
    _wantRun = true;
    if (_visible.isNotEmpty) unawaited(_send(SessionCalls.run));
  }

  void pause() {
    _wantRun = false;
    unawaited(_send(SessionCalls.pause));
  }

  bool get wantsRun => _wantRun;

  void step() {
    _wantRun = false;
    unawaited(_send(SessionCalls.step, SessionCalls.stepArgs()));
  }

  /// Runs one instruction of the compiled program, on the chip model.
  void stepInstruction() {
    _wantRun = false;
    unawaited(_send(SessionCalls.step, SessionCalls.stepInstructionArgs()));
  }

  void reset() => unawaited(_send(SessionCalls.reset));

  void setSpeed(double value) {
    speed = value;
    unawaited(_send(SessionCalls.speed, SessionCalls.speedArgs(value)));
    notifyListeners();
  }

  /// Works a part's control: `control('btn', 'pressed', true)`.
  void control(String part, String name, Object? value) {
    final state = parts[part];
    if (state != null) {
      parts = {
        ...parts,
        part: {...state, name: value},
      };
      notifyListeners();
    }
    unawaited(
      _send(SessionCalls.input, SessionCalls.inputArgs(part, name, value)),
    );
  }

  /// Sets part [part]'s property [name] while it runs. A resistor's value
  /// or a control takes it at once; any other property restarts the run.
  void setProp(String part, String name, Object? value) => unawaited(
    _send(SessionCalls.prop, SessionCalls.propArgs(part, name, value)),
  );

  /// The simulated browser asks the board for [url]: a full address or a
  /// path such as `/led?on=1` on whatever address the board has.
  void fetch(String url) =>
      unawaited(_send(SessionCalls.net, SessionCalls.fetchArgs(url)));

  /// Another device on the network publishes [payload] on [topic].
  void publish(String topic, String payload) => unawaited(
    _send(SessionCalls.net, SessionCalls.publishArgs(topic, payload)),
  );

  /// The simulated phone connects to the board over Bluetooth LE, or lets
  /// go.
  void bleConnect(bool connect) =>
      unawaited(_send(SessionCalls.net, SessionCalls.bleArgs(connect)));

  /// The phone writes [value] to [characteristic] (`service/char`).
  void bleWrite(String characteristic, String value) => unawaited(
    _send(SessionCalls.net, SessionCalls.bleWriteArgs(characteristic, value)),
  );

  /// Sends [text] to the program's serial input.
  void writeSerial(String text) =>
      unawaited(_send(SessionCalls.serialWrite, SessionCalls.serialArgs(text)));

  void watchPins(List<int> gpios) {
    _watched
      ..clear()
      ..addAll(gpios);
    traces.removeWhere((g, _) => !gpios.contains(g));
    unawaited(_send(SessionCalls.watch, SessionCalls.watchArgs(gpios)));
    notifyListeners();
  }

  /// Runs a copy flat out for a second and reports the speed.
  Future<void> measureSpeed() async {
    measured = null;
    notifyListeners();
    final r = await _send(SessionCalls.speed, SessionCalls.measureArgs());
    if (r['session'] case {'measured': final String m}) {
      measured = m;
      debugPrint('Simulator speed: $m');
      notifyListeners();
    }
  }

  void select(SimProblem? p) {
    selected = identical(selected, p) ? null : p;
    notifyListeners();
  }

  /// Lights the nets [pins] are on (`board.D9`, `r1.a`) in the drawing,
  /// or none when empty.
  void light(Iterable<String> pins) {
    lit = netsOf(pins);
    notifyListeners();
  }

  /// The indexes in [wiring] of the nets [pins] are on.
  Set<int> netsOf(Iterable<String> pins) => {
    for (final p in pins)
      if (netOf(p) case final n?) n.index,
  };

  void setProbe(ProbeTarget? target) {
    if (probe == target) return;
    probe = target;
    notifyListeners();
  }

  /// A view of the simulator says whether it is on screen. The run goes on
  /// only while at least one is.
  void setVisible(Object viewer, bool visible) {
    final before = _visible.isNotEmpty;
    if (visible) {
      _visible.add(viewer);
    } else {
      _visible.remove(viewer);
    }
    final now = _visible.isNotEmpty;
    if (before == now || !_wantRun) return;
    unawaited(_send(now ? SessionCalls.run : SessionCalls.pause));
  }

  /// The problems that point at [id] (a part id or "board.D9").
  Iterable<SimProblem> problemsAt(String id) =>
      problems.where((p) => p.where.contains(id));

  var _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    unawaited(_host?.dispose());
    unawaited(_serialOut.close());
    drawing.dispose();
    clock.dispose();
    super.dispose();
  }
}
