import 'dart:math' as math;

import 'board.dart';
import 'core_text.dart';
import 'libraries/esp32.dart';
import 'libraries/freertos.dart';
import 'errors.dart';
import 'natives.dart';
import 'print.dart';
import 'runtime.dart';
import 'types.dart';

export 'core_text.dart' show stringMethodsOf, stringConstructorOf;

/// The macros the core header `Arduino.h` defines on [b].
Map<String, String> coreMacros(Board b) => {
  ...b.defines,
  for (final e in b.pinNames.entries) e.key: '${e.value}',
  for (final e in b.pinModes.entries) e.key: '${e.value}',
  for (final e in b.interruptModes.entries) e.key: '${e.value}',
  'HIGH': '0x1',
  'LOW': '0x0',
  'PI': '3.1415926535897932384626433832795',
  'HALF_PI': '1.5707963267948966192313216916398',
  'TWO_PI': '6.283185307179586476925286766559',
  'DEG_TO_RAD': '0.017453292519943295769236907684886',
  'RAD_TO_DEG': '57.295779513082320876798154814105',
  'EULER': '2.718281828459045235360287471352',
  'LSBFIRST': '0',
  'MSBFIRST': '1',
  'DEC': '10',
  'HEX': '16',
  'OCT': '8',
  'BIN': '2',
  'NOT_AN_INTERRUPT': '-1',
  'SERIAL_8N1': '0x06',
  'SERIAL_8E1': '0x26',
  'SERIAL_7E1': '0x24',
  'PROGMEM': '',
  if (b.isRp2) 'SerialUART': 'HardwareSerial',
  'PGM_P': 'const char *',
  'PSTR(s)': '(s)',
  '__FlashStringHelper': 'char',
  'FPSTR(p)': '(p)',
  // The AVR core's min, max and abs are macros that read an argument
  // twice. The other cores use std::min, std::max and std::abs, which read
  // each once.
  if (b.isAvr) ...{
    'min(a,b)': '((a)<(b)?(a):(b))',
    'max(a,b)': '((a)>(b)?(a):(b))',
    'abs(x)': '((x)>0?(x):-(x))',
  } else ...{
    'min(a,b)': '__omni_min(a,b)',
    'max(a,b)': '__omni_max(a,b)',
    'abs(x)': '__omni_abs(x)',
  },
  'constrain(amt,low,high)': '((amt)<(low)?(low):((amt)>(high)?(high):(amt)))',
  'radians(deg)': '((deg)*DEG_TO_RAD)',
  'degrees(rad)': '((rad)*RAD_TO_DEG)',
  'sq(x)': '((x)*(x))',
  'bitRead(value,bit)': '(((value) >> (bit)) & 0x01)',
  'bitSet(value,bit)': '((value) |= (1UL << (bit)))',
  'bitClear(value,bit)': '((value) &= ~(1UL << (bit)))',
  'bitToggle(value,bit)': '((value) ^= (1UL << (bit)))',
  'bitWrite(value,bit,bitvalue)':
      '((bitvalue) ? bitSet(value, bit) : bitClear(value, bit))',
  'bit(b)': '(1UL << (b))',
  '_BV(b)': '(1 << (b))',
  'lowByte(w)': '((uint8_t) ((w) & 0xff))',
  'highByte(w)': '((uint8_t) ((w) >> 8))',
  'clockCyclesPerMicrosecond()': '(F_CPU / 1000000L)',
  if (b.isAvr) 'round(x)': '((x)>=0?(long)((x)+0.5):(long)((x)-0.5))',
  if (!b.isAvr) '_min(a,b)': '((a)<(b)?(a):(b))',
  if (!b.isAvr) '_max(a,b)': '((a)>(b)?(a):(b))',
  if (!b.defines.containsKey('F_CPU')) 'F_CPU': '${b.cpuMhz}000000L',
  for (var w = 1; w <= 8; w++)
    for (var v = 0; v < (1 << w); v++)
      'B${v.toRadixString(2).padLeft(w, '0')}': '$v',
};

class _CoreState {
  int randomState = 1;
  int adcBits;
  int pwmRange = 255;
  _CoreState(this.adcBits);
}

_CoreState _state(Machine m) =>
    m.libraryState.putIfAbsent(_CoreState, () => _CoreState(m.board.adcBits))
        as _CoreState;

/// A hardware serial port. [port] 0 is `Serial`.
class SerialPort {
  SerialPort(this.m, this.port);
  final Machine m;
  final int port;
  int timeoutMs = 1000;

  /// Pins the sketch set with setRX, setTX or setPins, before begin.
  int rx = -1;
  int tx = -1;

  /// Tells the HAL the port's pins: the sketch's, else the board's own
  /// defaults where the core has them. Port 0 is the USB one.
  void pinsAtBegin(int rxPin, int txPin) {
    if (rxPin >= 0) rx = rxPin;
    if (txPin >= 0) tx = txPin;
    final def = m.board.serialPinsOf(port);
    final r = rx >= 0 ? rx : (def?.$1 ?? -1);
    final t = tx >= 0 ? tx : (def?.$2 ?? -1);
    if (port == 0 && rx < 0 && tx < 0) return;
    if (r < 0 && t < 0) return;
    m.hal.serialPins(port, r, t);
  }

