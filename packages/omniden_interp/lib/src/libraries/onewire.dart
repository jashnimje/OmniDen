import '../errors.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// OneWire and DallasTemperature, as the real libraries drive the wire:
/// the pin pulled low as an output, let go as an input for the pull-up to
/// raise, and read, with OneWire.cpp's microsecond timing. Time moves on
/// the HAL's clock inside each call, so a simulated DS18B20 on the pin
/// answers each slot as a real one does.

class OneWireModel {
  OneWireModel(this.m, this.pin);
  final Machine m;
  final int pin;
  bool _output = false;

  // The search state, as OneWire.cpp keeps it.
  final List<int> rom = List.filled(8, 0);
  int lastDiscrepancy = 0;
  int lastFamilyDiscrepancy = 0;
  bool lastDevice = false;

  void _wait(int us) {
    m.sync();
    m.advance(us);
  }

  void _input() {
    _output = false;
    m.hal.pinMode(pin, PinMode.input);
  }

  void _low() {
    if (!_output) {
      _output = true;
      m.hal.pinMode(pin, PinMode.output);
    }
    m.hal.digitalWrite(pin, false);
  }

  void _drive(bool high) {
    if (_output) m.hal.digitalWrite(pin, high);
  }

  bool _read() => m.hal.digitalRead(pin);

  /// A reset pulse: true when a device answered with its presence pulse.
  bool reset() {
    m.sync();
    _input();
    var retries = 125;
    do {
      if (--retries == 0) return false;
      _wait(2);
    } while (!_read());
    _low();
    _wait(480);
    _input();
    _wait(70);
    final r = !_read();
    _wait(410);
    return r;
  }

  void writeBit(int v) {
    m.sync();
    _low();
    if (v & 1 == 1) {
      _wait(10);
      _drive(true);
      _wait(55);
    } else {
      _wait(65);
      _drive(true);
      _wait(5);
    }
  }

  int readBit() {
    m.sync();
    _low();
    _wait(3);
    _input();
    _wait(10);
    final r = _read() ? 1 : 0;
    _wait(53);
    return r;
  }

  void write(int v, {bool power = false}) {
    for (var mask = 1; mask < 0x100; mask <<= 1) {
      writeBit(v & mask != 0 ? 1 : 0);
    }
    if (!power) {
      _input();
    }
  }

  int read() {
    var r = 0;
    for (var mask = 1; mask < 0x100; mask <<= 1) {
      if (readBit() == 1) r |= mask;
    }
    return r;
  }

  void select(List<int> address) {
    write(0x55);
    for (var i = 0; i < 8; i++) {
      write(address[i]);
    }
  }

  void skip() => write(0xCC);

  void depower() => _input();

  void resetSearch() {
    lastDiscrepancy = 0;
    lastDevice = false;
    lastFamilyDiscrepancy = 0;
    rom.fillRange(0, 8, 0);
  }

  /// The next device's ROM, or null when the search is over.
  List<int>? search({bool normal = true}) {
    var idBitNumber = 1;
    var lastZero = 0;
    var romByte = 0;
    var romMask = 1;
    var found = false;
    if (!lastDevice) {
      if (!reset()) {
        resetSearch();
        return null;
      }
      write(normal ? 0xF0 : 0xEC);
      do {
        final idBit = readBit();
        final cmpBit = readBit();
        if (idBit == 1 && cmpBit == 1) break;
        int direction;
        if (idBit != cmpBit) {
          direction = idBit;
        } else {
          if (idBitNumber < lastDiscrepancy) {
            direction = rom[romByte] & romMask > 0 ? 1 : 0;
          } else {
            direction = idBitNumber == lastDiscrepancy ? 1 : 0;
          }
          if (direction == 0) {
            lastZero = idBitNumber;
            if (lastZero < 9) lastFamilyDiscrepancy = lastZero;
          }
        }
        if (direction == 1) {
          rom[romByte] |= romMask;
        } else {
          rom[romByte] &= ~romMask & 0xFF;
        }
        writeBit(direction);
        idBitNumber++;
        romMask = (romMask << 1) & 0xFF;
        if (romMask == 0) {
          romByte++;
          romMask = 1;
        }
      } while (romByte < 8);
      if (idBitNumber >= 65) {
        lastDiscrepancy = lastZero;
        if (lastDiscrepancy == 0) lastDevice = true;
        found = true;
      }
    }
    if (!found || rom[0] == 0) {
      lastDiscrepancy = 0;
      lastDevice = false;
      lastFamilyDiscrepancy = 0;
      return null;
    }
    return List.of(rom);
  }
}

