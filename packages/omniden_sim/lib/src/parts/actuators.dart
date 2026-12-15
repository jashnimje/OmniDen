/// Output parts timed from their pin: a buzzer and a hobby servo.
library;

import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// A buzzer between [pos] and [neg]. A passive one sounds at the frequency
/// its pin toggles at (what `tone()` makes). An active one has its own
/// oscillator and sounds whenever it is powered.
///
/// A piezo buzzer draws almost nothing. A magnetic one is a 16 Ohm coil,
/// which is an inductive load the checks flag on a bare pin.
class BuzzerModel extends PartModel {
  BuzzerModel(super.spec, super.kind);

  late final Resistor body;
  int? _lastRise;
  int? _lastFall;
  double _frequency = 0;
  double _duty = 0;
  bool _sounding = false;
  SimEvent? _quiet;

  bool get isActive => prop('type') == 'active';
  bool get isMagnetic => prop('drive') == 'magnetic';

  @override
  void addElements() => body = element(
    Resistor(id, net('pos'), net('neg'), isMagnetic ? 16 : 1e6),
  );

  bool get _high => net('pos').voltage - net('neg').voltage > 1.5;

  @override
  void start() {
    var was = _high;
    void watch(Net n) {
      final high = _high;
      if (high == was) return;
      was = high;
      _edge(high);
    }

    net('pos').listen(watch);
    net('neg').listen(watch);
    if (was) _edge(true);
  }

  void _edge(bool high) {
    final now = ctx.clock.now;
    if (isActive) {
      _sounding = high;
      _frequency = high ? number('frequency') : 0;
      _duty = high ? 0.5 : 0;
      changed();
      return;
    }
    if (high) {
      final prev = _lastRise;
      if (prev != null && now > prev) {
        _frequency = nsPerSecond / (now - prev);
        if (_lastFall != null && _lastFall! > prev) {
          _duty = (_lastFall! - prev) / (now - prev);
        }
        _sounding = _frequency >= 20 && _frequency <= 20000;
      }
      _lastRise = now;
    } else {
      _lastFall = now;
    }
    ctx.clock.cancel(_quiet);
    final period = _frequency > 0 ? nsPerSecond ~/ _frequency : 0;
    final wait = 3 * period > 20 * nsPerMs ? 3 * period : 20 * nsPerMs;
    _quiet = ctx.clock.after(wait, () {
      _sounding = false;
      _frequency = 0;
      _lastRise = null;
      changed();
    });
    changed();
  }

  double get frequency => _sounding ? _frequency : 0;
  bool get sounding => _sounding;

  @override
  Map<String, Object?> get state => {
    'sounding': _sounding,
    'frequency_hz': frequency,
    'duty': _sounding ? _duty : 0.0,
    'type': prop('type'),
  };
}

/// A hobby servo. The arm angle follows the high pulse on [signal]: with
/// the Servo library's defaults, 544 us is 0 degrees and 2400 us is
/// 180. The arm turns toward it at `degrees_per_second`.
class ServoModel extends PartModel {
  ServoModel(super.spec, super.kind);

  int? _rise;
  double? _pulseUs;
  late double _from = number('angle');
  late double _target = number('angle');
  int _movedAt = 0;

  @override
  void addElements() {
    // About 10 mA at rest.
    element(Resistor(id, net('vcc'), net('gnd'), 500));
  }

  @override
  void start() => net('signal').listen(_onSignal);

  void _onSignal(Net n) {
    final now = ctx.clock.now;
    if (n.level == true) {
      _rise = now;
      return;
    }
    final rise = _rise;
    _rise = null;
    if (n.level != false || rise == null) return;
    final us = (now - rise) / nsPerUs;
    if (us < 300 || us > 3000) return;
    _pulseUs = us;
    if (!powered) return;
    final min = number('min_us'), max = number('max_us');
    final target = ((us - min) / (max - min) * 180).clamp(0.0, 180.0);
    if ((target - _target).abs() < 0.05) return;
    _from = angle;
    _target = target;
    _movedAt = now;
    changed();
  }

  /// Where the arm is now, turning toward the last pulse's angle.
  double get angle {
    final turned =
        (ctx.clock.now - _movedAt) / nsPerSecond * number('degrees_per_second');
    if (_target > _from) return (_from + turned).clamp(_from, _target);
    return (_from - turned).clamp(_target, _from);
  }

  double get targetAngle => _target;
  double? get pulseUs => _pulseUs;

  @override
  Map<String, Object?> get state => {
    'angle': angle,
    'target': _target,
    'pulse_us': _pulseUs,
    'powered': powered,
  };
}
