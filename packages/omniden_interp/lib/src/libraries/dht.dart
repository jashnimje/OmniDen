import 'dart:math' as math;

import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// The Adafruit DHT library: a read every two seconds at most, the
/// checksum, and the sensor's number format.
class DhtModel {
  DhtModel(this.m, this.pin, this.type);
  final Machine m;
  final int pin;
  final int type;
  final List<int> data = List.filled(5, 0);
  int lastRead = 0;
  bool lastResult = false;

  void begin() => lastRead = (m.millis32 - 2000) & 0xFFFFFFFF;

  bool read(bool force) {
    final now = m.millis32;
    if (!force && ((now - lastRead) & 0xFFFFFFFF) < 2000) return lastResult;
    lastRead = now;
    m.sync();
    final got = m.hal.dhtRead(pin);
    // The start pulse and the 40 data bits take about 5 ms, or 20 ms more
    // on a DHT11, whose start pulse is longer.
    m.advance(type == 11 ? 23000 : 5000);
    if (got == null || got.length < 5) {
      lastResult = false;
      return false;
    }
    for (var k = 0; k < 5; k++) {
      data[k] = got[k] & 0xFF;
    }
    lastResult = data[4] == ((data[0] + data[1] + data[2] + data[3]) & 0xFF);
    return lastResult;
  }

  double _mul(double f, double by) =>
      m.board.doubleBits == 32 ? toF32(toF32(f) * toF32(by)) : toF32(f * by);

  double temperature(bool fahrenheit, bool force) {
    if (!read(force)) return double.nan;
    double f;
    switch (type) {
      case 11:
        f = data[2].toDouble();
        if (data[3] & 0x80 != 0) f = -1 - f;
        f = toF32(f + _d((data[3] & 0x0f) * 0.1));
      case 12:
        f = data[2].toDouble();
        f = toF32(f + _d((data[3] & 0x0f) * 0.1));
        if (data[2] & 0x80 != 0) f = -f;
      default:
        f = (((data[2] & 0x7F) << 8) | data[3]).toDouble();
        f = _mul(f, 0.1);
        if (data[2] & 0x80 != 0) f = -f;
    }
    return fahrenheit ? toCtoF(f) : f;
  }

  double humidity(bool force) {
    if (!read(force)) return double.nan;
    if (type == 11 || type == 12) return toF32(data[0] + _d(data[1] * 0.1));
    return _mul(((data[0] << 8) | data[1]).toDouble(), 0.1);
  }

  double _d(double v) => m.board.doubleBits == 32 ? toF32(v) : v;
  double toCtoF(double c) => toF32(_d(c * 1.8 + 32));
}

DhtModel _dht(Object? o) => o as DhtModel;

double _heatIndex(double t, double h, bool isF) {
  if (!isF) t = t * 1.8 + 32;
  var hi = 0.5 * (t + 61.0 + ((t - 68.0) * 1.2) + (h * 0.094));
  if (hi > 79) {
    hi =
        -42.379 +
        2.04901523 * t +
        10.14333127 * h +
        -0.22475541 * t * h +
        -0.00683783 * math.pow(t, 2) +
        -0.05481717 * math.pow(h, 2) +
        0.00122874 * math.pow(t, 2) * h +
        0.00085282 * t * math.pow(h, 2) +
        -0.00000199 * math.pow(t, 2) * math.pow(h, 2);
    if (h < 13 && t >= 80.0 && t <= 112.0) {
      hi -=
          ((13.0 - h) * 0.25) * math.sqrt((17.0 - (t - 95.0).abs()) * 0.05882);
    } else if (h > 85.0 && t >= 80.0 && t <= 87.0) {
      hi += ((h - 85.0) * 0.1) * ((87.0 - t) * 0.2);
    }
  }
  return toF32(isF ? hi : (hi - 32) * 0.55555);
}

final dhtClass = NativeClass(
  'DHT',
  construct: (c) {
    c.need(2, 3);
    final pin = c.u8(0);
    final type = c.u8(1);
    final m = c.m;
    return Bound(c.t.void_, (s) => DhtModel(m, pin(s) as int, type(s) as int));
  },
  methods: {
    'begin': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _dht(self(s)).begin());
    }),
    'read': NativeFn((c) {
      final self = c.selfEv;
      final force = c.n > 0 ? c.boolean(0) : (_) => 0;
      return Bound(c.t.bool_, (s) => _dht(self(s)).read(force(s) == 1) ? 1 : 0);
    }),
    'readTemperature': NativeFn((c) {
      c.need(0, 2);
      final self = c.selfEv;
      final f = c.n > 0 ? c.boolean(0) : (_) => 0;
      final force = c.n > 1 ? c.boolean(1) : (_) => 0;
      return Bound(
        c.t.float_,
        (s) => _dht(self(s)).temperature(f(s) == 1, force(s) == 1),
      );
    }),
    'readHumidity': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      final force = c.n > 0 ? c.boolean(0) : (_) => 0;
      return Bound(c.t.float_, (s) => _dht(self(s)).humidity(force(s) == 1));
    }),
    'convertCtoF': NativeFn((c) {
      final v = c.flt(0);
      return Bound(c.t.float_, (s) => toF32((v(s) as double) * 1.8 + 32));
    }),
    'convertFtoC': NativeFn((c) {
      final v = c.flt(0);
      return Bound(c.t.float_, (s) => toF32(((v(s) as double) - 32) * 0.55555));
    }),
    'computeHeatIndex': NativeFn((c) {
      c.need(2, 3);
      final t = c.flt(0), h = c.flt(1);
      final isF = c.n > 2 ? c.boolean(2) : (_) => 1;
      return Bound(
        c.t.float_,
        (s) => _heatIndex(t(s) as double, h(s) as double, isF(s) == 1),
      );
    }),
  },
);

final dhtLibrary = Library(
  name: 'DHT sensor library',
  headers: const ['DHT.h', 'DHT_U.h'],
  macros: const {
    'DHT11': '11',
    'DHT12': '12',
    'DHT21': '21',
    'DHT22': '22',
    'AM2301': '21',
  },
  classes: [dhtClass],
);
