/// Sensors with timed protocols: the DHT22 and the HC-SR04.
library;

import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// A DHT22 (AM2302) temperature and humidity sensor on its own single-wire
/// protocol, timed as its datasheet gives it:
///
/// 1. The host pulls the data line low for at least 1 ms, then lets go.
/// 2. 20 to 40 us later the sensor pulls low for 80 us, then lets go for
///    80 us.
/// 3. Then 40 bits, each 50 us low followed by 26 us high for a 0 or 70 us
///    high for a 1: humidity times ten, temperature times ten (top bit for
///    below zero), and a checksum byte.
/// 4. A last 50 us low, and the line goes back to the pull-up.
class Dht22Model extends PartModel {
  Dht22Model(super.spec, super.kind);

  late final Driver data;
  late double _temperature = number('temperature');
  late double _humidity = number('humidity');
  int? _fallAt;
  bool _busy = false;
  bool _self = false;
  int reads = 0;

  @override
  void addElements() {
    element(Resistor(id, net('vcc'), net('gnd'), 3300));
    if (prop('pullup') == true) {
      element(Resistor(id, net('data'), net('vcc'), 10000));
    }
    data = driver('data');
  }

  @override
  void start() => net('data').listen(_onData);

  double get temperature => _temperature;
  double get humidity => _humidity;

  set temperature(double v) {
    _temperature = v.clamp(-40.0, 80.0);
    changed();
  }

  set humidity(double v) {
    _humidity = v.clamp(0.0, 100.0);
    changed();
  }

  void _onData(Net n) {
    if (_self || _busy) return;
    if (n.level == false) {
      _fallAt = ctx.clock.now;
      return;
    }
    final fell = _fallAt;
    _fallAt = null;
    if (n.level != true || fell == null) return;
    if (ctx.clock.now - fell < 500 * nsPerUs || !powered) return;
    _respond();
  }

  /// The 40 bits, most significant first.
  List<int> get frame {
    final h = (_humidity * 10).round();
    final t = (_temperature * 10).round();
    final tWord = t < 0 ? 0x8000 | (-t) : t;
    final bytes = [h >> 8, h & 0xff, tWord >> 8, tWord & 0xff];
    bytes.add((bytes[0] + bytes[1] + bytes[2] + bytes[3]) & 0xff);
    return bytes;
  }

  void _respond() {
    _busy = true;
    reads++;
    final steps = <(int, bool)>[];
    var t = 20 * nsPerUs;
    void low(int us) {
      steps.add((t, true));
      t += us * nsPerUs;
    }

    void release(int us) {
      steps.add((t, false));
      t += us * nsPerUs;
    }

    low(80);
    release(80);
    for (final byte in frame) {
      for (var bit = 7; bit >= 0; bit--) {
        low(50);
        release((byte >> bit) & 1 == 1 ? 70 : 26);
      }
    }
    low(50);
    release(0);
    for (final (at, pull) in steps) {
      ctx.clock.after(at, () {
        _self = true;
        pull ? data.set(0, 30, strong: false) : data.release();
        _self = false;
      });
    }
    ctx.clock.after(t + 10 * nsPerUs, () => _busy = false);
  }

  @override
  void control(String name, Object? value) {
    if (value is! num) return super.control(name, value);
    switch (name) {
      case 'temperature':
        temperature = value.toDouble();
      case 'humidity':
        humidity = value.toDouble();
      default:
        super.control(name, value);
    }
  }

  @override
  Map<String, Object?> get controlValues => {
    'temperature': _temperature,
    'humidity': _humidity,
  };

  @override
  Map<String, Object?> get state => {
    'temperature': _temperature,
    'humidity': _humidity,
    'reads': reads,
    'powered': powered,
  };
}

/// An HC-SR04 ultrasonic distance sensor. A high pulse of 10 us or more on
/// [trig] starts a measurement; after the eight 40 kHz bursts the echo pin
/// goes high for the sound's round trip, 2 x distance / speed of sound, or
/// for 38 ms when nothing is in range (over 4 m).
class HcSr04Model extends PartModel {
  HcSr04Model(super.spec, super.kind);

  late final Driver echo;
  late double _distanceCm = number('distance_cm');
  int? _rise;
  bool _busy = false;
  int pings = 0;

  @override
  void addElements() {
    element(Resistor(id, net('vcc'), net('gnd'), 333));
    echo = driver('echo');
  }

  @override
  void start() {
    echo.set(0, 50);
    net('trig').listen(_onTrig);
  }

  double get distanceCm => _distanceCm;

  set distanceCm(double v) {
    _distanceCm = v.clamp(0.0, 1000.0);
    changed();
  }

  /// Speed of sound at the air temperature: 331.3 + 0.606 x T m/s.
  double get speedOfSound => 331.3 + 0.606 * number('air_temperature');

  /// How long the echo pin stays high, in nanoseconds.
  int get echoNs {
    if (_distanceCm < 2 || _distanceCm > 400) return 38 * nsPerMs;
    return (2 * _distanceCm / 100 / speedOfSound * nsPerSecond).round();
  }

  void _onTrig(Net n) {
    final now = ctx.clock.now;
    if (n.level == true) {
      _rise = now;
      return;
    }
    final rise = _rise;
    _rise = null;
    if (n.level != false || rise == null || _busy || !powered) return;
    if (now - rise < 10 * nsPerUs) return;
    _busy = true;
    pings++;
    final volts = supplyVolts;
    ctx.clock.after(250 * nsPerUs, () {
      echo.set(volts, 50);
      ctx.clock.after(echoNs, () {
        echo.set(0, 50);
        _busy = false;
        changed();
      });
    });
  }

  @override
  void control(String name, Object? value) {
    if (name != 'distance_cm' || value is! num) {
      return super.control(name, value);
    }
    distanceCm = value.toDouble();
  }

  @override
  Map<String, Object?> get controlValues => {'distance_cm': _distanceCm};

  @override
  Map<String, Object?> get state => {
    'distance_cm': _distanceCm,
    'pings': pings,
    'powered': powered,
  };
}