  void write(String text) {
    m.sync();
    for (var i = 0; i < text.length; i++) {
      m.hal.serialWrite(port, text.codeUnitAt(i) & 0xFF);
    }
  }
}

/// Formats argument [i] the way `Print::print` does, with argument [i+1]
/// as the base or digits when [withExtra].
Ev printText(CallCtx c, int i, {bool withExtra = false}) {
  final ty = c.args[i].type is ArrayType
      ? (c.args[i].type as ArrayType).decayed
      : c.args[i].type;
  final extra = withExtra && c.n > i + 1 ? c.int_(i + 1) : null;
  if (c.isText(i)) return c.text(i);
  final g = c.raw(i);
  if (ty is IntType) {
    if (ty.isChar && extra == null) {
      return (s) => String.fromCharCode((g(s) as int) & 0xFF);
    }
    final pt = ty.bits == 64 ? ty : c.t.promote(ty);
    if (extra == null) return (s) => printInt(g(s) as int, pt, 10);
    return (s) => printInt(g(s) as int, pt, extra(s) as int);
  }
  if (ty is FloatType) {
    final board = c.board;
    if (extra == null) return (s) => printFloat(g(s) as double, 2, board);
    return (s) => printFloat(g(s) as double, extra(s) as int, board);
  }
  if (ty is NativeType && (ty.cls as NativeClass).text != null) {
    return c.text(i);
  }
  c.error('print cannot show a ${ty.name}.');
}

/// The print, println and write methods every Print-like class has.
Map<String, NativeFn> printMethods(
  void Function(Object self, String text) out,
) => {
  'print': NativeFn((c) {
    c.need(1, 2);
    final text = printText(c, 0, withExtra: true);
    final self = c.selfEv;
    return Bound(c.t.sizeT, (s) {
      final str = text(s) as String;
      out(self(s)!, str);
      return str.length;
    });
  }),
  'println': NativeFn((c) {
    c.need(0, 2);
    final self = c.selfEv;
    if (c.n == 0) {
      return Bound(c.t.sizeT, (s) {
        out(self(s)!, '\r\n');
        return 2;
      });
    }
    final text = printText(c, 0, withExtra: true);
    return Bound(c.t.sizeT, (s) {
      final str = '${text(s) as String}\r\n';
      out(self(s)!, str);
      return str.length;
    });
  }),
  'write': NativeFn((c) {
    c.need(1, 2);
    final self = c.selfEv;
    if (c.n == 2) {
      final p = c.raw(0);
      final len = c.ulong(1);
      final loc = c.loc;
      return Bound(c.t.sizeT, (s) {
        final ptr = _ptr(p(s), loc);
        final n = len(s) as int;
        final sb = StringBuffer();
        for (var k = 0; k < n; k++) {
          final b = ptr.plus(k).read(loc);
          sb.writeCharCode((b is int ? b : 0) & 0xFF);
        }
        out(self(s)!, sb.toString());
        return n;
      });
    }
    if (c.isText(0) && c.type(0) is! IntType) {
      final text = c.text(0);
      return Bound(c.t.sizeT, (s) {
        final str = text(s) as String;
        out(self(s)!, str);
        return str.length;
      });
    }
    final v = c.u8(0);
    return Bound(c.t.sizeT, (s) {
      out(self(s)!, String.fromCharCode(v(s) as int));
      return 1;
    });
  }),
  'printf': NativeFn((c) {
    if (c.board.isAvr) {
      c.error(
        'printf does not exist on ${c.board.name} serial ports. Use sprintf into a char array and print that.',
      );
    }
    if (c.n < 1) c.need(1, 99);
    final f = formatter(c, 0);
    final self = c.selfEv;
    return Bound(c.t.sizeT, (s) {
      final str = f(s) as String;
      out(self(s)!, str);
      return str.length;
    });
  }),
};

