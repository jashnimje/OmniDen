/// The runner the app and the engine use: load a circuit and a program,
/// run, pause, step, reset and set the speed, watch pins, serial output,
/// part states and problems, and work the parts' controls.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:omniden_interp/omniden_interp.dart';

import '../avr/atmega328p.dart';
import '../boards/boards.dart';
import '../bus/uart.dart';
import '../circuit/circuit.dart';
import '../circuit/validate.dart';
import '../core/chip.dart';
import '../core/hex.dart';
import '../core/pins.dart';
import '../core/problems.dart';
import '../core/time.dart';
import '../network/network_world.dart';
import '../parts/part.dart';
import 'board_hal.dart';
import 'checks.dart';
import 'interpreted_chip.dart';
import 'wiring.dart';

/// One part's state for the app to draw.
class PartUpdate {
  const PartUpdate(this.id, this.kind, this.state, this.time);

  final String id;
  final String kind;
  final Map<String, Object?> state;
  final int time;
}

class _Monitor implements UartEndpoint {
  _Monitor(this.sim);

  final Simulation sim;

  @override
  void uartReceive(int byte) => sim._serialByte(byte);
}

class _MonitorPort implements MonitorPort {
  _MonitorPort(this.bus);
  final UartBus bus;

  @override
  void send(int byte) => bus.send(byte);

  @override
  set onByte(bool Function(int byte)? take) => bus.toChip = take;
}

class Simulation {
  /// Builds [circuit] and, when given, loads [hex] (Intel HEX from
  /// arduino-cli) onto the board's chip. [eeprom] seeds the chip's EEPROM.
  ///
  /// With [sketch] (sketch source) and no program, the sketch runs on the
  /// interpreter with the board's calls answered by the simulator: the way
  /// every board with no chip model runs, the ESP32 family among them, and
  /// the way edited code runs on a device with no compiler. A sketch that
  /// does not compile leaves the circuit running alone, with
  /// [sketchError] saying why.
  Simulation(
    this.circuit, {
    String? hex,
    Uint8List? flash,
    List<int>? eeprom,
    this.sketch,
  }) : _flash = flash ?? (hex == null ? null : parseIntelHex(hex)),
       _eepromSeed = eeprom {
    final board = boardById(circuit.board);
    if (board == null) throw ArgumentError('Unknown board "${circuit.board}".');
    if (_flash != null && board.chip == null) {
      throw UnsupportedError(
        'There is no chip model for the ${board.name} yet, so it cannot run a program. Give its sketch source to run it on the interpreter.',
      );
    }
    if (_flash == null && sketch != null) {
      final b = Board.byId(circuit.board);
      if (b == null) {
        throw UnsupportedError('The interpreter has no ${board.name} board.');
      }
      try {
        _sketch = Sketch.compile(sketch!, board: b);
      } on SketchError catch (e) {
        _compileError = e;
      }
      _store = List.filled(b.eepromSize, 0xff);
      for (final (i, v) in (eeprom ?? const <int>[]).indexed) {
        if (i < _store.length) _store[i] = v & 0xff;
      }
    }
    _build();
  }

  /// Reads [circuitText] (JSON or YAML), validates it, and builds it.
  factory Simulation.load(
    String circuitText, {
    String? hex,
    List<int>? eeprom,
    String? sketch,
  }) => Simulation(
    loadCircuit(circuitText).orThrow,
    hex: hex,
    eeprom: eeprom,
    sketch: hex == null ? sketch : null,
  );

  /// The sketch source run on the interpreter, when there is no program.
  final String? sketch;
  Sketch? _sketch;
  SketchError? _compileError;
  List<int> _store = const [];

  /// The flash key-value store behind Preferences, kept across resets.
  final NvStore nvs = NvStore();

  /// The circuit's simulated network: Wi-Fi, the MQTT broker, the web
  /// servers, the browser and the Bluetooth phone.
  late NetworkWorld network;

  /// Whether the program runs on the interpreter rather than a chip model.
  bool get interpreted => chip is InterpretedChip;

  /// How the code runs here, in a line for the app to show: the chip model,
  /// or "Runs your code, not the real chip. Timing and Wi-Fi are
  /// simulated."
  String get simulatorNote => interpreted || sketch != null
      ? 'Runs your code, not the real chip. Timing and Wi-Fi are simulated.'
      : board.simulatorNote;

  /// Why the sketch could not run, or why it stopped: null while it runs.
  SketchError? get sketchError =>
      _compileError ??
      (chip is InterpretedChip ? (chip as InterpretedChip).run.error : null);

