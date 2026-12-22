import 'dart:math' as math;

import '../natives.dart';
import 'wire.dart';
import '../runtime.dart';
import '../types.dart';

/// Adafruit_BME280 over I2C, as the library reads the sensor: the chip id
/// at 0xD0, a soft reset, the calibration words, the control registers,
/// then the raw readings through the datasheet's integer compensation.

class Bme280Model {
  Bme280Model(this.m);
  final Machine m;
  int address = 0x77;
  bool ready = false;
  int sensorId = 0;
  int tFine = 0;
  int tFineAdjust = 0;

  // ctrl_meas, ctrl_hum and config, as setSampling writes them.
  int mode = 0x3;
  int osrsT = 0x5;
  int osrsP = 0x5;
  int osrsH = 0x5;
  int filter = 0;
  int standby = 0;

  // The calibration words.
  int t1 = 0, t2 = 0, t3 = 0;
  int p1 = 0, p2 = 0, p3 = 0, p4 = 0, p5 = 0, p6 = 0, p7 = 0, p8 = 0, p9 = 0;
  int h1 = 0, h2 = 0, h3 = 0, h4 = 0, h5 = 0, h6 = 0;

  void _write8(int reg, int value) {
    m.sync();
    m.hal.i2cWrite(address, [reg & 0xFF, value & 0xFF]);
  }

  List<int> _read(int reg, int n) {
    m.sync();
    m.hal.i2cWrite(address, [reg & 0xFF], stop: false);
    final got = m.hal.i2cRead(address, n);
    return [for (var k = 0; k < n; k++) k < got.length ? got[k] & 0xFF : 0xFF];
  }

  int read8(int reg) => _read(reg, 1)[0];

  int read16(int reg) {
    final b = _read(reg, 2);
    return b[0] << 8 | b[1];
  }

  int read16le(int reg) {
    final v = read16(reg);
    return ((v >> 8) | (v << 8)) & 0xFFFF;
  }

  int readS16le(int reg) => read16le(reg).toSigned(16);

  int read24(int reg) {
    final b = _read(reg, 3);
    return b[0] << 16 | b[1] << 8 | b[2];
  }

  /// begin(addr): true once the chip id is 0x60 and it is set up.
  bool begin(int addr) {
    address = addr;
    // Adafruit_I2CDevice::begin checks something answers at the address.
    m.sync();
    if (m.hal.i2cWrite(address, const []) != 0) return false;
    sensorId = read8(0xD0);
    if (sensorId != 0x60) return false;
    _write8(0xE0, 0xB6);
    _pause(10);
    while (read8(0xF3) & 1 != 0) {
      _pause(10);
    }
    _coefficients();
    setSampling();
    _pause(100);
    ready = true;
    return true;
  }

  void _pause(int ms) {
    m.sync();
    m.advance(ms * 1000);
  }

  void _coefficients() {
    t1 = read16le(0x88);
    t2 = readS16le(0x8A);
    t3 = readS16le(0x8C);
    p1 = read16le(0x8E);
    p2 = readS16le(0x90);
    p3 = readS16le(0x92);
    p4 = readS16le(0x94);
    p5 = readS16le(0x96);
    p6 = readS16le(0x98);
    p7 = readS16le(0x9A);
    p8 = readS16le(0x9C);
    p9 = readS16le(0x9E);
    h1 = read8(0xA1);
    h2 = readS16le(0xE1);
    h3 = read8(0xE3);
    h4 = (read8(0xE4).toSigned(8) << 4) | (read8(0xE5) & 0xF);
    h5 = (read8(0xE6).toSigned(8) << 4) | (read8(0xE5) >> 4);
    h6 = read8(0xE7).toSigned(8);
  }

  void setSampling({
    int mode = 0x3,
    int t = 0x5,
    int p = 0x5,
    int h = 0x5,
    int filter = 0,
    int standby = 0,
  }) {
    this.mode = mode;
    osrsT = t;
    osrsP = p;
    osrsH = h;
    this.filter = filter;
    this.standby = standby;
    _write8(0xF4, 0);
    _write8(0xF2, osrsH);
    _write8(0xF5, (standby << 5) | (filter << 2));
    _write8(0xF4, (osrsT << 5) | (osrsP << 2) | mode);
  }

