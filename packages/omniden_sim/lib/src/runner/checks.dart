/// The wiring checks. Static ones read the circuit once it is built; the
/// rest watch every solve. Each explains the physics in one line.
library;

import '../boards/boards.dart';
import '../core/pins.dart';
import '../core/time.dart';
import '../core/problems.dart';
import '../electrical/network.dart';
import '../parts/catalog.dart';
import '../parts/part.dart';
import '../parts/passives.dart';
import 'wiring.dart';

class Checks {
  Checks(this.w) {
    w.network.onGroupSolved = _onGroup;
    w.network.onRailDriver = _onDriver;
    w.network.onRailElement = _onElement;
    for (final pin in w.pins.values) {
      pin.onFloatingRead = _onFloatingRead;
    }
  }

  final Wiring w;

  BoardSpec get board => w.board;
  ProblemLog get problems => w.problems;
  int get _now => w.clock.now;

  void _raise(
    String code,
    Severity s,
    String message,
    String physics,
    String lesson,
    List<String> where,
  ) => problems.raise(
    Problem(
      code: code,
      severity: s,
      message: message,
      physics: physics,
      lesson: lesson,
      where: where,
      time: _now,
    ),
  );

  /// Checks that need no running: run once after building.
  void runStatic() {
    for (final (a, b) in w.joinedRails) {
      _raise(
        'supply_short',
        Severity.danger,
        '${_rail(a)} is wired straight to ${_rail(b)}.',
        'With nothing in between, the supply pushes as much current as it can, which can destroy the USB port or the board\'s regulator.',
        'shorts',
        ['board.${_rail(a)}', 'board.${_rail(b)}'],
      );
    }
    for (final g in w.network.groups) {
      _onGroup(g);
    }
    w.network.railElements.forEach(_onElement);
    for (final net in w.network.nets.where((n) => n.isRail)) {
      for (final d in net.drivers) {
        _onDriver(d);
      }
      _overVoltage(net);
    }
    _inductiveLoads();
    _flyback();
    _supplyRanges();
    _boardPins();
  }

  void _onGroup(Group g) {
    for (final d in g.drivers) {
      _onDriver(d);
    }
    for (final n in g.nets) {
      _overVoltage(n);
    }
    g.elements.forEach(_onElement);
  }

  void _onElement(Element e) {
    if ((e is Switch || e is Resistor) && e.current.abs() > 0.5) {
      _raise(
        'short',
        Severity.danger,
        '${formatMilliamps(e.current)} flows through ${_name(e.owner)}: it joins a supply to ground with almost no resistance.',
        'A short has almost no resistance, so the current is limited only by the supply, and wires, parts and the board heat up.',
        'shorts',
        [e.owner],
      );
    }
  }

  void _onDriver(Driver d) {
    if (!d.active || d.maxMilliamps == null) return;
    final ma = d.current.abs() * 1000;
    final net = d.net;
    final opposing = net.isRail
        ? (d.volts - net.railVolts).abs() > 0.5 * board.logicVolts
        : net.drivers.any(
            (o) => o != d && o.active && o.strong && o.volts != d.volts,
          );
    if (d.strong && opposing && ma > d.ratedMilliamps!) {
      final what = net.isRail ? net.name : 'another output';
      _raise(
        'short',
        Severity.danger,
        '${_label(d)} drives ${d.volts > 0 ? 'high' : 'low'} straight into $what: about ${formatMilliamps(d.current)}.',
        'A short has almost no resistance, so only the pin\'s own resistance limits the current, far past what it can take.',
        'shorts',
        [d.owner],
      );
    }
    if (ma > d.maxMilliamps!) {
      _raise(
        'pin_overcurrent',
        Severity.danger,
        '${_label(d)} supplies ${formatMilliamps(d.current)}. Its limit is ${d.maxMilliamps!.round()} mA, so the pin can be damaged.',
        'A pin is a voltage behind about ${board.family.outputOhms.round()} Ohm, so a load with little resistance draws more current than the pin can give.',
        'pin-current',
        [d.owner],
      );
    } else if (ma > d.ratedMilliamps!) {
      _raise(
        'pin_over_rated',
        Severity.warning,
        '${_label(d)} supplies ${formatMilliamps(d.current)}, above the ${d.ratedMilliamps!.round()} mA it is rated for.',
        'Above its rated current a pin\'s voltage sags and the chip heats; use a bigger resistor or a transistor.',
        'pin-current',
        [d.owner],
      );
    }
  }