/// The Dallas CRC-8 of [bytes].
int crc8(List<int> bytes) {
  var crc = 0;
  for (var b in bytes) {
    for (var i = 8; i > 0; i--) {
      final mix = (crc ^ b) & 1;
      crc >>= 1;
      if (mix != 0) crc ^= 0x8C;
      b >>= 1;
    }
  }
  return crc;
}

OneWireModel _ow(Object? o) => o as OneWireModel;

List<int> _bytesAt(Object? p, int n, SourceLoc loc) {
  if (p is! Ptr) throw RuntimeFault('The address pointer is NULL.', loc);
  return [for (var k = 0; k < n; k++) (p.plus(k).read(loc) as int) & 0xFF];
}

void _putBytes(Object? p, List<int> bytes, SourceLoc loc) {
  if (p is! Ptr) throw RuntimeFault('The buffer pointer is NULL.', loc);
  for (var k = 0; k < bytes.length; k++) {
    p.plus(k).write(bytes[k], loc);
  }
}

final oneWireClass = NativeClass(
  'OneWire',
  construct: (c) {
    c.need(0, 1);
    final pin = c.n == 1 ? c.u8(0) : (_) => 0;
    final m = c.m;
    return Bound(c.t.void_, (s) => OneWireModel(m, pin(s) as int));
  },
  methods: {
    'begin': NativeFn((c) {
      c.error(
        'OneWire.begin(pin) after construction is not in the interpreter; give the pin when you make the object.',
      );
    }),
    'reset': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) => _ow(self(s)).reset() ? 1 : 0);
    }),
    'write': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final v = c.u8(0);
      final power = c.n > 1 ? c.boolean(1) : (_) => 0;
      return voidCall(
        c,
        (s) => _ow(self(s)).write(v(s) as int, power: power(s) == 1),
      );
    }),
    'write_bit': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.u8(0);
      return voidCall(c, (s) => _ow(self(s)).writeBit(v(s) as int));
    }),
    'read': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) => _ow(self(s)).read());
    }),
    'read_bit': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) => _ow(self(s)).readBit());
    }),
    'write_bytes': NativeFn((c) {
      c.need(2, 3);
      final self = c.selfEv;
      final buf = c.raw(0);
      final n = c.uint(1);
      final power = c.n > 2 ? c.boolean(2) : (_) => 0;
      final loc = c.loc;
      return voidCall(c, (s) {
        final w = _ow(self(s));
        final bytes = _bytesAt(buf(s), n(s) as int, loc);
        for (final b in bytes) {
          w.write(b, power: true);
        }
        if (power(s) == 0) w.depower();
      });
    }),
    'read_bytes': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final buf = c.raw(0);
      final n = c.uint(1);
      final loc = c.loc;
      return voidCall(c, (s) {
        final w = _ow(self(s));
        _putBytes(buf(s), [
          for (var k = 0; k < (n(s) as int); k++) w.read(),
        ], loc);
      });
    }),
    'select': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final addr = c.raw(0);
      final loc = c.loc;
      return voidCall(c, (s) => _ow(self(s)).select(_bytesAt(addr(s), 8, loc)));
    }),
    'skip': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _ow(self(s)).skip());
    }),
    'depower': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _ow(self(s)).depower());
    }),
    'reset_search': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _ow(self(s)).resetSearch());
    }),
    'target_search': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final family = c.u8(0);
      return voidCall(c, (s) {
        final w = _ow(self(s))..resetSearch();
        w.rom[0] = family(s) as int;
        w.lastDiscrepancy = 64;
      });
    }),
    'search': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final addr = c.raw(0);
      final mode = c.n > 1 ? c.boolean(1) : (_) => 1;
      final loc = c.loc;
      return Bound(c.t.bool_, (s) {
        final found = _ow(self(s)).search(normal: mode(s) == 1);
        if (found == null) return 0;
        _putBytes(addr(s), found, loc);
        return 1;
      });
    }),
  },
  statics: {
    'crc8': NativeFn((c) {
      c.need(2);
      final p = c.raw(0);
      final n = c.u8(1);
      final loc = c.loc;
      return Bound(c.t.uchar, (s) => crc8(_bytesAt(p(s), n(s) as int, loc)));
    }),
  },
);