final _serialClass = NativeClass(
  'HardwareSerial',
  construct: (c) =>
      c.error('A HardwareSerial cannot be made in a sketch; use Serial.'),
  truthy: (_) => true,
  supers: const {'Stream', 'Print'},
  methods: {
    ...printMethods((self, text) => (self as SerialPort).write(text)),
    'begin': NativeFn((c) {
      final baud = c.n > 0 ? c.ulong(0) : (_) => 9600;
      // Serial1.begin(baud, config, rx, tx) on the ESP32 family.
      final rx = c.n > 2 ? c.int_(2) : null;
      final tx = c.n > 3 ? c.int_(3) : null;
      final self = c.selfEv;
      return voidCall(c, (s) {
        final p = self(s) as SerialPort;
        p.pinsAtBegin(
          rx == null ? -1 : rx(s) as int,
          tx == null ? -1 : tx(s) as int,
        );
        p.m.hal.serialBegin(p.port, baud(s) as int);
      });
    }),
    'end': NativeFn((c) => voidCall(c, (_) {})),
    'flush': NativeFn((c) => voidCall(c, (_) {})),
    'setTX': _setPin(tx: true),
    'setRX': _setPin(tx: false),
    'setPins': NativeFn((c) {
      c.need(2, 4);
      final rx = c.int_(0), tx = c.int_(1);
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final p = self(s) as SerialPort;
        p.rx = rx(s) as int;
        p.tx = tx(s) as int;
        p.m.hal.serialPins(p.port, p.rx, p.tx);
        return 1;
      });
    }),
    'setFIFOSize': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'setTimeout': NativeFn((c) {
      final v = c.ulong(0);
      final self = c.selfEv;
      return voidCall(
        c,
        (s) => (self(s) as SerialPort).timeoutMs = v(s) as int,
      );
    }),
    'available': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final p = self(s) as SerialPort;
        p.m.sync();
        return p.m.hal.serialAvailable(p.port);
      });
    }),
    'availableForWrite': NativeFn((c) => Bound(c.t.int_, (_) => 63)),
    'read': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final p = self(s) as SerialPort;
        p.m.sync();
        return p.m.hal.serialRead(p.port);
      });
    }),
    'peek': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final p = self(s) as SerialPort;
        p.m.sync();
        return p.m.hal.serialPeek(p.port);
      });
    }),
    'readString': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) {
        _readUntil(self(s) as SerialPort, -1);
        return null;
      });
    }),
    'readStringUntil': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      final term = c.int_(0);
      return Bound(c.t.string, (s) {
        _readUntil(self(s) as SerialPort, (term(s) as int) & 0xFF);
        return null;
      });
    }),
    'parseInt': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      return Bound(c.t.long, (s) {
        _parseNumber(self(s) as SerialPort, false);
        return null;
      });
    }),
    'parseFloat': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      return Bound(c.t.float_, (s) {
        _parseNumber(self(s) as SerialPort, true);
        return null;
      });
    }),
  },
);

NativeFn _setPin({required bool tx}) => NativeFn((c) {
  c.need(1);
  final pin = c.int_(0);
  final self = c.selfEv;
  return Bound(c.t.bool_, (s) {
    final p = self(s) as SerialPort;
    if (tx) {
      p.tx = pin(s) as int;
    } else {
      p.rx = pin(s) as int;
    }
    return 1;
  });
});

/// Stream::readString and readStringUntil: wait for bytes until the
/// terminator, or until no byte has come for the timeout.
void _readUntil(SerialPort p, int term) {
  final m = p.m;
  final sb = StringBuffer();
  var last = m.now;
  m.startWait(
    PollTask(m, 0, (task) {
      final hal = m.hal;
      while (hal.serialAvailable(p.port) > 0) {
        final ch = hal.serialRead(p.port);
        last = hal.micros;
        if (ch == term) {
          task.result = sb.toString();
          return true;
        }
        sb.writeCharCode(ch & 0xFF);
      }
      if (hal.micros - last >= p.timeoutMs * 1000) {
        task.result = sb.toString();
        return true;
      }
      return false;
    })..wakeAt = m.hal.micros,
  );
  _fixStep(m, 1000);
}

void _fixStep(Machine m, int us) {
  final w = m.wait;
  if (w is PollTask) m.wait = _Stepped(w, us);
}

/// A [PollTask] that checks every [stepUs].
class _Stepped extends WaitTask {
  _Stepped(this.inner, this.stepUs) {
    wakeAt = inner.wakeAt;
  }
  final PollTask inner;
  final int stepUs;

  @override
  bool wake(Machine m) {
    if (inner.poll(inner)) {
      result = inner.result;
      return true;
    }
    wakeAt = m.hal.micros + stepUs;
    return false;
  }
}

/// Stream::parseInt and parseFloat with the default skip rules.
void _parseNumber(SerialPort p, bool isFloat) {
  final m = p.m;
  final sb = StringBuffer();
  var started = false;
  var last = m.now;
  var seenDot = false;
  m.startWait(
    PollTask(m, 0, (task) {
      final hal = m.hal;
      Object finish() {
        final text = sb.toString();
        if (isFloat) {
          return toF32(double.tryParse(text) ?? 0.0);
        }
        return (int.tryParse(text) ?? 0).toSigned(32);
      }

      while (hal.serialAvailable(p.port) > 0) {
        final ch = hal.serialPeek(p.port);
        final isDigit = ch >= 0x30 && ch <= 0x39;
        final ok =
            isDigit ||
            (ch == 0x2D && sb.isEmpty) ||
            (isFloat && ch == 0x2E && !seenDot);
        if (!started) {
          if (ok) {
            started = true;
          } else {
            hal.serialRead(p.port);
            last = hal.micros;
            continue;
          }
        }
        if (!ok) {
          task.result = finish();
          return true;
        }
        if (ch == 0x2E) seenDot = true;
        sb.writeCharCode(hal.serialRead(p.port));
        last = hal.micros;
      }
      if (hal.micros - last >= p.timeoutMs * 1000) {
        task.result = finish();
        return true;
      }
      return false;
    })..wakeAt = m.hal.micros,
  );
  _fixStep(m, 1000);
}