  void _overVoltage(Net n) {
    _partOverVoltage(n);
    if (!board.is3v3) return;
    final limit = board.family.inputLimit;
    if (n.voltage <= limit) return;
    for (final t in w.terminalsOf(n)) {
      if (t.gpio == null) continue;
      _raise(
        'overvoltage',
        Severity.danger,
        '${board.labelOf(t.gpio!)} sees ${formatVolts(n.voltage)}, but the ${board.name}\'s pins take at most ${formatVolts(limit)}.',
        'A 3.3 V chip\'s pins have protection diodes to its 3.3 V supply; above it they conduct and the pin burns out.',
        'logic-levels',
        [t.label],
      );
    }
  }

  /// A part pin that takes less than its part's supply, such as the
  /// HC-05's 3.3 V RXD on a 5 V module, with more than that on it.
  void _partOverVoltage(Net n) {
    for (final t in w.terminalsOf(n)) {
      final limit = t.pin?.maxVolts;
      if (limit == null) continue;
      final part = t.part!;
      final gnd = part.kind.pin('gnd') == null ? 0.0 : part.net('gnd').voltage;
      final v = n.voltage - gnd;
      if (v <= limit) continue;
      _raise(
        'part_overvoltage',
        Severity.danger,
        '${part.displayName}\'s ${t.pin!.name.toUpperCase()} pin sees ${formatVolts(v)}, but it takes at most ${formatVolts(limit)}.',
        'This pin is a 3.3 V input: above its limit its protection diode conducts and the pin burns out. Bring a 5 V signal down with a divider or a level shifter.',
        'logic-levels',
        [t.label],
      );
    }
  }

  /// When each wired pin was first read while it floated.
  final Map<int, int> _floatingSince = {};

  /// How long a wired pin floats while it is read before it counts. A
  /// chip reads a whole port at once, so while setup() is still giving
  /// each pin its pull-up or its output, the pins it has not reached yet
  /// are read floating too.
  static const floatingGrace = 20 * nsPerMs;

  void _onFloatingRead(BoardPin pin) {
    // An input with nothing wired to it is read too. Only a pin wired to
    // something counts.
    final wired = w
        .terminalsOf(pin.net)
        .any((t) => t.part != null || (t.gpio != null && t.gpio != pin.gpio));
    if (!wired) return;
    final since = _floatingSince.putIfAbsent(pin.gpio, () => _now);
    if (_now - since < floatingGrace) return;
    _raise(
      'floating_input',
      Severity.warning,
      '${pin.label} is an input with nothing pulling it high or low, so it reads random values.',
      'An unconnected input picks up noise like an antenna; a pull-up or pull-down resistor gives it a defined level.',
      'pull-ups',
      ['board.${pin.label}'],
    );
  }

  void _inductiveLoads() {
    for (final p in w.parts.values) {
      final pinsOf =
          inductivePins[p.kind.id] ??
          (p.kind.id == 'buzzer' && p.prop('drive') == 'magnetic'
              ? const ['pos', 'neg']
              : null);
      if (pinsOf == null) continue;
      for (final pin in pinsOf) {
        for (final t in w.terminalsOf(w.netOf(p.id, pin))) {
          if (t.gpio == null) continue;
          final what = p.kind.id == 'relay'
              ? 'relay coil'
              : p.kind.id == 'motor'
              ? 'motor'
              : 'buzzer coil';
          _raise(
            'inductive_load',
            Severity.danger,
            '${p.displayName} is a $what wired straight to ${board.labelOf(t.gpio!)}.',
            'A coil needs more current than a pin gives, and when it switches off its collapsing field kicks back a voltage spike; drive it through a transistor.',
            'transistor-drivers',
            [p.id, t.label],
          );
        }
      }
    }
  }

  void _flyback() {
    for (final p in w.parts.values) {
      if (p is! RelayModel) continue;
      final a = w.netOf(p.id, 'coil1'), b = w.netOf(p.id, 'coil2');
      final protected = w.parts.values.any((d) {
        if (d.kind.id != 'diode') return false;
        final an = w.netOf(d.id, 'anode'), ca = w.netOf(d.id, 'cathode');
        return (an == a && ca == b) || (an == b && ca == a);
      });
      if (!protected) {
        _raise(
          'no_flyback',
          Severity.danger,
          '${p.displayName}\'s coil has no diode across it.',
          'When the coil switches off, its magnetic field collapses and pushes a high voltage spike into whatever drives it; a diode across the coil gives that spike a safe path.',
          'flyback-diodes',
          [p.id],
        );
      }
    }
  }