// ---------------------------------------------------------- DallasTemperature

const _ds18s20 = 0x10;
const _ds18b20 = 0x28;
const _ds1822 = 0x22;
const _ds1825 = 0x3B;
const _ds28ea00 = 0x42;
const _disconnectedRaw = -7040;
const _disconnectedC = -127.0;
const _disconnectedF = -196.6;

class DallasModel {
  DallasModel(this.m, this.wire);
  final Machine m;
  final OneWireModel? wire;
  int devices = 0;
  int ds18Count = 0;
  bool parasite = false;
  int bitResolution = 9;
  bool waitForConversion = true;
  bool checkForConversion = true;
  bool autoSave = true;

  OneWireModel get w {
    final x = wire;
    if (x == null) {
      throw RuntimeFault('DallasTemperature was made without a OneWire bus.');
    }
    return x;
  }

  bool validAddress(List<int> a) => crc8(a.sublist(0, 7)) == a[7];

  bool validFamily(List<int> a) =>
      const [_ds18s20, _ds18b20, _ds1822, _ds1825, _ds28ea00].contains(a[0]);

  /// The search after begin's 50 ms pause.
  void scan() {
    w.resetSearch();
    devices = 0;
    ds18Count = 0;
    while (true) {
      final a = w.search();
      if (a == null) break;
      if (!validAddress(a)) continue;
      devices++;
      if (!validFamily(a)) continue;
      ds18Count++;
      if (!parasite && readPowerSupply(a)) parasite = true;
      final b = resolutionOf(a);
      if (b > bitResolution) bitResolution = b;
    }
  }

  List<int>? address(int index) {
    if (index >= devices) return null;
    w.resetSearch();
    var depth = 0;
    while (depth <= index) {
      final a = w.search();
      if (a == null) return null;
      if (depth == index && validAddress(a)) return a;
      depth++;
    }
    return null;
  }

  bool readPowerSupply(List<int>? a) {
    w.reset();
    if (a == null) {
      w.skip();
    } else {
      w.select(a);
    }
    w.write(0xB4);
    final parasiteMode = w.readBit() == 0;
    w.reset();
    return parasiteMode;
  }

  List<int>? readScratchPad(List<int> a) {
    if (!w.reset()) return null;
    w.select(a);
    w.write(0xBE);
    final pad = [for (var i = 0; i < 9; i++) w.read()];
    return w.reset() ? pad : null;
  }

  List<int>? connected(List<int> a) {
    final pad = readScratchPad(a);
    if (pad == null || pad.every((b) => b == 0)) return null;
    return crc8(pad.sublist(0, 8)) == pad[8] ? pad : null;
  }

  int resolutionOf(List<int> a) {
    if (a[0] == _ds18s20) return 12;
    final pad = connected(a);
    if (pad == null) return 0;
    if (a[0] == _ds1825 && pad[4] & 0x80 != 0) return 12;
    return switch (pad[4]) {
      0x7F => 12,
      0x5F => 11,
      0x3F => 10,
      0x1F => 9,
      _ => 0,
    };
  }

  void writeScratchPad(List<int> a, List<int> pad) {
    w.reset();
    w.select(a);
    w.write(0x4E);
    w.write(pad[2]);
    w.write(pad[3]);
    if (a[0] != _ds18s20) w.write(pad[4]);
    if (autoSave) {
      if (!w.reset()) return;
      w.select(a);
      w.write(0x48, power: parasite);
      m.sync();
      m.advance(20000);
      w.reset();
    } else {
      w.reset();
    }
  }