  bool takeForced() {
    if (mode != 0x1) return false;
    _write8(0xF4, (osrsT << 5) | (osrsP << 2) | mode);
    final start = m.millis32;
    while (read8(0xF3) & 0x08 != 0) {
      if (((m.millis32 - start) & 0xFFFFFFFF) > 2000) return false;
      _pause(1);
    }
    return true;
  }

  double temperature() {
    if (osrsT == 0) return double.nan;
    final adc = (read24(0xFA) >> 4).toSigned(32);
    var var1 = _i32(_cdiv(adc, 8) - t1 * 2);
    var1 = _cdiv(_i32(var1 * t2), 2048);
    var var2 = _i32(_cdiv(adc, 16) - t1);
    var2 = _cdiv(_i32(_cdiv(_i32(var2 * var2), 4096) * t3), 16384);
    tFine = _i32(var1 + var2 + tFineAdjust);
    final t = _cdiv(_i32(tFine * 5 + 128), 256);
    return toF32(toF32(t.toDouble()) / 100);
  }

  double pressure() {
    if (osrsP == 0) return double.nan;
    temperature();
    final adc = (read24(0xF7) >> 4).toSigned(32);
    var var1 = tFine - 128000;
    var var2 = var1 * var1 * p6;
    var2 = var2 + (var1 * p5) * 131072;
    var2 = var2 + p4 * 34359738368;
    var1 = _cdiv(var1 * var1 * p3, 256) + var1 * p2 * 4096;
    final var3 = 140737488355328;
    var1 = _cdiv((var3 + var1) * p1, 8589934592);
    if (var1 == 0) return 0;
    var var4 = 1048576 - adc;
    var4 = _cdiv((var4 * 2147483648 - var2) * 3125, var1);
    var1 = _cdiv(p9 * _cdiv(var4, 8192) * _cdiv(var4, 8192), 33554432);
    var2 = _cdiv(p8 * var4, 524288);
    var4 = _cdiv(var4 + var1 + var2, 256) + p7 * 16;
    return toF32(var4 / 256.0);
  }

  double humidity() {
    if (osrsH == 0) return double.nan;
    temperature();
    final adc = read16(0xFD);
    final var1 = _i32(tFine - 76800);
    var var2 = _i32(adc * 16384);
    var var3 = _i32(h4 * 1048576);
    var var4 = _i32(h5 * var1);
    var var5 = _cdiv(_i32(var2 - var3 - var4 + 16384), 32768);
    var2 = _cdiv(_i32(var1 * h6), 1024);
    var3 = _cdiv(_i32(var1 * h3), 2048);
    var4 = _i32(_cdiv(_i32(var2 * _i32(var3 + 32768)), 1024) + 2097152);
    var2 = _cdiv(_i32(var4 * h2 + 8192), 16384);
    var3 = _i32(var5 * var2);
    var4 = _cdiv(_i32(_cdiv(var3, 32768) * _cdiv(var3, 32768)), 128);
    var5 = _i32(var3 - _cdiv(_i32(var4 * h1), 16));
    if (var5 < 0) var5 = 0;
    if (var5 > 419430400) var5 = 419430400;
    final h = var5 ~/ 4096;
    return toF32(h / 1024.0);
  }
}

/// C's integer division, which rounds toward zero.
int _cdiv(int a, int b) => a ~/ b;
int _i32(int v) => v.toSigned(32);

Bme280Model _b(Object? o) => o as Bme280Model;

NativeFn _reading(double Function(Bme280Model b) f) => NativeFn((c) {
  c.need(0);
  final self = c.selfEv;
  return Bound(c.t.float_, (s) => f(_b(self(s))));
});