  final Circuit circuit;
  final Uint8List? _flash;
  final List<int>? _eepromSeed;

  late SimClock clock;
  late ProblemLog _problems;
  late Wiring wiring;
  late Checks _checks;
  late UartBus serial;
  Chip? chip;

  final _serialOut = StreamController<String>.broadcast();
  final _pinChanges = StreamController<PinChange>.broadcast();
  final _parts = StreamController<PartUpdate>.broadcast();
  final _problemsOut = StreamController<Problem>.broadcast();

  final StringBuffer _serialText = StringBuffer();
  final StringBuffer _serialChunk = StringBuffer();
  final Map<int, List<PinChange>> _history = {};
  final Set<String> _dirtyParts = {};

  /// Changes kept per pin for the logic view.
  int historyLimit = 4000;

  double _speed = 1;
  Timer? _timer;
  final Stopwatch _wall = Stopwatch();
  int _lastWallUs = 0;
  double _achieved = 0;

  BoardSpec get board => wiring.board;

  /// Text the program printed to Serial since power-on.
  String get serialText => _serialText.toString();

  /// Serial output in chunks as it arrives.
  Stream<String> get serialOutput => _serialOut.stream;

  /// Every pin change, for a live logic view.
  Stream<PinChange> get pinChanges => _pinChanges.stream;

  /// Part states as they change, at most once per part per run slice.
  Stream<PartUpdate> get partStates => _parts.stream;

  /// New problems as they are found.
  Stream<Problem> get problemsFound => _problemsOut.stream;

  List<Problem> get problems => _problems.all;

  /// The recent changes on [gpio], oldest first.
  List<PinChange> history(int gpio) =>
      List.unmodifiable(_history[gpio] ?? const []);

  /// Simulated time since power-on.
  Duration get time => clock.elapsed;
  int get timeNs => clock.now;

  bool get running => _timer != null;

  /// How fast the last running second went, as a multiple of real time.
  double get achievedSpeed => _achieved;

  /// The speed asked for, from 0.25 to 10 times real time.
  double get speed => _speed;
  set speed(double v) => _speed = v.clamp(0.25, 10.0);

  /// The model of part [id].
  T part<T extends PartModel>(String id) {
    final p = wiring.parts[id];
    if (p == null) throw ArgumentError('No part is called "$id".');
    return p as T;
  }

  Map<String, Object?> partState(String id) => part(id).state;

  /// Works a control on a part: `control('btn', 'pressed', true)`.
  void control(String id, String name, Object? value) {
    part(id).control(name, value);
    _flushParts();
  }

  /// Sets property [name] of part [id] while the circuit runs: a
  /// resistor's ohms or a control take it at once; any other property
  /// powers the circuit off and on with it, as [reset] does. Returns
  /// whether it took it without a reset.
  bool setProp(String id, String name, Object? value) {
    final p = part(id);
    if (value == null) {
      p.spec.props.remove(name);
    } else {
      p.spec.props[name] = value;
    }
    final spec = circuit.part(id);
    if (spec != null && !identical(spec.props, p.spec.props)) {
      if (value == null) {
        spec.props.remove(name);
      } else {
        spec.props[name] = value;
      }
    }
    if (value != null && p.setProp(name, value)) {
      _flushParts();
      return true;
    }
    reset();
    return false;
  }

  /// Sends [text] to the program's serial input.
  void writeSerial(String text) {
    for (final c in text.codeUnits) {
      serial.deliver(c & 0xff);
    }
  }

  void _build() => _rebuild(_eepromSeed);

  void _pinChanged(PinChange c) {
    final h = _history.putIfAbsent(c.gpio, () => []);
    h.add(c);
    if (h.length > historyLimit) h.removeRange(0, h.length - historyLimit);
    if (_pinChanges.hasListener) _pinChanges.add(c);
  }

  void _serialByte(int b) {
    final ch = String.fromCharCode(b);
    _serialText.write(ch);
    _serialChunk.write(ch);
  }

  void _flushParts() {
    if (_serialChunk.isNotEmpty) {
      _serialOut.add(_serialChunk.toString());
      _serialChunk.clear();
    }
    if (_dirtyParts.isEmpty) return;
    for (final id in _dirtyParts) {
      final p = wiring.parts[id]!;
      if (_parts.hasListener) {
        _parts.add(PartUpdate(id, p.kind.id, p.state, clock.now));
      }
    }
    _dirtyParts.clear();
  }

  /// Runs [duration] of simulated time as fast as it can, then returns.
  void runFor(Duration duration) =>
      runUntilNs(clock.now + duration.inMicroseconds * nsPerUs);

