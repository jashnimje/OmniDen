/// The IRremoteESP8266 library, version 2.9.0: `IRsend` and `IRrecv`,
/// `decode_results`, the encode helpers and the text helpers in IRutils.
/// It sends and decodes NEC, RC5 (and RC5X) and Sony frames; any other
/// frame decodes as UNKNOWN with the library's hash.
///
/// API from https://github.com/crankyoldgit/IRremoteESP8266/tree/v2.9.0/src
/// (IRsend.h, IRrecv.h, IRremoteESP8266.h, IRutils.cpp, ir_NEC.cpp,
/// ir_RC5_RC6.cpp, ir_Sony.cpp).
library;

import '../core_lib.dart' show SerialPort;
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import 'ir_link.dart';

/// `decode_type_t` from UNKNOWN to RC5X, in the library's order.
const _types = {
  'UNKNOWN': -1, 'UNUSED': 0, 'RC5': 1, 'RC6': 2, 'NEC': 3, 'SONY': 4, //
  'PANASONIC': 5, 'JVC': 6, 'SAMSUNG': 7, 'WHYNTER': 8, 'AIWA_RC_T501': 9,
  'LG': 10, 'SANYO': 11, 'MITSUBISHI': 12, 'DISH': 13, 'SHARP': 14,
  'COOLIX': 15, 'DAIKIN': 16, 'DENON': 17, 'KELVINATOR': 18, 'SHERWOOD': 19,
  'MITSUBISHI_AC': 20, 'RCMM': 21, 'SANYO_LC7461': 22, 'RC5X': 23,
};

/// typeToString's names, from locale/defaults.h.
String irEspTypeName(int type, {bool repeat = false}) {
  final name = _types.entries
      .where((e) => e.value == type && type >= 0)
      .map((e) => e.key)
      .firstOrNull;
  return '${name ?? 'UNKNOWN'}${repeat ? ' (Repeat)' : ''}';
}

/// The repeat code's value, UINT64_MAX.
const _kRepeat = -1;

int _reverse(int v, int n) {
  var out = 0;
  for (var i = 0; i < n; i++) {
    out = (out << 1) | ((v >> i) & 1);
  }
  return out;
}

/// `uint64ToString`: digits 0-9 then A-Z, for an unsigned 64-bit value.
String uint64ToText(int v, int base) {
  if (base < 2 || base > 36) base = 10;
  return BigInt.from(v).toUnsigned(64).toRadixString(base).toUpperCase();
}

/// `class decode_results`: its members in order.
class DecodeResults implements NativeObject {
  @override
  final List<Object?> slots = List<Object?>.filled(8, 0);

  static const type = 0, value = 1, address = 2, command = 3, bits = 4;
  static const rawlen = 5, overflow = 6, repeat = 7;

  void clear() => slots.fillRange(0, slots.length, 0);
  int operator [](int i) => slots[i] as int;
  void operator []=(int i, int v) => slots[i] = v;
}

final _resultsClass = NativeClass(
  'decode_results',
  construct: (c) => Bound(c.t.void_, (_) => DecodeResults()),
  fields: {
    'decode_type': NativeField(DecodeResults.type, (t) => t.int_),
    'value': NativeField(DecodeResults.value, (t) => t.ullong),
    'address': NativeField(DecodeResults.address, (t) => t.ulong),
    'command': NativeField(DecodeResults.command, (t) => t.ulong),
    'bits': NativeField(DecodeResults.bits, (t) => t.ushort),
    'rawlen': NativeField(DecodeResults.rawlen, (t) => t.ushort),
    'overflow': NativeField(DecodeResults.overflow, (t) => t.bool_),
    'repeat': NativeField(DecodeResults.repeat, (t) => t.bool_),
  },
);

/// The receiver: edges recorded from an interrupt, a frame complete after
/// [timeoutMs] of quiet, held until resume().
class IrEspRecv {
  IrEspRecv(this.m, int pin, this.timeoutMs)
    : capture = IrCapture(m, pin, gapUs: timeoutMs * 1000);
  final Machine m;
  final int timeoutMs;
  final IrCapture capture;
  bool _held = false;
  int tolerance = 25;

