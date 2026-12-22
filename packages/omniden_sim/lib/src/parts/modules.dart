/// Modules a learner plugs in whole: the PIR motion sensor, the relay
/// module, a touch pad and an NPN transistor.
library;

import '../core/problems.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// An HC-SR501 PIR motion sensor. Its output goes high (3.3 V, from the
/// module's own regulator) when it sees movement, and back low [delay_s]
/// after it, as the time pot sets:
///
/// - with the jumper on H (`trigger: repeat`) each new movement restarts
///   the time, so the output stays high while someone keeps moving;
/// - on L (`trigger: single`) the output goes low after the time whatever
///   happens, then rises again if there is still movement.
///
/// After the output falls the sensor ignores everything for [block_s], and
/// for [warmup_s] after power-on it holds the output low while it learns
/// the room.
class PirModel extends PartModel {
  PirModel(super.spec, super.kind);

  late final Driver out;
  bool _motion = false;
  int _motionEnded = 0;
  bool _high = false;
  bool _blocked = false;
  bool _warm = false;
  bool _wasPowered = false;
  int _poweredAt = 0;
  SimEvent? _fall;
  SimEvent? _warmed;

  /// The output's high level: the module's 3.3 V regulator.
  static const outVolts = 3.3;

  @override
  void addElements() {
    // About 65 uA idle, as the datasheet gives: 5 V over 77 kOhm.
    element(Resistor(id, net('vcc'), net('gnd'), 77000));
    out = driver('out');
  }

  int _ns(String prop) => (number(prop) * nsPerSecond).round();

  @override
  void start() {
    out.set(0, 100);
    for (final n in [net('vcc'), net('gnd')]) {
      n.group?.onSolved((_) => _checkPower());
    }
    _checkPower();
  }

  void _checkPower() {
    final p = powered;
    if (p == _wasPowered) return;
    _wasPowered = p;
    ctx.clock.cancel(_warmed);
    ctx.clock.cancel(_fall);
    _warm = false;
    _blocked = false;
    _setHigh(false);
    if (!p) return;
    _poweredAt = ctx.clock.now;
    _warmed = ctx.clock.after(_ns('warmup_s'), () {
      _warm = true;
      changed();
      if (_motion) _trigger();
    });
  }

  void _setHigh(bool high) {
    if (high == _high) return;
    _high = high;
    out.set(high ? outVolts : 0, 100);
    changed();
  }

  void _trigger() {
    if (!_warm || _blocked || !powered) return;
    if (_high) {
      // Retrigger mode starts the time again; single mode lets it run.
      if (prop('trigger') != 'repeat') return;
      ctx.clock.cancel(_fall);
    }
    _setHigh(true);
    _scheduleFall();
  }

  void _scheduleFall() {
    _fall = ctx.clock.after(_ns('delay_s'), _timeUp);
  }

  void _timeUp() {
    if (prop('trigger') == 'repeat') {
      if (_motion) {
        // Still moving: the time starts again from now.
        _scheduleFall();
        return;
      }
      // The time runs from the last movement.
      final due = _motionEnded + _ns('delay_s');
      if (due > ctx.clock.now) {
        _fall = ctx.clock.at(due, _timeUp);
        return;
      }
    }
    _setHigh(false);
    _blocked = true;
    ctx.clock.after(_ns('block_s'), () {
      _blocked = false;
      changed();
      if (_motion) _trigger();
    });
  }

  bool get motion => _motion;
  bool get outputHigh => _high;
  bool get warming => _wasPowered && !_warm;

  set motion(bool v) {
    if (v == _motion) return;
    _motion = v;
    if (!v) _motionEnded = ctx.clock.now;
    changed();
    if (v) _trigger();
  }

  @override
  void control(String name, Object? value) {
    if (name != 'motion') return super.control(name, value);
    motion = value == true;
  }

  @override
  Map<String, Object?> get controlValues => {'motion': _motion};

  @override
  Map<String, Object?> get state => {
    'motion': _motion,
    'out': _high,
    'warming': warming,
    'warm_left_s': warming
        ? ((_poweredAt + _ns('warmup_s') - ctx.clock.now) / nsPerSecond)
        : 0.0,
    'blocked': _blocked,
    'powered': powered,
  };
}

/// A one-channel 5 V relay module. Its input lights an optocoupler LED
/// through about 1 kOhm, the optocoupler switches a transistor, and the
/// transistor drives the coil, with a flyback diode across it, all on the
/// module. So the pin carries only the optocoupler's few milliamps, and
/// the coil's 70 mA comes from VCC.
///
/// `trigger: low` modules (the usual kind) switch on while IN is low,
/// `high` ones while it is high. The contact moves [pullInMs] after the
/// coil gets its current and drops out a little faster.
class RelayModuleModel extends PartModel {
  RelayModuleModel(super.spec, super.kind);