/// std::min or std::max, reading each argument once.
NativeFn _minMax({required bool less}) => NativeFn(pure: true, (c) {
  c.need(2);
  final ty = c.t.common(c.type(0), c.type(1));
  final a = c.arg(0, ty), b = c.arg(1, ty);
  return Bound(ty, (s) {
    final x = a(s) as num, y = b(s) as num;
    return less ? (y < x ? y : x) : (x < y ? y : x);
  });
});

NativeFn _fn(Bound Function(CallCtx c) bind, {bool waits = false}) =>
    NativeFn(bind, waits: waits);

/// A math function on one value, in float when the argument is a float on
/// the 32-bit boards, and in the board's double otherwise.
NativeFn _math1(double Function(double) f) => _fn((c) {
  c.need(1);
  final ty = c.type(0);
  final FloatType rt = ty is FloatType && ty.bits == 32
      ? c.t.float_
      : c.t.double_;
  final v = c.arg(0, rt);
  return Bound(rt, (s) => rt.round(f(v(s) as double)));
});

NativeFn _math2(double Function(double, double) f) => _fn((c) {
  c.need(2);
  final a = c.type(0);
  final b = c.type(1);
  final both32 =
      a is FloatType &&
      a.bits == 32 &&
      (b is FloatType && b.bits == 32 || b is IntType);
  final rt = both32 ? c.t.float_ : c.t.double_;
  final x = c.arg(0, rt);
  final y = c.arg(1, rt);
  return Bound(rt, (s) => rt.round(f(x(s) as double, y(s) as double)));
});

bool Function(int) _cls(bool Function(int) f) => f;

NativeFn _charTest(bool Function(int) f) => _fn((c) {
  c.need(1);
  final v = c.int_(0);
  return Bound(c.t.bool_, (s) => f((v(s) as int) & 0xFF) ? 1 : 0);
});

NativeFn _ctype(bool Function(int) f) => _fn((c) {
  c.need(1);
  final v = c.int_(0);
  return Bound(c.t.int_, (s) => f(v(s) as int) ? 1 : 0);
});

bool _isDigitC(int ch) => ch >= 0x30 && ch <= 0x39;
bool _isUpperC(int ch) => ch >= 0x41 && ch <= 0x5A;
bool _isLowerC(int ch) => ch >= 0x61 && ch <= 0x7A;
bool _isAlphaC(int ch) => _isUpperC(ch) || _isLowerC(ch);
bool _isSpaceC(int ch) => ch == 0x20 || (ch >= 9 && ch <= 13);
bool _isXDigitC(int ch) =>
    _isDigitC(ch) || (ch >= 0x41 && ch <= 0x46) || (ch >= 0x61 && ch <= 0x66);
bool _isPrintC(int ch) => ch >= 0x20 && ch < 0x7F;
bool _isPunctC(int ch) =>
    _isPrintC(ch) && ch != 0x20 && !_isAlphaC(ch) && !_isDigitC(ch);

/// avr-libc's random(): the Park-Miller generator the Uno uses.
int _nextRandom(_CoreState st) {
  // avr-libc reads the seed as a signed long, and C's % keeps the sign.
  var x = st.randomState.toSigned(32);
  if (x == 0) x = 123459876;
  final hi = x ~/ 127773;
  final lo = x.remainder(127773);
  x = 16807 * lo - 2836 * hi;
  if (x < 0) x += 0x7fffffff;
  st.randomState = x;
  return x % 0x80000000;
}

void _digitalWrite(Machine m, int pin, int v) {
  m.sync();
  m.hal.digitalWrite(pin, v != 0);
}

/// On AVR boards `analogRead(0)` means A0.
int _analogPin(Board b, int pin) =>
    b.isAvr && pin >= 0 && pin < 8 ? pin + 14 : pin;