  bool decode(DecodeResults r) {
    if (_held || !capture.running) return false;
    final times = capture.take();
    if (times == null) return false;
    _held = true;
    r.clear();
    r[DecodeResults.rawlen] = times.length + 1;
    final f = IrDecode.frame(times);
    if (f == null || (f.protocol == IrProtocol.nec && !_necIntact(f))) {
      if (times.length + 1 < 6) {
        _held = false;
        return false;
      }
      r[DecodeResults.type] = _types['UNKNOWN']!;
      r[DecodeResults.value] = IrDecode.hash(times);
      r[DecodeResults.bits] = (times.length + 1) ~/ 2;
      return true;
    }
    switch (f.protocol) {
      case IrProtocol.nec when f.repeat:
        r[DecodeResults.type] = _types['NEC']!;
        r[DecodeResults.value] = _kRepeat;
        r[DecodeResults.repeat] = 1;
      case IrProtocol.nec:
        final (address, command) = f.fields;
        r[DecodeResults.type] = _types['NEC']!;
        r[DecodeResults.value] = f.msbFirst;
        r[DecodeResults.address] = address;
        r[DecodeResults.command] = command;
        r[DecodeResults.bits] = 32;
      case IrProtocol.rc5:
        final data = f.msbFirst;
        final rc5x = (data >> 12) & 1 == 0;
        r[DecodeResults.type] = _types[rc5x ? 'RC5X' : 'RC5']!;
        r[DecodeResults.value] = rc5x ? data : data & 0xFFF;
        r[DecodeResults.address] = (data >> 6) & 0x1F;
        r[DecodeResults.command] = (data & 0x3F) | (rc5x ? 0x40 : 0);
        r[DecodeResults.bits] = rc5x ? 13 : 12;
      case IrProtocol.sony:
        final n = f.bits.length;
        final data = f.lsbFirst;
        r[DecodeResults.type] = _types['SONY']!;
        r[DecodeResults.value] = f.msbFirst;
        r[DecodeResults.bits] = n;
        if (n == 20) {
          r[DecodeResults.command] = (data & 0x7F) + ((data >> 12) << 7);
          r[DecodeResults.address] = (data >> 7) & 0x1F;
        } else {
          r[DecodeResults.command] = data & 0x7F;
          r[DecodeResults.address] = data >> 7;
        }
    }
    return true;
  }

  /// The library decodes NEC strictly: the command's inverse must match.
  static bool _necIntact(IrFrame f) {
    if (f.repeat) return true;
    final raw = f.lsbFirst;
    return (raw >> 16) & 0xFF == (~(raw >> 24)) & 0xFF;
  }

  void resume() => _held = false;
}

/// The sender. Each frame is padded to its protocol's minimum length, as
/// sendGeneric does.
class IrEspSend {
  IrEspSend(this.m, int pin) : tx = IrTransmitter(m, pin);
  final Machine m;
  final IrTransmitter tx;

  void _frames(
    List<int> first,
    List<int> rest,
    int repeat,
    int minLen,
    int minGap,
    int hz,
  ) {
    for (var i = 0; i <= repeat; i++) {
      final f = i == 0 ? first : rest;
      tx.send(f, hz);
      final used = f.fold(0, (a, b) => a + b);
      tx.gap(used + minGap > minLen ? minGap : minLen - used);
    }
  }

  /// kNecMinCommandLength and kNecMinGap.
  static const _necMinLen = 193 * 560;
  static const _necMinGap = _necMinLen - (16 + 8 + 32 * 4 + 1) * 560;

  void sendNec(int data, int nbits, int repeat) {
    if (nbits != 32) nbits = 32;
    final first = IrEncode.nec(_reverse(data, 32));
    tx.send(first, 38000);
    final used = first.fold(0, (a, b) => a + b);
    tx.gap(used + _necMinGap > _necMinLen ? _necMinGap : _necMinLen - used);
    if (repeat > 0) {
      _frames(
        IrEncode.necRepeat,
        IrEncode.necRepeat,
        repeat - 1,
        _necMinLen,
        _necMinGap,
        38000,
      );
    }
  }

  void sendSony(int data, int nbits, int repeat, {int hz = 40000}) {
    final frame = IrEncode.sony(_reverse(data, nbits), nbits);
    _frames(frame, frame, repeat, 225 * 200, 50 * 200, hz);
  }

