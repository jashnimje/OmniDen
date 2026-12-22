/// Builds a running circuit: one net per group of joined pins, the board's
/// supply rails and GPIO pins, and every part model on its nets.
library;

import '../boards/boards.dart';
import '../bus/i2c.dart';
import '../bus/spi.dart';
import '../circuit/circuit.dart';
import '../core/pins.dart';
import '../core/problems.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import '../parts/catalog.dart';
import '../parts/level_shifter.dart';
import '../parts/part.dart';
import '../parts/shift_register.dart';

/// One pin on a net: the board's or a part's.
class Terminal {
  Terminal.board(this.gpio, this.rail, this.label) : part = null, pin = null;
  Terminal.part(PartModel this.part, PinDef this.pin)
    : gpio = null,
      rail = null,
      label = '${part.id}.${pin.name}';

  final PartModel? part;
  final PinDef? pin;
  final int? gpio;
  final Rail? rail;

  /// "board.D9", "led1.anode".
  final String label;

  bool get isBoard => part == null;
}

class Wiring {
  Wiring._(this.circuit, this.board, this.clock, this.problems);

  final Circuit circuit;
  final BoardSpec board;
  final SimClock clock;
  final ProblemLog problems;
  final Network network = Network();
  final Map<int, BoardPin> pins = {};
  final Map<Rail, Net> rails = {};
  final Map<String, PartModel> parts = {};
  final Map<Net, List<Terminal>> terminals = {};
  final Map<String, Net> _partNets = {};

  final I2cBus i2c = I2cBus();
  final SpiBus spi = SpiBus();

  /// Supply rails that the circuit joins to each other.
  final List<(Rail, Rail)> joinedRails = [];

  Net netOf(String part, String pin) {
    final kind = parts[part]!.kind;
    return _partNets['$part.${kind.pin(pin)!.name}']!;
  }

  List<Terminal> terminalsOf(Net net) => terminals[net] ?? const [];

  /// Builds [circuit], which must have passed validation.
  static Wiring build(
    Circuit circuit, {
    SimClock? clock,
    ProblemLog? problems,
    void Function(PartModel part)? onPartChanged,
  }) {
    final board = boardById(circuit.board)!;
    final w = Wiring._(
      circuit,
      board,
      clock ?? SimClock(),
      problems ?? ProblemLog(),
    );
    w._build(onPartChanged);
    return w;
  }

  void _build(void Function(PartModel part)? onPartChanged) {
    // Union-find over terminal keys: "gpio:9", "rail:ground", "part:led1.anode".
    final parent = <String, String>{};
    String find(String k) {
      parent.putIfAbsent(k, () => k);
      var r = k;
      while (parent[r] != r) {
        r = parent[r]!;
      }
      var x = k;
      while (parent[x] != r) {
        final next = parent[x]!;
        parent[x] = r;
        x = next;
      }
      return r;
    }

    void join(String a, String b) => parent[find(a)] = find(b);

    for (final spec in circuit.parts) {
      final kind = partKindById[spec.kind]!;
      parts[spec.id] = kind.create(spec, kind);
    }
    String? keyOf(PinRef ref) {
      if (ref.isBoard) {
        final r = board.resolve(ref.pin);
        if (r == null || r.unmodelled != null) return null;
        return r.gpio != null ? 'gpio:${r.gpio}' : 'rail:${r.rail!.name}';
      }
      final def = parts[ref.owner]!.kind.pin(ref.pin)!;
      return 'part:${ref.owner}.${def.name}';
    }

    for (final n in circuit.nets) {
      final keys = [for (final p in n.pins) keyOf(p)]
          .whereType<String>()
          .toList();
      for (var i = 1; i < keys.length; i++) {
        join(keys[i], keys[0]);
      }
    }
    final allKeys = <String>[
      for (final r in Rail.values) 'rail:${r.name}',
      for (final g in board.gpios) 'gpio:$g',
      for (final p in parts.values)
        for (final d in p.kind.pins) 'part:${p.id}.${d.name}',
    ];
    final byRoot = <String, List<String>>{};
    for (final k in allKeys) {
      byRoot.putIfAbsent(find(k), () => []).add(k);
    }

    final netOfKey = <String, Net>{};
    for (final members in byRoot.values) {
      final railsHere = [
        for (final k in members)
          if (k.startsWith('rail:')) Rail.values.byName(k.substring(5)),
      ];
      final rail = railsHere.isEmpty ? null : railsHere.first;
      for (final other in railsHere.skip(1)) {
        joinedRails.add((rail!, other));
      }
      final name = rail != null ? _railName(rail) : _nameFor(members);
      final net = network.addNet(
        name,
        rail: rail,
        railVolts: rail == null ? 0 : board.railVolts(rail),
      );
      net
        ..lowBelow = board.family.lowBelow
        ..highAbove = board.family.highAbove;
      if (rail != null) {
        net.level = board.railVolts(rail) >= net.highAbove;
        rails[rail] = net;
      }
      for (final k in members) {
        netOfKey[k] = net;
      }
    }

    for (final g in board.gpios) {
      final net = netOfKey['gpio:$g']!;
      final label = board.labelOf(g);
      final pin = BoardPin(
        gpio: g,
        label: label,
        family: board.family,
        net: net,
        driver: network.addDriver(
          net,
          'board.$label',
          ratedMilliamps: board.family.ratedMilliamps,
          maxMilliamps: board.family.maxMilliamps,
        ),
        now: () => clock.now,
      );
      pins[g] = pin;
      _addTerminal(net, Terminal.board(g, null, 'board.$label'));
      net.terminals.add('board.$label');
    }
    // A board that scales an analog pin down for its converter (the
    // NodeMCU and the D1 mini put 220 kOhm over 100 kOhm on A0 for the
    // chip's 1 V ADC) loads the circuit with that divider, as its board
    // file's adc.input_ohms says, and a resistor in front of it stretches
    // the range.
    final load = board.source.adc?.inputOhms;
    final ground = rails[Rail.ground];
    if (load != null && ground != null) {
      for (final g in board.gpios) {
        final pin = pins[g];
        if (pin == null || !board.usesOf(g).contains(PinUse.analog)) continue;
        network.addElement(
          Resistor('board.${board.labelOf(g)}', pin.net, ground, load),
        );
      }
    }
    for (final MapEntry(key: rail, value: net) in rails.entries) {
      _addTerminal(net, Terminal.board(null, rail, 'board.${_railName(rail)}'));
    }
    for (final p in parts.values) {
      for (final d in p.kind.pins) {
        final net = netOfKey['part:${p.id}.${d.name}']!;
        _partNets['${p.id}.${d.name}'] = net;
        _addTerminal(net, Terminal.part(p, d));
        net.terminals.add('${p.id}.${d.name}');
      }
    }

    for (final p in parts.values) {
      final ctx = PartContext(
        network: network,
        clock: clock,
        board: board,
        problems: problems,
        netOf: (pin) => netOf(p.id, pin),
      );
      ctx.changed = () => onPartChanged?.call(p);
      p.build(ctx);
    }
    network.build();
    _attachBuses();
    for (final p in parts.values) {
      p.start();
    }
  }