  void _supplyRanges() {
    for (final p in w.parts.values) {
      final min = p.kind.supplyMin;
      if (min == null) continue;
      final vcc = w.netOf(p.id, 'vcc');
      if (vcc.isRail && p.kind.needs5v && vcc.railVolts < min) {
        _raise(
          'needs_5v',
          Severity.warning,
          '${p.displayName} needs ${formatVolts(min)} or more but is powered from ${formatVolts(vcc.railVolts)}.',
          'Below its supply range a part\'s own circuits do not switch reliably, so it may not work at all.',
          'logic-levels',
          [p.id],
        );
      }
      if (!board.is3v3 || !vcc.isRail || vcc.railVolts < 4.5) continue;
      for (final d in p.kind.pins) {
        if (d.role != PinRole.output &&
            d.role != PinRole.openDrain &&
            d.role != PinRole.i2cData) {
          continue;
        }
        if (d.role != PinRole.output &&
            p.kind.id != 'lcd1602_i2c' &&
            p.prop('pullup') != true) {
          continue;
        }
        // A 5 V module whose output comes from its own 3.3 V regulator.
        if ((d.highVolts ?? 99) <= board.family.inputLimit) continue;
        for (final t in w.terminalsOf(w.netOf(p.id, d.name))) {
          if (t.gpio == null) continue;
          _raise(
            'level_shift',
            Severity.danger,
            '${p.displayName} runs at 5 V and its ${d.name} pin goes to ${board.labelOf(t.gpio!)}, a 3.3 V pin.',
            'A 5 V part drives its outputs to 5 V, above what a 3.3 V pin takes: add a level shifter or a resistor divider.',
            'logic-levels',
            [p.id, t.label],
          );
        }
      }
    }
  }

  void _boardPins() {
    for (final MapEntry(key: gpio, value: pin) in w.pins.entries) {
      final users = [
        for (final t in w.terminalsOf(pin.net))
          if (t.part != null) t,
      ];
      if (users.isEmpty) continue;
      final uses = board.usesOf(gpio);
      final label = board.labelOf(gpio);
      final names = users.map((t) => t.part!.displayName).toSet().join(', ');
      final where = ['board.$label', ...users.map((t) => t.part!.id).toSet()];
      if (uses.contains(PinUse.flash)) {
        _raise(
          'flash_pin',
          Severity.danger,
          '$label is wired to $names, but it connects to the flash chip.',
          'The chip reads its program from flash over these pins; anything else on them stops the board.',
          'board-pins',
          where,
        );
      }
      if (uses.contains(PinUse.strapping)) {
        _raise(
          'strapping_pin',
          Severity.warning,
          '$label is a boot pin and $names is wired to it.',
          'The chip reads its boot pins at power-on to choose how to start; a part that pulls one the wrong way stops it booting.',
          'board-pins',
          where,
        );
      }
      if (uses.contains(PinUse.serial)) {
        _raise(
          'serial_pin',
          Severity.warning,
          '$label carries the USB serial port and $names is wired to it.',
          'Uploads and the serial monitor use this pin; a part on it can garble serial and block uploads.',
          'board-pins',
          where,
        );
      }
      if (uses.contains(PinUse.usb)) {
        _raise(
          'usb_pin',
          Severity.warning,
          '$label is the chip\'s own USB line and $names is wired to it.',
          'Using a USB pin for a part cuts the board off from the computer.',
          'board-pins',
          where,
        );
      }
      final drivesIt = users.any((t) => _needsOutput(t));
      if (uses.contains(PinUse.inputOnly) && drivesIt) {
        _raise(
          'input_only_pin',
          Severity.danger,
          '$label is input only, so it cannot drive $names.',
          'This pin has no output stage at all: it can read a voltage but never supply one.',
          'board-pins',
          where,
        );
      }
      if (uses.contains(PinUse.analogOnly) &&
          users.any(
            (t) =>
                t.part!.kind.id != 'knob' &&
                t.part!.kind.id != 'light_sensor' &&
                t.part!.kind.id != 'resistor',
          )) {
        _raise(
          'analog_only_pin',
          Severity.warning,
          '$label reads analog only, and $names needs a digital pin.',
          'This pin goes only to the analog converter, with no digital input or output behind it.',
          'board-pins',
          where,
        );
      }
    }
  }

  bool _needsOutput(Terminal t) {
    final role = t.pin!.role;
    if (role == PinRole.input) return true;
    return switch (t.part!.kind.id) {
      'led' || 'rgb_led' || 'buzzer' || 'motor' || 'relay' => true,
      _ => false,
    };
  }

  String _label(Driver d) => d.owner.startsWith('board.')
      ? 'Pin ${d.owner.substring(6)}'
      : _name(d.owner);

  /// A part by what a person calls it; anything else as it is.
  String _name(String owner) => w.parts[owner]?.displayName ?? owner;

  static String _rail(Rail r) => switch (r) {
    Rail.ground => 'GND',
    Rail.fiveVolt => '5V',
    Rail.threeVolt => '3V3',
    Rail.vin => 'VIN',
  };
}