  void sendRc5(int data, int nbits, int repeat) {
    var field = 1;
    if (nbits >= 13) {
      field = ((data >> (nbits - 1)) ^ 1) & 1;
      nbits--;
    }
    final bits = (field << 12) | (data & ((1 << nbits) - 1) & 0xFFF);
    final frame = IrEncode.rc5(bits);
    _frames(frame, frame, repeat, 113778, 113778 - 14 * 2 * 889, 36000);
  }
}

int encodeNec(int address, int command) {
  var cmd = _reverse(command & 0xFF, 8);
  cmd = (cmd << 8) + (cmd ^ 0xFF);
  if (address > 0xFF) return ((_reverse(address, 16) << 16) + cmd) & 0xFFFFFFFF;
  final a = _reverse(address & 0xFF, 8);
  return ((a << 24) + ((a ^ 0xFF) << 16) + cmd) & 0xFFFFFFFF;
}

int encodeSony(int nbits, int command, int address, int extended) {
  int r;
  switch (nbits) {
    case 12:
      r = address & 0x1F;
    case 15:
      r = address & 0xFF;
    case 20:
      r = (address & 0x1F) | ((extended & 0xFF) << 5);
    default:
      return 0;
  }
  return _reverse((r << 7) | (command & 0x7F), nbits);
}

int encodeRc5(int address, int command, bool released) =>
    ((released ? 1 : 0) << 11) | ((address & 0x1F) << 6) | (command & 0x3F);

IrEspRecv _rx(Object? o) => o as IrEspRecv;
IrEspSend _tx(Object? o) => o as IrEspSend;

/// A call whose integer arguments fall back to [defaults] when left out.
NativeFn _ints(
  int min,
  List<int> defaults,
  Object? Function(Object self, List<int> a) f, {
  bool returns = false,
}) => NativeFn((c) {
  c.need(min, defaults.length);
  final self = c.selfEv;
  final args = [for (var i = 0; i < c.n; i++) c.arg(i, c.t.ullong)];
  Object? run(Slots s) {
    final v = [for (final a in args) a(s) as int];
    for (var i = v.length; i < defaults.length; i++) {
      v.add(defaults[i]);
    }
    return f(self(s)!, v);
  }

  return returns
      ? Bound(c.t.ulong, (s) => (run(s)! as int) & 0xFFFFFFFF)
      : voidCall(c, run);
});

final _sendClass = NativeClass(
  'IRsend',
  construct: (c) {
    c.need(1, 3);
    final pin = c.u16(0);
    final m = c.m;
    return Bound(c.t.void_, (s) => IrEspSend(m, pin(s) as int));
  },
  methods: {
    'begin': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final t = _tx(self(s));
        t.m.hal.pinMode(t.tx.pin, PinMode.output);
        t.m.hal.digitalWrite(t.tx.pin, false);
      });
    }),
    'enableIROut': NativeFn((c) => voidCall(c, (_) {})),
    'sendNEC': _ints(1, const [
      0,
      32,
      0,
    ], (t, a) => _tx(t).sendNec(a[0], a[1], a[2])),
    'sendSony': _ints(1, const [
      0,
      20,
      2,
    ], (t, a) => _tx(t).sendSony(a[0], a[1], a[2])),
    'sendSony38': _ints(1, const [
      0,
      20,
      3,
    ], (t, a) => _tx(t).sendSony(a[0], a[1], a[2], hz: 38000)),
    'sendRC5': _ints(1, const [
      0,
      13,
      0,
    ], (t, a) => _tx(t).sendRc5(a[0], a[1], a[2])),
    'encodeNEC': _ints(
      2,
      const [0, 0],
      (t, a) => encodeNec(a[0], a[1]),
      returns: true,
    ),
    'encodeSony': _ints(
      3,
      const [0, 0, 0, 0],
      (t, a) => encodeSony(a[0], a[1], a[2], a[3]),
      returns: true,
    ),
    'encodeRC5': _ints(
      2,
      const [0, 0, 0],
      (t, a) => encodeRc5(a[0], a[1], a[2] != 0),
      returns: true,
    ),
    'encodeRC5X': _ints(
      2,
      const [0, 0, 0],
      (t, a) => ((a[1] >> 6) & 1) << 12 | encodeRc5(a[0], a[1], a[2] != 0),
      returns: true,
    ),
    'toggleRC5': _ints(1, const [0], (t, a) => a[0] ^ 0x800, returns: true),
  },
);