  bool setResolutionOf(List<int> a, int bits) {
    if (a[0] == _ds18s20) return true;
    final r = bits.clamp(9, 12);
    final pad = connected(a);
    if (pad == null) return false;
    final value = switch (r) {
      12 => 0x7F,
      11 => 0x5F,
      10 => 0x3F,
      _ => 0x1F,
    };
    if (pad[4] != value) {
      pad[4] = value;
      writeScratchPad(a, pad);
    }
    return true;
  }

  int temperatureRaw(List<int> a) {
    final pad = connected(a);
    return pad == null ? _disconnectedRaw : calculate(a, pad);
  }

  int calculate(List<int> a, List<int> pad) {
    final neg = pad[1] & 0x80 != 0 ? 0xFFF80000.toSigned(32) : 0;
    var t = ((pad[1] << 11) | (pad[0] << 3) | neg).toSigned(32);
    if (a[0] == _ds18b20) {
      // The power-on value 85 C, and a reading that ran out of power.
      if (pad[0] == 0x50 && pad[1] == 0x05 && pad[6] == 0x0C) return -32128;
      if (pad[0] == 0xFF && pad[1] == 0x07) return -32000;
    }
    if (a[0] == _ds18s20 && pad[7] != 0) {
      t =
          ((((t & 0xfff0) << 3) - 32 + (((pad[7] - pad[6]) << 7) ~/ pad[7])) |
                  neg)
              .toSigned(32);
    }
    return t;
  }

  static double celsius(int raw) =>
      raw <= _disconnectedRaw ? _disconnectedC : toF32(raw * 0.0078125);

  static double fahrenheit(int raw) => raw <= _disconnectedRaw
      ? toF32(_disconnectedF)
      : toF32(toF32(raw * 0.0078125) * 1.8 + 32);

  static int conversionMs(int bits) => switch (bits) {
    9 => 94,
    10 => 188,
    11 => 375,
    _ => 750,
  };
}

DallasModel _ds(Object? o) => o as DallasModel;

/// Waits for a temperature conversion: polls a read slot each millisecond
/// until the sensor sends a 1, at most 750 ms, or waits the conversion
/// time when the sketch turned the check off or the bus is parasite
/// powered, as blockTillConversionComplete does.
class _ConversionWait extends WaitTask {
  _ConversionWait(this.d, this.bits) : start = d.m.hal.micros {
    wakeAt = start;
  }

  final DallasModel d;
  final int bits;
  final int start;

  @override
  bool wake(Machine m) {
    final now = m.hal.micros;
    if (!d.checkForConversion || d.parasite) {
      final end = start + DallasModel.conversionMs(bits) * 1000;
      if (now >= end) return true;
      wakeAt = end;
      return false;
    }
    if (d.w.readBit() == 1) return true;
    if (m.hal.micros - start >= 750 * 1000) return true;
    wakeAt = m.hal.micros + 1000;
    return false;
  }
}

/// begin(): three tries, each after a 50 ms pause.
class _BeginWait extends WaitTask {
  _BeginWait(this.d) {
    wakeAt = d.m.hal.micros + 50000;
  }

  final DallasModel d;
  int tries = 0;

  @override
  bool wake(Machine m) {
    d.scan();
    tries++;
    if (d.devices > 0 || tries >= 3) return true;
    wakeAt = m.hal.micros + 50000;
    return false;
  }
}

NativeFn _byIndex({required bool fahrenheit}) => NativeFn((c) {
  c.need(1);
  final self = c.selfEv;
  final i = c.u8(0);
  return Bound(c.t.float_, (s) {
    final d = _ds(self(s));
    final a = d.address(i(s) as int);
    if (a == null) return fahrenheit ? toF32(_disconnectedF) : _disconnectedC;
    final raw = d.temperatureRaw(a);
    return fahrenheit ? DallasModel.fahrenheit(raw) : DallasModel.celsius(raw);
  });
});

NativeFn _byAddress({required bool fahrenheit}) => NativeFn((c) {
  c.need(1, 2);
  final self = c.selfEv;
  final addr = c.raw(0);
  final loc = c.loc;
  return Bound(c.t.float_, (s) {
    final d = _ds(self(s));
    final raw = d.temperatureRaw(_bytesAt(addr(s), 8, loc));
    return fahrenheit ? DallasModel.fahrenheit(raw) : DallasModel.celsius(raw);
  });
});

