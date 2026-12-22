/// What every part model shares: its pins and properties, the context it
/// runs in, and the input and output it gives the app.
library;

import '../boards/boards.dart';
import '../bus/i2c.dart';
import '../bus/spi.dart';
import '../circuit/circuit.dart';
import '../core/problems.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import 'catalog.dart' show partDisplayName;

/// What a part pin is, electrically.
enum PinRole {
  /// One end of a passive element: resistor, LED, switch.
  passive,

  /// Where the part takes its supply.
  power,
  ground,

  /// A logic input: high impedance.
  input,

  /// A logic output the part drives high and low.
  output,

  /// A logic line the part only pulls low.
  openDrain,
  i2cData,
  i2cClock,
}

class PinDef {
  const PinDef(
    this.name,
    this.role, {
    this.aliases = const [],
    this.help,
    this.maxVolts,
    this.highVolts,
    this.optional = false,
  });

  /// A pin a circuit often leaves unwired, such as a relay contact it does
  /// not use or a module's status output, so an open one is not a warning.
  final bool optional;

  final String name;
  final PinRole role;

  /// The highest voltage the pin takes, for a 3.3 V input on a part that
  /// runs from 5 V. Null when it takes the part's own supply.
  final double? maxVolts;

  /// The level an output drives high to when it is not the part's own
  /// supply: 3.3 V from a module's regulator on a 5 V module. Null when it
  /// is the supply.
  final double? highVolts;

  /// Other names the circuit may use: `+` for anode, `sig` for signal.
  final List<String> aliases;
  final String? help;

  bool matches(String n) {
    final l = n.toLowerCase();
    return l == name || aliases.contains(l);
  }
}

enum PropType { number, integer, text, choice, boolean }

class PropDef {
  const PropDef(
    this.name,
    this.type, {
    this.defaultValue,
    this.min,
    this.max,
    this.choices = const [],
    this.unit,
    this.help,
    this.required = false,
  });

  final String name;
  final PropType type;
  final Object? defaultValue;
  final num? min;
  final num? max;
  final List<String> choices;
  final String? unit;
  final String? help;
  final bool required;

  /// Checks [value]: null when it fits, else what is wrong.
  String? check(Object? value) {
    switch (type) {
      case PropType.number:
      case PropType.integer:
        if (value is! num || (type == PropType.integer && value is! int)) {
          return 'is ${type == PropType.integer ? 'a whole number' : 'a number'}';
        }
        if (!value.isFinite) return 'is a number';
        if (min != null && value < min!) return 'is at least $min';
        if (max != null && value > max!) return 'is at most $max';
      case PropType.text:
        if (value is! String) return 'is text';
      case PropType.choice:
        if (value is! String || !choices.contains(value)) {
          return 'is one of ${choices.join(', ')}';
        }
      case PropType.boolean:
        if (value is! bool) return 'is true or false';
    }
    return null;
  }
}

enum ControlKind {
  /// Held while pressed: a button.
  momentary,

  /// On or off: a switch.
  toggle,

  /// A value in a range: a knob, a light level, a distance.
  range,

  /// Text to send, such as what a phone sends over Bluetooth.
  text,
}

/// An input the app shows on a part, and [PartModel.control] accepts.
class ControlDef {
  const ControlDef(
    this.name,
    this.kind, {
    this.min = 0,
    this.max = 1,
    this.unit,
    this.label,
  });

  final String name;
  final ControlKind kind;
  final num min;
  final num max;
  final String? unit;
  final String? label;
}

/// A kind of part a circuit can use.
class PartKind {
  const PartKind({
    required this.id,
    required this.name,
    this.short,
    required this.pins,
    this.props = const [],
    this.controls = const [],
    this.supplyMin,
    this.supplyMax,
    this.help,
    required this.create,
  });

  final String id;
  final String name;

  /// A name a word or two long, for a library tile or a label on the
  /// bench, where [name] does not fit. The full [name] stays for the
  /// tooltip, the screen reader and the docs.
  final String? short;