final Map<String, NativeFn> _coreFunctions = {
  '__omni_min': _minMax(less: true),
  '__omni_max': _minMax(less: false),
  '__omni_abs': NativeFn(pure: true, (c) {
    c.need(1);
    final ty = c.type(0) is FloatType
        ? c.type(0)
        : c.t.promote(c.type(0) as IntType);
    final v = c.arg(0, ty);
    return Bound(ty, (s) {
      final x = v(s) as num;
      // std::abs(-0.0) is 0.0.
      if (x is double) return x.abs();
      if (x >= 0) return x;
      return (ty as IntType).wrap(-(x as int));
    });
  }),
  'pinMode': _fn((c) {
    c.need(2);
    final pin = c.u8(0);
    final mode = c.u8(1);
    final m = c.m;
    final loc = c.loc;
    return voidCall(c, (s) {
      final pm = m.board.pinModeFor(mode(s) as int);
      if (pm == null) {
        throw RuntimeFault(
          'pinMode got ${mode(s)}, which is not a pin mode on ${m.board.name}.',
          loc,
        );
      }
      m.sync();
      m.hal.pinMode(pin(s) as int, pm);
    });
  }),
  'digitalWrite': _fn((c) {
    c.need(2);
    final pin = c.u8(0);
    final v = c.u8(1);
    final m = c.m;
    return voidCall(c, (s) => _digitalWrite(m, pin(s) as int, v(s) as int));
  }),
  'digitalRead': _fn((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return Bound(c.t.int_, (s) {
      m.sync();
      return m.hal.digitalRead(pin(s) as int) ? 1 : 0;
    });
  }),
  'analogRead': _fn((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    final b = c.board;
    return Bound(c.t.int_, (s) {
      m.sync();
      return m.hal.analogRead(_analogPin(b, pin(s) as int), _state(m).adcBits);
    });
  }),
  'analogReadMilliVolts': _fn((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return Bound(c.t.ulong, (s) {
      m.sync();
      return m.hal.analogReadMilliVolts(pin(s) as int);
    });
  }),
  'analogReadResolution': _fn((c) {
    final bits = c.u8(0);
    final m = c.m;
    return voidCall(c, (s) => _state(m).adcBits = bits(s) as int);
  }),
  'analogWriteResolution': _fn((c) {
    c.need(1, 2);
    final bits = c.u8(c.n - 1);
    final pin = c.n == 2 ? c.u8(0) : null;
    final m = c.m;
    return voidCall(c, (s) {
      final b = bits(s) as int;
      _state(m).pwmRange = (1 << b) - 1;
      if (m.board.isEsp32Family) {
        esp32AnalogResolution(m, pin == null ? null : pin(s) as int, b);
      }
    });
  }),
  'analogWriteRange': _fn((c) {
    final r = c.ulong(0);
    final m = c.m;
    return voidCall(c, (s) => _state(m).pwmRange = r(s) as int);
  }),
  'analogReference': _fn((c) => voidCall(c, (_) {})),
  'analogWrite': _fn((c) {
    c.need(2);
    final pin = c.u8(0);
    final v = c.int_(1);
    final m = c.m;
    return voidCall(c, (s) {
      m.sync();
      final range = _state(m).pwmRange;
      final p = pin(s) as int;
      final value = v(s) as int;
      if (m.board.isAvr) {
        m.hal.analogWrite(p, _avrDuty(m, p, value), range);
        return;
      }
      if (m.board.isEsp32Family) {
        esp32AnalogWrite(m, p, value);
        return;
      }
      m.hal.analogWrite(p, value.clamp(0, range), range);
    });
  }),
  'millis': _fn((c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.ulong, (_) => m.millis32);
  }),
  'micros': _fn((c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.ulong, (_) => m.micros32);
  }),
  'delay': _fn(waits: true, (c) {
    c.need(1);
    final ms = c.ulong(0);
    final m = c.m;
    return voidCall(c, (s) => m.delayMicros((ms(s) as int) * 1000));
  }),
  'delayMicroseconds': _fn(waits: true, (c) {
    c.need(1);
    final us = c.uint(0);
    final m = c.m;
    return voidCall(c, (s) => m.delayMicros(us(s) as int));
  }),
  'pulseIn': _fn(waits: true, _pulseIn),
  'pulseInLong': _fn(waits: true, _pulseIn),
  'tone': _fn((c) {
    c.need(2, 3);
    final pin = c.u8(0);
    final f = c.uint(1);
    final d = c.intOr(2, 0, c.t.ulong);
    final m = c.m;
    return voidCall(c, (s) {
      m.sync();
      m.hal.tone(pin(s) as int, f(s) as int, d(s) as int);
    });
  }),
  'noTone': _fn((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return voidCall(c, (s) {
      m.sync();
      m.hal.noTone(pin(s) as int);
    });
  }),
  'attachInterrupt': _fn((c) {
    c.need(3);
    final num = c.int_(0);
    final fn = c.function(1);
    final mode = c.int_(2);
    final m = c.m;
    final loc = c.loc;
    return voidCall(c, (s) {
      final pin = _interruptPin(m.board, num(s) as int);
      if (pin < 0) return;
      final im = m.board.interruptModeFor(mode(s) as int);
      if (im == null) {
        throw RuntimeFault(
          'attachInterrupt got mode ${mode(s)}, which is not RISING, FALLING or CHANGE.',
          loc,
        );
      }
      m.hal.attachInterrupt(pin, im, () => m.interrupt(fn));
    });
  }),
  'detachInterrupt': _fn((c) {
    final num = c.int_(0);
    final m = c.m;
    return voidCall(c, (s) {
      final pin = _interruptPin(m.board, num(s) as int);
      if (pin >= 0) m.hal.detachInterrupt(pin);
    });
  }),
  'digitalPinToInterrupt': _fn((c) {
    final p = c.int_(0);
    final b = c.board;
    return Bound(c.t.int_, (s) {
      final pin = p(s) as int;
      final ip = b.interruptPins;
      if (ip == null) return pin;
      return ip.indexOf(pin);
    });
  }),
  'interrupts': _fn((c) {
    final m = c.m;
    return voidCall(c, (_) => m.enableInterrupts());
  }),
  'sei': _fn((c) {
    final m = c.m;
    return voidCall(c, (_) => m.enableInterrupts());
  }),
  'noInterrupts': _fn((c) {
    final m = c.m;
    return voidCall(c, (_) => m.interruptsOn = false);
  }),
  'cli': _fn((c) {
    final m = c.m;
    return voidCall(c, (_) => m.interruptsOn = false);
  }),
  'yield': _fn((c) => voidCall(c, (_) {})),
  'map': _fn((c) {
    c.need(5);
    final x = c.long(0),
        a = c.long(1),
        b = c.long(2),
        o = c.long(3),
        p = c.long(4);
    final w = c.t.long;
    // The ESP8266 core rounds to the nearest step; the others truncate.
    final rounds = c.board.isEsp8266;
    return Bound(c.t.long, (s) {
      final inMin = a(s) as int;
      final run = w.wrap((b(s) as int) - inMin);
      if (run == 0) return -1;
      final outMin = o(s) as int;
      var num = w.wrap(
        w.wrap((x(s) as int) - inMin) * w.wrap((p(s) as int) - outMin),
      );
      if (rounds) num = w.wrap(num + run ~/ 2);
      return w.wrap(num ~/ run + outMin);
    });
  }),
  'random': _fn((c) {
    c.need(0, 2);
    final m = c.m;
    if (c.n == 0) return Bound(c.t.long, (_) => _nextRandom(_state(m)));
    final lo = c.n == 2 ? c.long(0) : (Slots _) => 0;
    final hi = c.n == 2 ? c.long(1) : c.long(0);
    final two = c.n == 2;
    return Bound(c.t.long, (s) {
      final st = _state(m);
      final small = lo(s) as int;
      final big = hi(s) as int;
      if (two) {
        if (small >= big) return small;
        final diff = big - small;
        return _nextRandom(st) % diff + small;
      }
      if (big == 0) return 0;
      return _nextRandom(st) % big;
    });
  }),
  'randomSeed': _fn((c) {
    final v = c.ulong(0);
    final m = c.m;
    return voidCall(c, (s) {
      final seed = v(s) as int;
      if (seed != 0) _state(m).randomState = seed;
    });
  }),
  'sqrt': _math1(math.sqrt),
  'sin': _math1(math.sin),
  'cos': _math1(math.cos),
  'tan': _math1(math.tan),
  'asin': _math1(math.asin),
  'acos': _math1(math.acos),
  'atan': _math1(math.atan),
  'exp': _math1(math.exp),
  'log': _math1(math.log),
  'log10': _math1((x) => math.log(x) / math.ln10),
  'log2': _math1((x) => math.log(x) / math.ln2),
  'fabs': _math1((x) => x.abs()),
  'floor': _math1((x) => x.floorToDouble()),
  'ceil': _math1((x) => x.ceilToDouble()),
  'trunc': _math1((x) => x.truncateToDouble()),
  'cbrt': _math1(
    (x) =>
        x < 0 ? -math.pow(-x, 1 / 3).toDouble() : math.pow(x, 1 / 3).toDouble(),
  ),
  'round': _math1(
    (x) => x.isNaN || x.isInfinite
        ? x
        : (x < 0 ? -(-x + 0.5).floorToDouble() : (x + 0.5).floorToDouble()),
  ),
  'pow': _math2((a, b) => math.pow(a, b).toDouble()),
  'atan2': _math2(math.atan2),
  'fmod': _math2((a, b) => a.remainder(b)),
  'fmin': _math2((a, b) => a < b ? a : b),
  'fmax': _math2((a, b) => a > b ? a : b),
  'hypot': _math2((a, b) => math.sqrt(a * a + b * b)),
  'isnan': _fn((c) {
    final v = c.dbl(0);
    return Bound(c.t.int_, (s) => (v(s) as double).isNaN ? 1 : 0);
  }),
  'isinf': _fn((c) {
    final v = c.dbl(0);
    return Bound(c.t.int_, (s) => (v(s) as double).isInfinite ? 1 : 0);
  }),
  'lround': _fn((c) {
    final v = c.dbl(0);
    return Bound(c.t.long, (s) => c.t.long.wrap((v(s) as double).round()));
  }),
  'labs': _fn((c) {
    final v = c.long(0);
    return Bound(c.t.long, (s) => c.t.long.wrap((v(s) as int).abs()));
  }),
  'word': _fn((c) {
    c.need(1, 2);
    if (c.n == 1) {
      final v = c.u16(0);
      return Bound(c.t.ushort, v);
    }
    final h = c.u8(0), l = c.u8(1);
    return Bound(c.t.ushort, (s) => ((h(s) as int) << 8) | (l(s) as int));
  }),
  'makeWord': _fn((c) {
    final h = c.u8(0), l = c.u8(1);
    return Bound(c.t.ushort, (s) => ((h(s) as int) << 8) | (l(s) as int));
  }),
  'shiftOut': _fn((c) {
    c.need(4);
    final dp = c.u8(0), cp = c.u8(1), order = c.u8(2), val = c.u8(3);
    final m = c.m;
    return voidCall(c, (s) {
      final d = dp(s) as int, k = cp(s) as int, v = val(s) as int;
      final lsb = order(s) == 0;
      for (var i = 0; i < 8; i++) {
        final bit = lsb ? (v >> i) & 1 : (v >> (7 - i)) & 1;
        _digitalWrite(m, d, bit);
        _digitalWrite(m, k, 1);
        _digitalWrite(m, k, 0);
      }
    });
  }),
  'shiftIn': _fn((c) {
    c.need(3);
    final dp = c.u8(0), cp = c.u8(1), order = c.u8(2);
    final m = c.m;
    return Bound(c.t.uchar, (s) {
      final d = dp(s) as int, k = cp(s) as int;
      final lsb = order(s) == 0;
      var v = 0;
      for (var i = 0; i < 8; i++) {
        _digitalWrite(m, k, 1);
        m.sync();
        final bit = m.hal.digitalRead(d) ? 1 : 0;
        v |= lsb ? bit << i : bit << (7 - i);
        _digitalWrite(m, k, 0);
      }
      return v;
    });
  }),
  'isDigit': _charTest(_isDigitC),
  'isAlpha': _charTest(_isAlphaC),
  'isAlphaNumeric': _charTest((ch) => _isAlphaC(ch) || _isDigitC(ch)),
  'isSpace': _charTest(_isSpaceC),
  'isWhitespace': _charTest((ch) => ch == 0x20 || ch == 9),
  'isUpperCase': _charTest(_isUpperC),
  'isLowerCase': _charTest(_isLowerC),
  'isPunct': _charTest(_isPunctC),
  'isHexadecimalDigit': _charTest(_isXDigitC),
  'isPrintable': _charTest(_isPrintC),
  'isControl': _charTest((ch) => ch < 0x20 || ch == 0x7F),
  'isAscii': _charTest((ch) => ch < 0x80),
  'isGraph': _charTest((ch) => ch > 0x20 && ch < 0x7F),
  'isdigit': _ctype(_cls(_isDigitC)),
  'isalpha': _ctype(_isAlphaC),
  'isalnum': _ctype((ch) => _isAlphaC(ch) || _isDigitC(ch)),
  'isspace': _ctype(_isSpaceC),
  'isupper': _ctype(_isUpperC),
  'islower': _ctype(_isLowerC),
  'isxdigit': _ctype(_isXDigitC),
  'isprint': _ctype(_isPrintC),
  'ispunct': _ctype(_isPunctC),
  'toupper': _fn((c) {
    final v = c.int_(0);
    return Bound(c.t.int_, (s) {
      final ch = v(s) as int;
      return _isLowerC(ch) ? ch - 32 : ch;
    });
  }),
  'tolower': _fn((c) {
    final v = c.int_(0);
    return Bound(c.t.int_, (s) {
      final ch = v(s) as int;
      return _isUpperC(ch) ? ch + 32 : ch;
    });
  }),
  'F': _fn((c) {
    c.need(1);
    if (!c.isText(0)) c.error('F() takes text in double quotes.');
    return Bound(PointerType(c.t.char), c.raw(0));
  }),
  'pgm_read_byte': _pgmRead(8),
  'pgm_read_byte_near': _pgmRead(8),
  'pgm_read_word': _pgmRead(16),
  'pgm_read_word_near': _pgmRead(16),
  'pgm_read_dword': _pgmRead(32),
  'pgm_read_float': _fn((c) {
    final p = c.raw(0);
    final loc = c.loc;
    return Bound(c.t.float_, (s) {
      final v = _ptr(p(s), loc).read(loc);
      return v is double ? toF32(v) : (v as int).toDouble();
    });
  }),
  'pgm_read_ptr': _fn((c) {
    final p = c.raw(0);
    final loc = c.loc;
    return Bound(PointerType(c.t.void_), (s) => _ptr(p(s), loc).read(loc));
  }),
  ...cTextFunctions,
};

