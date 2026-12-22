/// The BME280 temperature, humidity and pressure sensor on I2C.
library;

import '../bus/i2c.dart';
import '../electrical/network.dart';
import 'part.dart';

/// The sensor's trimming values, as its NVM holds them. These are the
/// datasheet's worked example for temperature and pressure, and typical
/// values for humidity.
class Bme280Calibration {
  const Bme280Calibration({
    this.t1 = 27504,
    this.t2 = 26435,
    this.t3 = -1000,
    this.p1 = 36477,
    this.p2 = -10685,
    this.p3 = 3024,
    this.p4 = 2855,
    this.p5 = 140,
    this.p6 = -7,
    this.p7 = 15500,
    this.p8 = -14600,
    this.p9 = 6000,
    this.h1 = 75,
    this.h2 = 362,
    this.h3 = 0,
    this.h4 = 313,
    this.h5 = 50,
    this.h6 = 30,
  });

  final int t1, t2, t3;
  final int p1, p2, p3, p4, p5, p6, p7, p8, p9;
  final int h1, h2, h3, h4, h5, h6;

  /// t_fine from a raw temperature, as the datasheet's compensation gives.
  int tFine(int adcT) {
    final v1 = ((adcT ~/ 8) - t1 * 2) * t2 ~/ 2048;
    final d = (adcT ~/ 16) - t1;
    final v2 = (d * d ~/ 4096) * t3 ~/ 16384;
    return v1 + v2;
  }

  /// Hundredths of a degree.
  int temperature(int adcT) => (tFine(adcT) * 5 + 128) ~/ 256;

  /// Pascals times 256.
  int pressure(int adcP, int tFine) {
    var v1 = tFine - 128000;
    var v2 = v1 * v1 * p6;
    v2 = v2 + ((v1 * p5) * 131072);
    v2 = v2 + p4 * 34359738368;
    v1 = ((v1 * v1 * p3) ~/ 256) + (v1 * p2 * 4096);
    v1 = (140737488355328 + v1) * p1 ~/ 8589934592;
    if (v1 == 0) return 0;
    var v4 = 1048576 - adcP;
    v4 = ((v4 * 2147483648) - v2) * 3125 ~/ v1;
    final a = p9 * (v4 ~/ 8192) * (v4 ~/ 8192) ~/ 33554432;
    final b = p8 * v4 ~/ 524288;
    return ((v4 + a + b) ~/ 256) + p7 * 16;
  }

  /// Per cent relative humidity times 1024.
  int humidity(int adcH, int tFine) {
    final v1 = tFine - 76800;
    var v5 = ((adcH * 16384 - h4 * 1048576 - h5 * v1) + 16384) ~/ 32768;
    final v2 = v1 * h6 ~/ 1024;
    final v3 = v1 * h3 ~/ 2048;
    final v4 = (v2 * (v3 + 32768) ~/ 1024) + 2097152;
    final m = (v4 * h2 + 8192) ~/ 16384;
    final x = v5 * m;
    final y = (x ~/ 32768) * (x ~/ 32768) ~/ 128;
    v5 = x - (y * h1 ~/ 16);
    v5 = v5.clamp(0, 419430400);
    return v5 ~/ 4096;
  }

  /// The NVM bytes from 0x88 to 0xA1 and from 0xE1 to 0xE7.
  Map<int, int> get registers {
    final out = <int, int>{};
    var at = 0x88;
    for (final v in [t1, t2, t3, p1, p2, p3, p4, p5, p6, p7, p8, p9]) {
      out[at++] = v & 0xff;
      out[at++] = (v >> 8) & 0xff;
    }
    out[0xa0] = 0;
    out[0xa1] = h1 & 0xff;
    out[0xe1] = h2 & 0xff;
    out[0xe2] = (h2 >> 8) & 0xff;
    out[0xe3] = h3 & 0xff;
    out[0xe4] = (h4 >> 4) & 0xff;
    out[0xe5] = (h4 & 0x0f) | ((h5 & 0x0f) << 4);
    out[0xe6] = (h5 >> 4) & 0xff;
    out[0xe7] = h6 & 0xff;
    return out;
  }
}

/// Finds the raw value in [lo] to [hi] whose compensated value is nearest
/// [target], for a compensation that rises ([rising]) or falls with it.
int _search(int lo, int hi, int target, int Function(int raw) f, bool rising) {
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    final v = f(mid);
    if ((rising && v < target) || (!rising && v > target)) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo > 0 && (f(lo - 1) - target).abs() < (f(lo) - target).abs()) {
    return lo - 1;
  }
  return lo;
}

/// A BME280 breakout. It answers its I2C address with the real register
/// map: the chip id 0x60 at 0xD0, a soft reset at 0xE0, its calibration,
/// ctrl_hum, status, ctrl_meas and config, and the raw readings from 0xF7
/// in burst reads. The raw values are the ones the datasheet's
/// compensation, with this part's calibration, turns into the temperature,
/// humidity and pressure set on it. A channel whose oversampling is off
/// reads 0x80000 (0x8000 for humidity), and nothing is measured in sleep
/// mode.
class Bme280Model extends PartModel implements I2cDevice {
  Bme280Model(super.spec, super.kind);

  static const chipId = 0x60;
  static const calibration = Bme280Calibration();