final _recvClass = NativeClass(
  'IRrecv',
  construct: (c) {
    c.need(1, 5);
    final pin = c.u16(0);
    final timeout = c.n > 2 ? c.u8(2) : (_) => 15;
    final m = c.m;
    return Bound(
      c.t.void_,
      (s) => IrEspRecv(m, pin(s) as int, timeout(s) as int),
    );
  },
  methods: {
    'enableIRIn': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      return voidCall(c, (s) => _rx(self(s)).capture.start());
    }),
    'disableIRIn': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _rx(self(s)).capture.stop());
    }),
    'pause': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _rx(self(s)).capture.stop());
    }),
    'resume': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final r = _rx(self(s))..resume();
        r.capture.start();
      });
    }),
    'decode': NativeFn((c) {
      c.need(1, 4);
      final self = c.selfEv;
      final out = c.raw(0);
      return Bound(
        c.t.bool_,
        (s) => _rx(self(s)).decode(nativeArg<DecodeResults>(out(s))) ? 1 : 0,
      );
    }),
    'setTolerance': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      final v = c.intOr(0, 25);
      return voidCall(c, (s) => _rx(self(s)).tolerance = v(s) as int);
    }),
    'getTolerance': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) => _rx(self(s)).tolerance);
    }),
    'getBufSize': NativeFn((c) => Bound(c.t.ushort, (_) => 100)),
    'setUnknownThreshold': NativeFn((c) => voidCall(c, (_) {})),
  },
);

String _readable(DecodeResults r) =>
    'Protocol  : ${irEspTypeName(r[DecodeResults.type], repeat: r[DecodeResults.repeat] == 1)}\n'
    'Code      : 0x${uint64ToText(r[DecodeResults.value], 16)} (${r[DecodeResults.bits]} Bits)\n';

final irEspLibrary = Library(
  name: 'IRremoteESP8266',
  headers: const ['IRremoteESP8266.h', 'IRrecv.h', 'IRsend.h', 'IRutils.h'],
  macros: {
    for (final e in _types.entries) e.key: '${e.value}',
    'decode_type_t': 'int',
    'kNECBits': '32',
    'kRC5RawBits': '14',
    'kRC5Bits': '12',
    'kRC5XBits': '13',
    'kSony12Bits': '12',
    'kSony15Bits': '15',
    'kSony20Bits': '20',
    'kSonyMinBits': '12',
    'kSonyMinRepeat': '2',
    'kNoRepeat': '0',
    'kRawBuf': '100',
    'kTimeoutMs': '15',
    'kTolerance': '25',
    'kUseDefTol': '255',
    'kUnknownThreshold': '6',
    'kRepeat': '0xFFFFFFFFFFFFFFFFULL',
    'kDutyDefault': '50',
  },
  classes: [_resultsClass, _sendClass, _recvClass],
  functions: {
    'typeToString': NativeFn((c) {
      c.need(1, 2);
      final ty = c.int_(0);
      final rep = c.n > 1 ? c.boolean(1) : (_) => 0;
      return Bound(
        c.t.string,
        (s) => irEspTypeName(ty(s) as int, repeat: rep(s) == 1),
      );
    }),
    'uint64ToString': NativeFn((c) {
      c.need(1, 2);
      final v = c.arg(0, c.t.ullong);
      final base = c.intOr(1, 10);
      return Bound(
        c.t.string,
        (s) => uint64ToText(v(s) as int, base(s) as int),
      );
    }),
    'serialPrintUint64': NativeFn((c) {
      c.need(1, 2);
      final v = c.arg(0, c.t.ullong);
      final base = c.intOr(1, 10);
      final m = c.m;
      return voidCall(
        c,
        (s) =>
            SerialPort(m, 0).write(uint64ToText(v(s) as int, base(s) as int)),
      );
    }),
    'resultToHexidecimal': NativeFn((c) {
      c.need(1);
      final r = c.raw(0);
      return Bound(
        c.t.string,
        (s) =>
            '0x${uint64ToText(nativeArg<DecodeResults>(r(s))[DecodeResults.value], 16)}',
      );
    }),
    'resultToHumanReadableBasic': NativeFn((c) {
      c.need(1);
      final r = c.raw(0);
      return Bound(
        c.t.string,
        (s) => _readable(nativeArg<DecodeResults>(r(s))),
      );
    }),
  },
);
