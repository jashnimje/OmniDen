/// Parts with no behaviour beyond their electrical model: resistor, diode,
/// DC motor and a bare relay.
library;

import '../core/problems.dart';
import '../electrical/network.dart';
import 'part.dart';

class ResistorModel extends PartModel {
  ResistorModel(super.spec, super.kind);

  late final Resistor r;

  @override
  void addElements() =>
      r = element(Resistor(id, net('a'), net('b'), number('ohms')));

  @override
  bool setProp(String name, Object? value) {
    if (name != 'ohms' || value is! num) return false;
    r.ohms = value.toDouble();
    changed();
    return true;
  }

  @override
  Map<String, Object?> get state => {
    'ohms': r.ohms,
    'current_ma': r.current * 1000,
    'volts': r.a.voltage - r.b.voltage,
  };
}

/// A capacitor, such as the 100 nF beside every chip. The simulator solves
/// steady DC, where a charged capacitor passes no current, so it joins
/// nothing: it holds the voltage across its legs and draws nothing.
class CapacitorModel extends PartModel {
  CapacitorModel(super.spec, super.kind);

  @override
  void addElements() {}

  @override
  Map<String, Object?> get state => {
    'farads': number('farads'),
    'volts': net('a').voltage - net('b').voltage,
  };
}

class DiodeModel extends PartModel {
  DiodeModel(super.spec, super.kind);

  late final Diode d;

  static const _models = {
    '1n4148': (0.62, 2.0),
    '1n4007': (0.7, 0.5),
    '1n5819': (0.3, 0.3),
  };

  @override
  void addElements() {
    final (vf, rs) = _models[prop('model')]!;
    d = element(
      Diode(id, net('anode'), net('cathode'), forwardVolts: vf, seriesOhms: rs),
    );
  }

  @override
  Map<String, Object?> get state => {
    'conducting': d.on,
    'current_ma': d.current * 1000,
  };
}

/// A small DC motor as its winding resistance. Speed follows the voltage
/// across it.
class MotorModel extends PartModel {
  MotorModel(super.spec, super.kind);

  late final Resistor r;

  @override
  void addElements() =>
      r = element(Resistor(id, net('a'), net('b'), number('ohms')));

  @override
  void start() {
    r.a.group?.onSolved((_) => changed());
    r.b.group?.onSolved((_) => changed());
  }

  double get volts => r.a.voltage - r.b.voltage;

  @override
  Map<String, Object?> get state {
    final rated = number('rated_volts');
    final speed = (volts / rated).clamp(-1.0, 1.0);
    return {
      'volts': volts,
      'current_ma': r.current * 1000,
      'speed': speed,
      'rpm': speed * number('rpm'),
    };
  }
}

/// A bare relay: a coil and a changeover contact. The contact pulls in at
/// 75 % of the coil's rated current and drops out below 25 %.
class RelayModel extends PartModel {
  RelayModel(super.spec, super.kind);

  late final Resistor coil;
  late final Switch no, nc;
  bool energized = false;

  @override
  void addElements() {
    coil = element(
      Resistor(id, net('coil1'), net('coil2'), number('coil_ohms')),
    );
    no = element(Switch(id, net('com'), net('no')));
    nc = element(Switch(id, net('com'), net('nc')));
  }

  @override
  void start() {
    nc.closed = true;
    for (final n in coil.nets) {
      n.group?.onSolved((_) => _update());
    }
    _update();
  }

  void _update() {
    final rated = number('coil_volts') / number('coil_ohms');
    final i = coil.current.abs();
    final next = energized ? i > 0.25 * rated : i > 0.75 * rated;
    if (next == energized) return;
    energized = next;
    no.closed = energized;
    nc.closed = !energized;
    changed();
  }

  @override
  Map<String, Object?> get state => {
    'energized': energized,
    'coil_ma': coil.current * 1000,
  };
}

/// The current a source pin gives, in words, for problems.
String describeCurrent(double amps) => formatMilliamps(amps);