  void _attachBuses() {
    _attachSpi();
    final pinsI2c = board.i2c;
    for (final p in parts.values) {
      final sda = p.kind.pins
          .where((d) => d.role == PinRole.i2cData)
          .firstOrNull;
      final scl = p.kind.pins
          .where((d) => d.role == PinRole.i2cClock)
          .firstOrNull;
      if (sda == null || scl == null || p is! I2cDevice) continue;
      final dev = p as I2cDevice;
      final ok =
          pinsI2c != null &&
          _busSide(netOf(p.id, sda.name)) == pins[pinsI2c.$1]!.net &&
          _busSide(netOf(p.id, scl.name)) == pins[pinsI2c.$2]!.net;
      if (!ok) {
        final where = pinsI2c == null
            ? 'its I2C pins'
            : 'SDA to ${board.labelOf(pinsI2c.$1)} and SCL to ${board.labelOf(pinsI2c.$2)}';
        problems.raise(
          Problem(
            code: 'bus_pins',
            severity: Severity.warning,
            message:
                '${p.displayName} talks I2C, so on the ${board.name} it goes $where.',
            physics: 'The chip\'s I2C hardware is wired to fixed pins; on any other pin the part never hears the board.',
            lesson: 'i2c',
            where: [p.id],
          ),
        );
        continue;
      }
      p.ctx.i2c = i2c;
      if (!i2c.attach(dev)) {
        problems.raise(
          Problem(
            code: 'i2c_address_clash',
            severity: Severity.warning,
            message:
                '${p.displayName} and another part both answer at I2C address 0x${dev.i2cAddress.toRadixString(16)}.',
            physics: 'Every device on one I2C bus needs its own address, or both answer at once and the data is garbled.',
            lesson: 'i2c',
            where: [p.id],
          ),
        );
      }
    }
  }

  /// The board side of a line that crosses a level shifter: a net on a
  /// shifter channel's HV pin is the net on that channel's LV pin.
  Net _busSide(Net n) {
    for (final t in terminalsOf(n)) {
      final part = t.part;
      final name = t.pin?.name ?? '';
      if (part is LevelShifterModel && RegExp(r'^hv[0-9]$').hasMatch(name)) {
        return netOf(part.id, 'lv${name.substring(2)}');
      }
    }
    return n;
  }

  /// A shift register whose SER is on the board's MOSI and SRCLK on its
  /// SCK hears every byte the SPI hardware sends.
  void _attachSpi() {
    final pinsSpi = board.spi;
    if (pinsSpi == null) return;
    final (mosi, miso, sck, _) = pinsSpi;
    for (final p in parts.values) {
      // A chip with its own select line (the RC522) is on the bus when its
      // MOSI, MISO and SCK reach the board's SPI pins.
      if (p is SpiDevice && p is! ShiftRegisterModel) {
        if (netOf(p.id, 'mosi') == pins[mosi]!.net &&
            netOf(p.id, 'miso') == pins[miso]!.net &&
            netOf(p.id, 'sck') == pins[sck]!.net) {
          p.ctx.spi = spi;
          spi.attach(p as SpiDevice);
        }
        continue;
      }
      if (p is! ShiftRegisterModel) continue;
      if (netOf(p.id, 'ser') != pins[mosi]!.net ||
          netOf(p.id, 'srclk') != pins[sck]!.net) {
        continue;
      }
      p.ctx.spi = spi;
      p.onSpi = true;
      spi.attach(p);
    }
  }

  void _addTerminal(Net net, Terminal t) =>
      terminals.putIfAbsent(net, () => []).add(t);

  static String _railName(Rail r) => switch (r) {
    Rail.ground => 'GND',
    Rail.fiveVolt => '5V',
    Rail.threeVolt => '3V3',
    Rail.vin => 'VIN',
  };

  String _nameFor(List<String> members) {
    for (final n in circuit.nets) {
      if (n.name == null) continue;
      for (final p in n.pins) {
        if (p.isBoard) continue;
        final def = parts[p.owner]?.kind.pin(p.pin);
        if (def != null && members.contains('part:${p.owner}.${def.name}')) {
          return n.name!;
        }
      }
    }
    final g = members.where((k) => k.startsWith('gpio:')).firstOrNull;
    if (g != null) return board.labelOf(int.parse(g.substring(5)));
    return members.first.replaceFirst('part:', '');
  }
}