final bme280Class = NativeClass(
  'Adafruit_BME280',
  construct: (c) {
    if (c.n > 0) {
      c.error(
        'The BME280 over SPI is not in the interpreter; make it with no arguments for I2C.',
      );
    }
    final m = c.m;
    return Bound(c.t.void_, (_) => Bme280Model(m));
  },
  methods: {
    'begin': NativeFn((c) {
      c.need(0, 2);
      final self = c.selfEv;
      final addr = c.n > 0 ? c.u8(0) : (_) => 0x77;
      return Bound(c.t.bool_, (s) => _b(self(s)).begin(addr(s) as int) ? 1 : 0);
    }),
    'init': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final b = _b(self(s));
        return b.begin(b.address) ? 1 : 0;
      });
    }),
    'setSampling': NativeFn((c) {
      c.need(0, 6);
      final self = c.selfEv;
      final a = [for (var k = 0; k < c.n; k++) c.int_(k)];
      return voidCall(c, (s) {
        final v = [for (final e in a) e(s) as int];
        _b(self(s)).setSampling(
          mode: v.isNotEmpty ? v[0] : 0x3,
          t: v.length > 1 ? v[1] : 0x5,
          p: v.length > 2 ? v[2] : 0x5,
          h: v.length > 3 ? v[3] : 0x5,
          filter: v.length > 4 ? v[4] : 0,
          standby: v.length > 5 ? v[5] : 0,
        );
      });
    }),
    'takeForcedMeasurement': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _b(self(s)).takeForced() ? 1 : 0);
    }),
    'readTemperature': _reading((b) => b.temperature()),
    'readPressure': _reading((b) => b.pressure()),
    'readHumidity': _reading((b) => b.humidity()),
    'readAltitude': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final sea = c.flt(0);
      return Bound(c.t.float_, (s) {
        final hpa = toF32(_b(self(s)).pressure() / 100.0);
        return toF32(
          44330.0 * (1.0 - math.pow(hpa / (sea(s) as double), 0.1903)),
        );
      });
    }),
    'seaLevelForAltitude': NativeFn((c) {
      c.need(2);
      final alt = c.flt(0), atm = c.flt(1);
      return Bound(
        c.t.float_,
        (s) => toF32(
          (atm(s) as double) /
              math.pow(1.0 - ((alt(s) as double) / 44330.0), 5.255),
        ),
      );
    }),
    'sensorID': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.ulong, (s) => _b(self(s)).sensorId);
    }),
    'setTemperatureCompensation': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.flt(0);
      return voidCall(c, (s) {
        _b(self(s)).tFineAdjust =
            (((v(s) as double) * 100).truncate() << 8) ~/ 5;
      });
    }),
    'getTemperatureCompensation': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        c.t.float_,
        (s) => toF32(((_b(self(s)).tFineAdjust * 5) >> 8) / 100.0),
      );
    }),
  },
);

final bme280Library = Library(
  name: 'Adafruit BME280',
  headers: const ['Adafruit_BME280.h'],
  macros: const {
    'BME280_ADDRESS': '(0x77)',
    'BME280_ADDRESS_ALTERNATE': '(0x76)',
  },
  classes: [bme280Class],
  uses: [wireLibrary],
  variables: {
    for (final e in bme280Scoped.entries) e.key: ((t) => t.int_, () => e.value),
  },
);

/// The sampling, mode, filter and standby names, which the sketch writes as
/// `Adafruit_BME280::SAMPLING_X1`.
const bme280Scoped = {
  'Adafruit_BME280::SAMPLING_NONE': 0,
  'Adafruit_BME280::SAMPLING_X1': 1,
  'Adafruit_BME280::SAMPLING_X2': 2,
  'Adafruit_BME280::SAMPLING_X4': 3,
  'Adafruit_BME280::SAMPLING_X8': 4,
  'Adafruit_BME280::SAMPLING_X16': 5,
  'Adafruit_BME280::MODE_SLEEP': 0,
  'Adafruit_BME280::MODE_FORCED': 1,
  'Adafruit_BME280::MODE_NORMAL': 3,
  'Adafruit_BME280::FILTER_OFF': 0,
  'Adafruit_BME280::FILTER_X2': 1,
  'Adafruit_BME280::FILTER_X4': 2,
  'Adafruit_BME280::FILTER_X8': 3,
  'Adafruit_BME280::FILTER_X16': 4,
  'Adafruit_BME280::STANDBY_MS_0_5': 0,
  'Adafruit_BME280::STANDBY_MS_10': 6,
  'Adafruit_BME280::STANDBY_MS_20': 7,
  'Adafruit_BME280::STANDBY_MS_62_5': 1,
  'Adafruit_BME280::STANDBY_MS_125': 2,
  'Adafruit_BME280::STANDBY_MS_250': 3,
  'Adafruit_BME280::STANDBY_MS_500': 4,
  'Adafruit_BME280::STANDBY_MS_1000': 5,
};