  /// [short], else [name].
  String get shortName => short ?? name;

  final List<PinDef> pins;
  final List<PropDef> props;
  final List<ControlDef> controls;

  /// The supply range from the datasheet, for parts with power pins.
  final double? supplyMin;
  final double? supplyMax;
  final String? help;
  final PartModel Function(PartSpec spec, PartKind kind) create;

  PinDef? pin(String name) => pins.where((p) => p.matches(name)).firstOrNull;
  PropDef? prop(String name) => props.where((p) => p.name == name).firstOrNull;

  /// Needs a 5 V supply: its minimum is above what a 3.3 V board gives.
  bool get needs5v => (supplyMin ?? 0) > 3.6;
}

/// What a part model gets from the simulation it runs in.
class PartContext {
  PartContext({
    required this.network,
    required this.clock,
    required this.board,
    required this.problems,
    required this.netOf,
  });

  final Network network;
  final SimClock clock;
  final BoardSpec board;
  final ProblemLog problems;

  /// The net a pin of this part is on.
  final Net Function(String pin) netOf;

  /// The board's I2C bus, when the part's SDA and SCL reach it.
  I2cBus? i2c;

  /// The board's SPI bus, when the part's SPI pins reach it.
  SpiBus? spi;

  /// Told when the part's output state changes.
  void Function()? changed;

  Net net(String pin) => netOf(pin);
}

/// A part in a running circuit: a small state machine on its pins and
/// buses, with controls in and state out.
abstract class PartModel {
  PartModel(this.spec, this.kind);

  final PartSpec spec;
  final PartKind kind;
  late final PartContext ctx;

  String get id => spec.id;

  /// What a person calls it, for problems: "LED 1", or its label.
  String get displayName =>
      partDisplayName(id, kind: kind.id, label: spec.label);

  /// Adds the part's elements and drivers. Called before the network is
  /// built, so nothing may be solved yet.
  void build(PartContext context) {
    ctx = context;
    addElements();
  }

  void addElements();

  /// Called once the network is built and solved: start watching pins.
  void start() {}

  /// What the app draws, as plain values.
  Map<String, Object?> get state;

  /// Sets a control (press, a knob position, a temperature).
  void control(String name, Object? value) =>
      throw ArgumentError('${kind.name} "$id" has no control "$name".');

  /// Takes a new value for property [name] while the circuit runs. A
  /// property that is also a control (a knob's position) goes through the
  /// control. False when the part has to be built again to take it.
  bool setProp(String name, Object? value) {
    if (kind.controls.any((c) => c.name == name)) {
      control(name, value);
      return true;
    }
    return false;
  }

  /// The values of the part's controls, kept across a reset.
  Map<String, Object?> get controlValues => const {};

  /// A property, or its default.
  Object? prop(String name) =>
      spec.props[name] ?? kind.prop(name)?.defaultValue;

  double number(String name) => (prop(name) as num).toDouble();

  Net net(String pin) => ctx.net(pin);

  Driver driver(String pin) => ctx.network.addDriver(net(pin), '$id.$pin');

  T element<T extends Element>(T e) => ctx.network.addElement(e);

  /// The supply across the part's power and ground pins.
  double get supplyVolts => net('vcc').voltage - net('gnd').voltage;

  /// True when the part has at least 90 % of its minimum supply.
  bool get powered {
    final min = kind.supplyMin;
    if (min == null) return true;
    final vcc = net('vcc'), gnd = net('gnd');
    if (vcc.floating && !vcc.isRail) return false;
    if (gnd.floating && !gnd.isRail) return false;
    return supplyVolts >= 0.9 * min;
  }

  void changed() => ctx.changed?.call();

  void raise(Problem p) => ctx.problems.raise(p);
}

double numberOf(Object? v, double fallback) =>
    v is num ? v.toDouble() : fallback;