  late final Diode opto;
  late final Switch coilSwitch;
  late final Resistor coil;
  late final Switch no, nc;
  bool _driven = false;
  bool energized = false;
  SimEvent? _move;

  static const pullInMs = 10;
  static const dropOutMs = 5;

  bool get activeLow => prop('trigger') != 'high';

  @override
  void addElements() {
    final mid = ctx.network.addNet('$id.opto');
    if (activeLow) {
      // VCC -> 1 kOhm -> the module's LED and the optocoupler's LED -> IN.
      element(Resistor(id, net('vcc'), mid, 1000));
      opto = element(
        Diode(id, mid, net('in'), forwardVolts: 2.9, seriesOhms: 10),
      );
    } else {
      // IN -> 1 kOhm -> the LEDs -> GND.
      element(Resistor(id, net('in'), mid, 1000));
      opto = element(
        Diode(id, mid, net('gnd'), forwardVolts: 2.9, seriesOhms: 10),
      );
    }
    final coilNet = ctx.network.addNet('$id.coil');
    coilSwitch = element(Switch(id, net('vcc'), coilNet));
    coil = element(Resistor(id, coilNet, net('gnd'), number('coil_ohms')));
    no = element(Switch(id, net('com'), net('no')));
    nc = element(Switch(id, net('com'), net('nc')));
  }

  @override
  void start() {
    nc.closed = true;
    for (final n in [net('in'), net('vcc'), net('gnd')]) {
      n.group?.onSolved((_) => _update());
    }
    _update();
  }

  /// The optocoupler's current, which is the current the IN pin carries.
  double get inputAmps => opto.current;

  void _update() {
    // The optocoupler needs about half a milliamp to switch the transistor,
    // and the coil 75 % of its rated voltage to pull in.
    final driven =
        opto.current > 0.0005 && supplyVolts >= 0.75 * number('coil_volts');
    if (driven == _driven) return;
    _driven = driven;
    coilSwitch.closed = driven;
    ctx.clock.cancel(_move);
    _move = ctx.clock.after((driven ? pullInMs : dropOutMs) * nsPerMs, () {
      energized = driven;
      no.closed = driven;
      nc.closed = !driven;
      changed();
    });
    changed();
  }

  @override
  Map<String, Object?> get state => {
    'energized': energized,
    'led': opto.current > 0.0005,
    'coil_ma': coil.current * 1000,
    'in_ma': opto.current * 1000,
  };
}

/// A touch pad on a touch pin: a bare copper pad or a wire end. The board's
/// touch sensor measures its capacitance, which a finger raises.
class TouchPadModel extends PartModel {
  TouchPadModel(super.spec, super.kind);

  bool _touched = false;
  late double _strength = number('strength');

  @override
  void addElements() {}

  /// How firmly a finger is on the pad, 0 (no finger) to 1 (a whole
  /// fingertip pressed flat).
  double get touch => _touched ? _strength : 0;

  bool get touched => _touched;

  @override
  void control(String name, Object? value) {
    switch (name) {
      case 'touched':
        _touched = value == true;
      case 'strength' when value is num:
        _strength = value.toDouble().clamp(0.0, 1.0);
      default:
        return super.control(name, value);
    }
    changed();
  }

  @override
  Map<String, Object?> get controlValues => {
    'touched': _touched,
    'strength': _strength,
  };

  @override
  Map<String, Object?> get state => {
    'touched': _touched,
    'strength': _strength,
    'touch': touch,
  };
}

/// An NPN transistor (PN2222A, 2N2222) on the solver's [Bjt].
class NpnModel extends PartModel {
  NpnModel(super.spec, super.kind);

  late final Bjt q;
  bool _flagged = false;

  @override
  void addElements() {
    q = element(
      Bjt(
        id,
        net('collector'),
        net('base'),
        net('emitter'),
        beta: number('beta'),
        vbe: number('vbe'),
        vceSat: number('vce_sat'),
      ),
    );
  }

  @override
  void start() {
    net('base').group?.onSolved((_) => _watch());
    _watch();
  }

  void _watch() {
    changed();
    final limit = number('max_ma') / 1000;
    if (_flagged || q.current.abs() <= limit) return;
    _flagged = true;
    raise(
      Problem(
        code: 'transistor_overcurrent',
        severity: Severity.danger,
        message:
            '$displayName carries ${formatMilliamps(q.current)} through its collector. It is rated for ${number('max_ma').round()} mA.',
        physics: 'A transistor heats with the current through it; past its rating the junction burns out and usually fails shorted.',
        lesson: 'transistor-drivers',
        where: [id],
        time: ctx.clock.now,
      ),
    );
  }

  @override
  Map<String, Object?> get state => {
    'mode': q.mode.name,
    'ib_ma': q.baseCurrent * 1000,
    'ic_ma': q.current * 1000,
    'vce': q.collector.voltage - q.emitter.voltage,
    'vbe': q.base.voltage - q.emitter.voltage,
  };
}