Ptr _ptr(Object? p, SourceLoc loc) {
  if (p == null) throw RuntimeFault('This reads through a NULL pointer.', loc);
  return p as Ptr;
}

NativeFn _pgmRead(int bits) => _fn((c) {
  final p = c.raw(0);
  final loc = c.loc;
  final ty = bits == 8 ? c.t.uchar : (bits == 16 ? c.t.ushort : c.t.ulong);
  return Bound(ty, (s) {
    final v = _ptr(p(s), loc).read(loc);
    if (v is! int) {
      throw RuntimeFault(
        'pgm_read_* read something that is not a whole number.',
        loc,
      );
    }
    return v & ty.mask;
  });
});

/// The pin behind interrupt number [num], for libraries that take one, or
/// -1 when the board has no such interrupt.
int interruptPinOf(Board b, int num) => _interruptPin(b, num);

int _interruptPin(Board b, int num) {
  final ip = b.interruptPins;
  if (ip == null) return num;
  if (num < 0 || num >= ip.length) return -1;
  return ip[num];
}

Bound _pulseIn(CallCtx c) {
  c.need(2, 3);
  final pin = c.u8(0);
  final state = c.u8(1);
  final timeout = c.intOr(2, 1000000, c.t.ulong);
  final m = c.m;
  return Bound(c.t.ulong, (s) {
    final p = pin(s) as int;
    final want = (state(s) as int) != 0;
    final limit = timeout(s) as int;
    final start = m.now;
    var phase = 0;
    var began = 0;
    m.startWait(
      _Stepped(
        PollTask(m, 1, (task) {
          final now = m.hal.micros;
          final level = m.hal.digitalRead(p);
          if (phase == 0) {
            if (level != want) phase = 1;
          } else if (phase == 1) {
            if (level == want) {
              phase = 2;
              began = now;
            }
          } else if (level != want) {
            task.result = now - began;
            return true;
          }
          if (now - start >= limit) {
            task.result = 0;
            return true;
          }
          return false;
        })..wakeAt = m.hal.micros,
        1,
      ),
    );
    return null;
  });
}