  late double _temperature = number('temperature');
  late double _humidity = number('humidity');
  late double _pressure = number('pressure');

  int ctrlHum = 0, ctrlMeas = 0, configReg = 0;
  int _pointer = 0;
  bool _first = true;
  int? _writeReg;

  /// The last measurement, as raw 20-bit (16-bit for humidity) values.
  int rawT = 0x80000, rawP = 0x80000, rawH = 0x8000;
  int measurements = 0;

  @override
  int get i2cAddress => (prop('address') as num).toInt();

  @override
  void addElements() {
    // A few microamps in normal mode: 1 MOhm stands for it.
    element(Resistor(id, net('vcc'), net('gnd'), 1e6));
    // The breakout's 10 kOhm pull-ups on SDA and SCL, to the 3.3 V of its
    // own regulator.
    _pullSda = driver('sda');
    _pullScl = driver('scl');
  }

  late final Driver _pullSda, _pullScl;

  @override
  void start() {
    _pullSda.set(3.3, 10000, strong: false);
    _pullScl.set(3.3, 10000, strong: false);
  }

  double get temperature => _temperature;
  double get humidity => _humidity;
  double get pressure => _pressure;

  /// Takes a measurement of what is set now.
  void _measure() {
    final c = calibration;
    final osT = (ctrlMeas >> 5) & 7, osP = (ctrlMeas >> 2) & 7;
    final osH = ctrlHum & 7;
    final adcT = _search(
      0,
      (1 << 20) - 1,
      (_temperature * 100).round(),
      c.temperature,
      true,
    );
    final tf = c.tFine(adcT);
    rawT = osT == 0 ? 0x80000 : adcT;
    rawP = osP == 0
        ? 0x80000
        : _search(
            0,
            (1 << 20) - 1,
            (_pressure * 256).round(),
            (r) => c.pressure(r, tf),
            false,
          );
    rawH = osH == 0
        ? 0x8000
        : _search(
            0,
            0xffff,
            (_humidity * 1024).round(),
            (r) => c.humidity(r, tf),
            true,
          );
    measurements++;
  }

  int get _mode => ctrlMeas & 3;

  int register(int reg) {
    final cal = calibration.registers[reg];
    if (cal != null) return cal;
    return switch (reg) {
      0xd0 => chipId,
      0xe0 => 0,
      0xf2 => ctrlHum,
      0xf3 => 0,
      0xf4 => ctrlMeas,
      0xf5 => configReg,
      0xf7 => (rawP >> 12) & 0xff,
      0xf8 => (rawP >> 4) & 0xff,
      0xf9 => (rawP & 0xf) << 4,
      0xfa => (rawT >> 12) & 0xff,
      0xfb => (rawT >> 4) & 0xff,
      0xfc => (rawT & 0xf) << 4,
      0xfd => (rawH >> 8) & 0xff,
      0xfe => rawH & 0xff,
      _ => 0,
    };
  }

  void _write(int reg, int value) {
    switch (reg) {
      case 0xe0 when value == 0xb6:
        ctrlHum = 0;
        ctrlMeas = 0;
        configReg = 0;
        rawT = 0x80000;
        rawP = 0x80000;
        rawH = 0x8000;
      case 0xf2:
        ctrlHum = value & 7;
      case 0xf4:
        ctrlMeas = value & 0xff;
        if (_mode == 1 || _mode == 2) {
          // Forced mode: one measurement, then back to sleep.
          _measure();
          ctrlMeas &= ~3;
        }
      case 0xf5:
        configReg = value & 0xfd;
    }
    changed();
  }

  @override
  bool i2cStart(bool read) {
    _first = true;
    _writeReg = null;
    if (read && _mode == 3 && _pointer >= 0xf7) _measure();
    return powered;
  }

  @override
  bool i2cWrite(int byte) {
    if (!powered) return false;
    if (_first) {
      _first = false;
      _pointer = byte;
      return true;
    }
    final reg = _writeReg;
    if (reg == null) {
      _write(_pointer, byte);
      _writeReg = -1;
    } else if (reg < 0) {
      _writeReg = byte;
    } else {
      _write(reg, byte);
      _writeReg = -1;
    }
    return true;
  }

  @override
  void i2cStop() {}

  @override
  int i2cRead(bool ack) {
    final v = register(_pointer);
    _pointer = (_pointer + 1) & 0xff;
    return v;
  }

  @override
  void control(String name, Object? value) {
    if (value is! num) return super.control(name, value);
    switch (name) {
      case 'temperature':
        _temperature = value.toDouble().clamp(-40.0, 85.0);
      case 'humidity':
        _humidity = value.toDouble().clamp(0.0, 100.0);
      case 'pressure':
        _pressure = value.toDouble().clamp(30000.0, 110000.0);
      default:
        return super.control(name, value);
    }
    changed();
  }

  @override
  Map<String, Object?> get controlValues => {
    'temperature': _temperature,
    'humidity': _humidity,
    'pressure': _pressure,
  };

  @override
  Map<String, Object?> get state => {
    'temperature': _temperature,
    'humidity': _humidity,
    'pressure': _pressure,
    'mode': switch (_mode) {
      0 => 'sleep',
      3 => 'normal',
      _ => 'forced',
    },
    'measurements': measurements,
    'powered': powered,
  };
}