  void runUntilNs(int time) {
    final c = chip;
    if (c == null) {
      clock.advanceTo(time);
    } else {
      c.runUntil(time);
    }
    _flushParts();
  }

  /// Runs until [done] is true, checking every [every] of simulated time, or
  /// until [limit] passes. Returns whether [done] came true.
  bool runUntil(
    bool Function() done, {
    Duration limit = const Duration(seconds: 10),
    Duration every = const Duration(milliseconds: 1),
  }) {
    final end = clock.now + limit.inMicroseconds * nsPerUs;
    while (clock.now < end) {
      if (done()) return true;
      runFor(every);
      if (chip?.halted != null) return done();
    }
    return done();
  }

  /// One instruction on the chip, or 1 ms with no chip.
  void step() {
    final c = chip;
    if (c == null) {
      clock.advanceTo(clock.now + nsPerMs);
    } else {
      c.step();
    }
    _flushParts();
  }

  /// Runs at [speed] times real time until [pause].
  void start() {
    if (_timer != null) return;
    _wall
      ..reset()
      ..start();
    _lastWallUs = 0;
    var windowWall = 0, windowSim = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 10), (_) {
      final nowUs = _wall.elapsedMicroseconds;
      final wallUs = nowUs - _lastWallUs;
      _lastWallUs = nowUs;
      // Never try to catch up more than 50 ms at once, so a slow device
      // runs slower instead of stalling.
      final simUs = (wallUs * _speed).clamp(0, 50000 * _speed).round();
      final before = clock.now;
      runUntilNs(clock.now + simUs * nsPerUs);
      windowWall += wallUs;
      windowSim += (clock.now - before) ~/ nsPerUs;
      if (windowWall >= 1000000) {
        _achieved = windowSim / windowWall;
        windowWall = 0;
        windowSim = 0;
      }
      if (chip?.halted != null) pause();
    });
  }

  void pause() {
    _timer?.cancel();
    _timer = null;
    _wall.stop();
  }

  /// Powers the circuit off and on: time back to zero, the program from the
  /// start, the problems cleared. Control settings (a knob's position, the
  /// temperature) and the EEPROM are kept.
  void reset() {
    final wasRunning = running;
    pause();
    final controls = {
      for (final p in wiring.parts.values) p.id: p.controlValues,
    };
    final eeprom = chip == null ? null : List<int>.of(chip!.eeprom);
    final savedWifi = network.savedNetwork;
    _serialText.clear();
    _serialChunk.clear();
    _history.clear();
    _dirtyParts.clear();
    _rebuild(eeprom);
    network.remember(savedWifi);
    for (final MapEntry(key: id, value: values) in controls.entries) {
      for (final MapEntry(key: name, value: v) in values.entries) {
        if (name == 'pressed') continue;
        wiring.parts[id]!.control(name, v);
      }
    }
    if (wasRunning) start();
  }

  void _rebuild(List<int>? eeprom) {
    clock = SimClock();
    _problems = ProblemLog()..onProblem = (p) => _problemsOut.add(p);
    wiring = Wiring.build(
      circuit,
      clock: clock,
      problems: _problems,
      onPartChanged: (p) => _dirtyParts.add(p.id),
    );
    for (final pin in wiring.pins.values) {
      pin.onChange = _pinChanged;
    }
    _checks = Checks(wiring)..runStatic();
    serial = UartBus()..attach(_Monitor(this));
    network = NetworkWorld(circuit.network, nowMs: () => clock.now ~/ nsPerMs);
    final flash = _flash;
    if (flash != null && board.chip == 'atmega328p') {
      chip = Atmega328p(
        flash,
        ChipIo(
          clock: clock,
          pins: wiring.pins,
          i2c: wiring.i2c,
          spi: wiring.spi,
          serial: serial,
        ),
        eeprom: eeprom ?? _eepromSeed,
      );
    }
    final compiled = _sketch;
    if (flash == null && compiled != null) {
      if (eeprom != null) _store = eeprom;
      chip = InterpretedChip(
        compiled,
        SimBoardHal(
          wiring: wiring,
          board: compiled.board,
          eeprom: _store,
          nvs: nvs,
          network: network,
          monitor: _MonitorPort(serial),
        ),
        clock: clock,
      );
    }
  }

  /// Stops and closes the streams.
  Future<void> dispose() async {
    pause();
    await Future.wait([
      _serialOut.close(),
      _pinChanges.close(),
      _parts.close(),
      _problemsOut.close(),
    ]);
  }

  /// The checks, for tests that want to run them again.
  Checks get checks => _checks;
}