final _serialObjects = <String, (String, Object Function(Machine))>{
  'Serial': ('HardwareSerial', (m) => SerialPort(m, 0)),
};

/// The core library of [b], cached: it is the same for every sketch.
final _cores = <String, Library>{};

Library coreLibrary(Board b) => _cores.putIfAbsent(b.id, () => _core(b));

Library _core(Board b) {
  setAdcBits = (m, bits) => _state(m).adcBits = bits;
  final esp = b.isEsp32Family || b.isEsp8266;
  return Library(
    name: 'Board core',
    headers: const ['Arduino.h'],
    macros: {
      ...coreMacros(b),
      if (b.isEsp32Family) ...esp32Macros(b),
      if (b.isEsp32Family) ...freeRtosMacros(b),
      if (b.isEsp8266) ...esp8266Macros,
    },
    classes: [_serialClass, _streamClass, _printClass, if (esp) espClassFor(b)],
    functions: {
      ..._coreFunctions,
      if (b.isEsp32Family) ...esp32Functions(b),
      if (b.isEsp32Family) ...freeRtosFunctions,
    },
    types: {
      if (b.isEsp32Family) ...esp32Types,
      if (b.isEsp32Family) ...freeRtosTypes,
    },
    objects: {
      ..._serialObjects,
      if (esp) 'ESP': ('EspClass', (m) => Object()),
      if (!b.isAvr || b.id == 'mega')
        'Serial1': ('HardwareSerial', (m) => SerialPort(m, 1)),
      if (b.id == 'esp32' || b.id == 'esp32s3' || b.isRp2)
        'Serial2': ('HardwareSerial', (m) => SerialPort(m, 2)),
    },
  );
}

