/// Input parts the learner works with their hands: a push button, a knob
/// and a light sensor.
library;

import 'dart:math' as math;

import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// A push button between [a] and [b]. With `bounce_ms` above zero the
/// contacts chatter for that long on each press and release, as real ones
/// do, so a debounce lesson has something to debounce.
class ButtonModel extends PartModel {
  ButtonModel(super.spec, super.kind);

  late final Switch contact;
  bool _pressed = false;
  final List<SimEvent> _bounce = [];

  /// Fractions of the bounce time at which the contacts flip, then settle.
  static const _flips = [0.05, 0.12, 0.25, 0.4, 0.62, 0.8];

  @override
  void addElements() => contact = element(Switch(id, net('a'), net('b')));

  bool get pressed => _pressed;

  void press() => _set(true);
  void release() => _set(false);

  void _set(bool down) {
    if (down == _pressed) return;
    _pressed = down;
    for (final e in _bounce) {
      ctx.clock.cancel(e);
    }
    _bounce.clear();
    final bounceNs = (number('bounce_ms') * nsPerMs).round();
    if (bounceNs <= 0) {
      contact.closed = down;
    } else {
      var state = down;
      contact.closed = state;
      for (final f in _flips) {
        state = !state;
        final s = state;
        _bounce.add(
          ctx.clock.after((f * bounceNs).round(), () => contact.closed = s),
        );
      }
      _bounce.add(ctx.clock.after(bounceNs, () => contact.closed = down));
    }
    changed();
  }

  @override
  void control(String name, Object? value) {
    if (name != 'pressed') return super.control(name, value);
    value == true ? press() : release();
  }

  @override
  Map<String, Object?> get controlValues => {'pressed': _pressed};

  @override
  Map<String, Object?> get state => {
    'pressed': _pressed,
    'closed': contact.closed,
  };
}

/// A potentiometer: [a] and [b] are the ends, [wiper] the middle leg. At
/// position 0 the wiper sits at [a].
class KnobModel extends PartModel {
  KnobModel(super.spec, super.kind);

  late final Resistor upper, lower;
  late double _position = number('position');

  @override
  void addElements() {
    upper = element(Resistor(id, net('a'), net('wiper'), _ohms(_position)));
    lower = element(Resistor(id, net('wiper'), net('b'), _ohms(1 - _position)));
  }

  double _ohms(double share) => math.max(1, number('ohms') * share);

  double get position => _position;

  set position(double p) {
    _position = p.clamp(0.0, 1.0);
    ctx.network.batch(() {
      upper.ohms = _ohms(_position);
      lower.ohms = _ohms(1 - _position);
    });
    changed();
  }

  @override
  void control(String name, Object? value) {
    if (name != 'position' || value is! num) return super.control(name, value);
    position = value.toDouble();
  }

  @override
  Map<String, Object?> get controlValues => {'position': _position};

  @override
  Map<String, Object?> get state => {
    'position': _position,
    'wiper_volts': net('wiper').voltage,
  };
}

/// A light-dependent resistor (photoresistor). Its resistance falls with
/// light along the GL55xx curve: R = R10 * (lux / 10) ^ -gamma, capped at
/// the dark resistance.
class LightSensorModel extends PartModel {
  LightSensorModel(super.spec, super.kind);

  late final Resistor r;
  late double _lux = number('lux');

  @override
  void addElements() =>
      r = element(Resistor(id, net('a'), net('b'), ohmsAt(_lux)));

  double ohmsAt(double lux) {
    final dark = number('dark_ohms');
    if (lux <= 0) return dark;
    final ohms = number('r10') * math.pow(lux / 10, -number('gamma'));
    return ohms.clamp(50.0, dark).toDouble();
  }

  double get lux => _lux;

  set lux(double v) {
    _lux = math.max(0, v);
    r.ohms = ohmsAt(_lux);
    changed();
  }

  @override
  void control(String name, Object? value) {
    if (name != 'lux' || value is! num) return super.control(name, value);
    lux = value.toDouble();
  }

  @override
  Map<String, Object?> get controlValues => {'lux': _lux};

  @override
  Map<String, Object?> get state => {'lux': _lux, 'ohms': r.ohms};
}