NativeFn _flag(void Function(DallasModel d, bool v) set) => NativeFn((c) {
  c.need(1);
  final self = c.selfEv;
  final v = c.boolean(0);
  return voidCall(c, (s) => set(_ds(self(s)), v(s) == 1));
});

NativeFn _get(CType Function(Types t) ty, Object Function(DallasModel d) get) =>
    NativeFn((c) {
      final self = c.selfEv;
      return Bound(ty(c.t), (s) => get(_ds(self(s))));
    });

final dallasClass = NativeClass(
  'DallasTemperature',
  construct: (c) {
    c.need(0, 2);
    final wire = c.n > 0 ? c.raw(0) : null;
    final m = c.m;
    final loc = c.loc;
    return Bound(c.t.void_, (s) {
      final p = wire?.call(s);
      final w = p is Ptr ? p.read(loc) : p;
      return DallasModel(m, w is OneWireModel ? w : null);
    });
  },
  methods: {
    'begin': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      final m = c.m;
      return voidCall(c, (s) => m.startWait(_BeginWait(_ds(self(s)))));
    }),
    'getDeviceCount': _get((t) => t.uchar, (d) => d.devices),
    'getDS18Count': _get((t) => t.uchar, (d) => d.ds18Count),
    'isParasitePowerMode': _get((t) => t.bool_, (d) => d.parasite ? 1 : 0),
    'getResolution': NativeFn((c) {
      final self = c.selfEv;
      if (c.n == 0) return Bound(c.t.uchar, (s) => _ds(self(s)).bitResolution);
      final addr = c.raw(0);
      final loc = c.loc;
      return Bound(
        c.t.uchar,
        (s) => _ds(self(s)).resolutionOf(_bytesAt(addr(s), 8, loc)),
      );
    }),
    'setResolution': NativeFn((c) {
      c.need(1, 3);
      final self = c.selfEv;
      if (c.n == 1) {
        final bits = c.u8(0);
        return voidCall(c, (s) {
          final d = _ds(self(s));
          d.bitResolution = (bits(s) as int).clamp(9, 12);
          d.w.resetSearch();
          for (var i = 0; i < d.devices; i++) {
            final a = d.w.search();
            if (a != null && d.validAddress(a)) {
              d.setResolutionOf(a, d.bitResolution);
            }
          }
        });
      }
      final addr = c.raw(0);
      final bits = c.u8(1);
      final loc = c.loc;
      return Bound(c.t.bool_, (s) {
        final d = _ds(self(s));
        final ok = d.setResolutionOf(_bytesAt(addr(s), 8, loc), bits(s) as int);
        if (ok) d.bitResolution = (bits(s) as int).clamp(9, 12);
        return ok ? 1 : 0;
      });
    }),
    'getAddress': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final addr = c.raw(0);
      final i = c.u8(1);
      final loc = c.loc;
      return Bound(c.t.bool_, (s) {
        final a = _ds(self(s)).address(i(s) as int);
        if (a == null) return 0;
        _putBytes(addr(s), a, loc);
        return 1;
      });
    }),
    'validAddress': NativeFn((c) {
      final self = c.selfEv;
      final addr = c.raw(0);
      final loc = c.loc;
      return Bound(
        c.t.bool_,
        (s) => _ds(self(s)).validAddress(_bytesAt(addr(s), 8, loc)) ? 1 : 0,
      );
    }),
    'isConnected': NativeFn((c) {
      final self = c.selfEv;
      final addr = c.raw(0);
      final loc = c.loc;
      return Bound(
        c.t.bool_,
        (s) =>
            _ds(self(s)).connected(_bytesAt(addr(s), 8, loc)) != null ? 1 : 0,
      );
    }),
    'requestTemperatures': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      final m = c.m;
      return voidCall(c, (s) {
        final d = _ds(self(s));
        d.w
          ..reset()
          ..skip()
          ..write(0x44, power: d.parasite);
        if (d.waitForConversion) {
          m.startWait(_ConversionWait(d, d.bitResolution));
        }
      });
    }),
    'requestTemperaturesByAddress': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      final addr = c.raw(0);
      final m = c.m;
      final loc = c.loc;
      return voidCall(c, (s) {
        final d = _ds(self(s));
        final a = _bytesAt(addr(s), 8, loc);
        final bits = d.resolutionOf(a);
        if (bits == 0) return;
        d.w
          ..reset()
          ..select(a)
          ..write(0x44, power: d.parasite);
        if (d.waitForConversion) m.startWait(_ConversionWait(d, bits));
      });
    }),
    'requestTemperaturesByIndex': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      final i = c.u8(0);
      final m = c.m;
      return voidCall(c, (s) {
        final d = _ds(self(s));
        final a = d.address(i(s) as int);
        if (a == null) return;
        final bits = d.resolutionOf(a);
        if (bits == 0) return;
        d.w
          ..reset()
          ..select(a)
          ..write(0x44, power: d.parasite);
        if (d.waitForConversion) m.startWait(_ConversionWait(d, bits));
      });
    }),
    'isConversionComplete': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _ds(self(s)).w.readBit());
    }),
    'getTempCByIndex': _byIndex(fahrenheit: false),
    'getTempFByIndex': _byIndex(fahrenheit: true),
    'getTempC': _byAddress(fahrenheit: false),
    'getTempF': _byAddress(fahrenheit: true),
    'getTemp': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final addr = c.raw(0);
      final loc = c.loc;
      return Bound(
        c.t.long,
        (s) => _ds(self(s)).temperatureRaw(_bytesAt(addr(s), 8, loc)),
      );
    }),
    'setWaitForConversion': _flag((d, v) => d.waitForConversion = v),
    'getWaitForConversion': _get(
      (t) => t.bool_,
      (d) => d.waitForConversion ? 1 : 0,
    ),
    'setCheckForConversion': _flag((d, v) => d.checkForConversion = v),
    'getCheckForConversion': _get(
      (t) => t.bool_,
      (d) => d.checkForConversion ? 1 : 0,
    ),
    'setAutoSaveScratchPad': _flag((d, v) => d.autoSave = v),
    'millisToWaitForConversion': NativeFn((c) {
      final self = c.selfEv;
      final bits = c.n > 0 ? c.u8(0) : null;
      return Bound(
        c.t.ushort,
        (s) => DallasModel.conversionMs(
          bits == null ? _ds(self(s)).bitResolution : bits(s) as int,
        ),
      );
    }),
  },
  statics: {
    'toFahrenheit': NativeFn((c) {
      final v = c.flt(0);
      return Bound(c.t.float_, (s) => toF32((v(s) as double) * 1.8 + 32));
    }),
    'toCelsius': NativeFn((c) {
      final v = c.flt(0);
      return Bound(
        c.t.float_,
        (s) => toF32(((v(s) as double) - 32) * 0.555555556),
      );
    }),
    'rawToCelsius': NativeFn((c) {
      final v = c.long(0);
      return Bound(c.t.float_, (s) => DallasModel.celsius(v(s) as int));
    }),
  },
);

final oneWireLibrary = Library(
  name: 'OneWire',
  headers: const ['OneWire.h'],
  classes: [oneWireClass],
);

final dallasLibrary = Library(
  name: 'DallasTemperature',
  headers: const ['DallasTemperature.h'],
  macros: const {
    'DEVICE_DISCONNECTED_C': '-127',
    'DEVICE_DISCONNECTED_F': '-196.6',
    'DEVICE_DISCONNECTED_RAW': '-7040',
    'DS18S20MODEL': '0x10',
    'DS18B20MODEL': '0x28',
    'DS1822MODEL': '0x22',
    'DS1825MODEL': '0x3B',
    'TEMP_9_BIT': '0x1F',
    'TEMP_10_BIT': '0x3F',
    'TEMP_11_BIT': '0x5F',
    'TEMP_12_BIT': '0x7F',
  },
  classes: [dallasClass],
  uses: [oneWireLibrary],
  types: {'DeviceAddress': (t) => ArrayType(t.uchar, 8)},
);