class _SoftState {
  int next = 10;
}

/// `Stream` and `Print`, the base classes a sketch names to take any
/// serial port, as `bool readLine(Stream &link)` does. Their calls are the
/// serial port's.
final _streamClass = NativeClass(
  'Stream',
  construct: (c) => c.error('A Stream cannot be made; pass a serial port.'),
  truthy: (_) => true,
  methods: _serialClass.methods,
);

final _printClass = NativeClass(
  'Print',
  construct: (c) => c.error('A Print cannot be made; pass a serial port.'),
  truthy: (_) => true,
  methods: _serialClass.methods,
);

final _softSerialClass = NativeClass(
  'SoftwareSerial',
  truthy: (_) => true,
  supers: const {'Stream', 'Print'},
  construct: (c) {
    c.need(2, 3);
    final rx = c.int_(0), tx = c.int_(1);
    final m = c.m;
    return Bound(c.t.void_, (s) {
      final st = m.libraryState.putIfAbsent(
        _SoftState,
        () => _SoftState(),
      ) as _SoftState;
      final port = SerialPort(m, st.next++)
        ..rx = rx(s) as int
        ..tx = tx(s) as int;
      m.hal.serialPins(port.port, port.rx, port.tx);
      return port;
    });
  },
  methods: {
    ..._serialClass.methods,
    'listen': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'isListening': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'overflow': NativeFn((c) => Bound(c.t.bool_, (_) => 0)),
  },
);

/// SoftwareSerial: a serial port on two ordinary pins. The HAL sees it as
/// port 10 and up, in the order the sketch makes them.
final softwareSerialLibrary = Library(
  name: 'SoftwareSerial',
  headers: const ['SoftwareSerial.h'],
  classes: [_softSerialClass],
);

/// The Uno and Nano pins with a timer behind them, and the two on the
/// 16-bit timer 1.
const _avrTimerPins = {3, 5, 6, 9, 10, 11};
const _avrTimer1Pins = {9, 10};

/// The duty, out of 255, the AVR core's `analogWrite` gives [value] on
/// [pin], as `wiring_analog.c` writes it: 0 is low and 255 is high; a pin
/// with no timer is low below 128 and high from it; otherwise [value] goes
/// into the timer's compare register. Timers 0 and 2 keep its low 8 bits,
/// so 256 is 0 and -1 is 255. Timer 1 counts to 255 but keeps all 16 bits,
/// and a compare value past 255 never matches, so the pin stays at the
/// level it has.
int _avrDuty(Machine m, int pin, int value) {
  if (value == 0) return 0;
  if (value == 255) return 255;
  if (!_avrTimerPins.contains(pin)) return value < 128 ? 0 : 255;
  if (_avrTimer1Pins.contains(pin)) {
    final compare = value & 0xFFFF;
    if (compare > 255) return m.hal.digitalRead(pin) ? 255 : 0;
    return compare;
  }
  return value & 0xFF;
}
