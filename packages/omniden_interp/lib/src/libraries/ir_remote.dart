/// The IRremote library, version 4.7.1: the `IrReceiver` and `IrSender`
/// objects, the decoded `IRData`, `getProtocolString` and the protocol and
/// flag names. It sends and decodes NEC, RC5 and Sony frames; any other
/// frame decodes as UNKNOWN with the library's hash.
///
/// API from https://github.com/Arduino-IRremote/Arduino-IRremote/tree/v4.7.1/src
/// (IRremoteInt.h, IRProtocol.h, IRReceive.hpp, IRSend.hpp, ir_NEC.hpp,
/// ir_RC5_RC6.hpp, ir_Sony.hpp).
library;

import '../core_lib.dart' show SerialPort;
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';
import 'ir_link.dart';

/// `decode_type_t`, in the library's order.
const irRemoteProtocols = [
  'UNKNOWN', 'PULSE_WIDTH', 'PULSE_DISTANCE', 'APPLE', 'DENON', 'JVC', //
  'LG', 'NEC', 'NEC2', 'ONKYO', 'PANASONIC', 'KASEIKYO', 'KASEIKYO_DENON',
  'KASEIKYO_SHARP', 'KASEIKYO_JVC', 'KASEIKYO_MITSUBISHI', 'RC5', 'RC6',
  'RC6A', 'SAMSUNG', 'SAMSUNGLG', 'SAMSUNG48', 'SHARP', 'SONY',
  'BANG_OLUFSEN', 'BOSEWAVE', 'LEGO_PF', 'MAGIQUEST', 'WHYNTER', 'MARANTZ',
  'FAST', 'OPENLASIR', 'OTHER',
];

/// What `getProtocolString` returns for each, from IRProtocol.hpp.
const _protocolNames = [
  'UNKNOWN', 'PulseWidth', 'PulseDistance', 'Apple', 'Denon', 'JVC', 'LG', //
  'NEC', 'NEC2', 'Onkyo', 'Panasonic', 'Kaseikyo', 'Kaseikyo_Denon',
  'Kaseikyo_Sharp', 'Kaseikyo_JVC', 'Kaseikyo_Mitsubishi', 'RC5', 'RC6',
  'RC6A', 'Samsung', 'SamsungLG', 'Samsung48', 'Sharp', 'Sony',
  'Bang&Olufsen', 'BoseWave', 'Lego', 'MagiQuest', 'Whynter', 'Marantz',
  'FAST', 'OpenLASIR', 'OTHER',
];

int _p(String name) => irRemoteProtocols.indexOf(name);

/// `getProtocolString(protocol)`.
String irRemoteProtocolName(int protocol) =>
    protocol >= 0 && protocol < _protocolNames.length
    ? _protocolNames[protocol]
    : _protocolNames.last;

abstract final class IrFlags {
  static const isRepeat = 0x01;
  static const toggleBit = 0x08;
  static const differentRepeat = 0x20;
  static const wasOverflow = 0x40;
  static const msbFirst = 0x80;
}

/// The largest gaps after which a frame still counts as a repeat, per
/// protocol, from each decoder's MAXIMUM_REPEAT_DISTANCE.
const _necMaxRepeatGap = 110000 - 49900 + 10000;
const _rc5MaxRepeatGap = (113792 - 23114) * 5 ~/ 4;
const _sonyMaxRepeatGap = 45000 - 17400;

/// `struct IRData`: its members in order.
class IrData implements NativeObject {
  @override
  final List<Object?> slots = List<Object?>.filled(9, 0);

  static const protocol = 0, address = 1, command = 2, extra = 3;
  static const raw = 4, numberOfBits = 5, flags = 6, rawlen = 7, gap = 8;

  void clear() => slots.fillRange(0, slots.length, 0);
  int operator [](int i) => slots[i] as int;
  void operator []=(int i, int v) => slots[i] = v;
}

final irDataClass = NativeClass(
  'IRData',
  construct: (c) => Bound(c.t.void_, (_) => IrData()),
  fields: {
    'protocol': NativeField(IrData.protocol, (t) => t.int_),
    'address': NativeField(IrData.address, (t) => t.ushort),
    'command': NativeField(IrData.command, (t) => t.ushort),
    'extra': NativeField(IrData.extra, (t) => t.ushort),
    'decodedRawData': NativeField(IrData.raw, (t) => t.ulong),
    'numberOfBits': NativeField(IrData.numberOfBits, (t) => t.ushort),
    'flags': NativeField(IrData.flags, (t) => t.uchar),
    'rawlen': NativeField(IrData.rawlen, (t) => t.ushort),
    'initialGapTicks': NativeField(IrData.gap, (t) => t.ushort),
  },
);

/// The library's receiver: it records the pin's edges from an interrupt
/// and decodes a frame once the line has been quiet for 8 ms.
class IrRemoteRecv implements NativeObject {
  IrRemoteRecv(this.m);
  final Machine m;
  IrCapture? capture;
  final IrData data = IrData();
  List<int>? _pending;
  bool _stopped = false;
  int _lastAddress = 0, _lastCommand = 0, _lastProtocol = 0;

  /// RECORD_GAP_MICROS: the space that ends a frame.
  static const recordGapUs = 8000;

  @override
  late final List<Object?> slots = [data];

  void begin(int pin) {
    capture?.stop();
    capture = IrCapture(m, pin, gapUs: recordGapUs)..start();
    _stopped = false;
    _pending = null;
  }

  void start() {
    capture?.start();
    _stopped = false;
  }

  void stop() {
    capture?.stop();
    _stopped = true;
  }

  /// A complete frame waits, taken from the capture and held until
  /// resume().
  bool available() {
    if (_stopped) return false;
    _pending ??= capture?.take();
    return _pending != null;
  }

  bool decode() {
    if (!available()) return false;
    final times = _pending!;
    final gapUs = capture!.gapBefore;
    data.clear();
    data[IrData.rawlen] = times.length + 1;
    data[IrData.gap] = (gapUs ~/ 50).clamp(0, 0xFFFF);
    final f = IrDecode.frame(times);
    if (f == null) {
      if (times.length + 1 < 6) {
        _pending = null;
        return false;
      }
      data[IrData.protocol] = 0;
      data[IrData.raw] = IrDecode.hash(times);
      return true;
    }
    switch (f.protocol) {
      case IrProtocol.nec when f.repeat:
        data[IrData.flags] = IrFlags.isRepeat;
        data[IrData.address] = _lastAddress;
        data[IrData.command] = _lastCommand;
        data[IrData.protocol] = _lastProtocol;
        return true;
      case IrProtocol.nec:
        final raw = f.lsbFirst;
        final (address, command) = f.fields;
        data[IrData.raw] = raw;
        data[IrData.address] = address;
        if ((raw >> 16) & 0xFF == (~(raw >> 24)) & 0xFF) {
          data[IrData.protocol] = _p('NEC');
          data[IrData.command] = command;
        } else {
          data[IrData.protocol] = _p('ONKYO');
          data[IrData.command] = (raw >> 16) & 0xFFFF;
        }
        data[IrData.numberOfBits] = 32;
        if (gapUs < _necMaxRepeatGap) {
          data[IrData.flags] = IrFlags.isRepeat | IrFlags.differentRepeat;
          data[IrData.protocol] = _p('NEC2');
        }
      case IrProtocol.rc5:
        final raw = f.msbFirst;
        final (address, command) = f.fields;
        data[IrData.raw] = raw;
        data[IrData.address] = address;
        data[IrData.command] = command;
        data[IrData.protocol] = _p('RC5');
        data[IrData.numberOfBits] = 13;
        data[IrData.flags] =
            IrFlags.msbFirst |
            ((raw >> 11) & 1 == 1 ? IrFlags.toggleBit : 0) |
            (gapUs < _rc5MaxRepeatGap ? IrFlags.isRepeat : 0);
      case IrProtocol.sony:
        final (address, command) = f.fields;
        data[IrData.raw] = f.lsbFirst;
        data[IrData.address] = address;
        data[IrData.command] = command;
        data[IrData.protocol] = _p('SONY');
        data[IrData.numberOfBits] = f.bits.length;
        if (gapUs < _sonyMaxRepeatGap) data[IrData.flags] = IrFlags.isRepeat;
    }
    _lastAddress = data[IrData.address];
    _lastCommand = data[IrData.command];
    _lastProtocol = data[IrData.protocol];
    return true;
  }

  void resume() => _pending = null;

  /// printIRResultShort's line for the frame just decoded.
  String shortLine() {
    final p = data[IrData.protocol];
    final flags = data[IrData.flags];
    final b = StringBuffer('Protocol=${irRemoteProtocolName(p)}');
    if (p == 0) {
      b.write(' Hash=0x${_hex(data[IrData.raw])}');
      b.write(
        ' ${(data[IrData.rawlen] + 1) ~/ 2} bits (incl. gap and start) received',
      );
      return b.toString();
    }
    b.write(' Address=0x${_hex(data[IrData.address])}');
    b.write(' Command=0x${_hex(data[IrData.command])}');
    if (flags & IrFlags.toggleBit != 0) b.write(' Toggle=1');
    if (flags & IrFlags.isRepeat == 0 || data[IrData.raw] != 0) {
      b.write(' Raw-Data=0x${_hex(data[IrData.raw])}');
      b.write(' ${data[IrData.numberOfBits]} bits');
      b.write(flags & IrFlags.msbFirst != 0 ? ' MSB first' : ' LSB first');
    }
    if (flags & IrFlags.isRepeat != 0) b.write(' Repeat');
    return b.toString();
  }
}

String _hex(int v) => v.toRadixString(16).toUpperCase();

/// The library's sender: the carrier is switched on the pin for each mark.
class IrRemoteSend {
  IrRemoteSend(this.m);
  final Machine m;
  IrTransmitter? tx;
  int _toggle = 1;

  /// The pin a board's timer fixes, where it has one: pin 3 on the Uno.
  int get defaultPin => m.board.isAvr ? 3 : 4;

  void begin(int pin) => tx = IrTransmitter(m, pin);

  IrTransmitter get _tx => tx ??= IrTransmitter(m, defaultPin);

  /// Sends [first] then, every [period] from frame start to frame start,
  /// [repeat] (or [first] again) [repeats] more times.
  void _sendRepeated(
    List<int> first,
    List<int>? repeat,
    int repeats,
    int period,
    int hz,
  ) {
    final t = _tx;
    for (var i = 0; i <= repeats; i++) {
      final frame = i == 0 ? first : (repeat ?? first);
      t.send(frame, hz);
      if (i < repeats) t.gap(period - frame.fold(0, (a, b) => a + b));
    }
  }

  void sendNecRaw(int raw, int repeats) => _sendRepeated(
    IrEncode.nec(raw),
    IrEncode.necRepeat,
    repeats,
    IrTiming.necPeriod,
    IrTiming.carrierHz(IrProtocol.nec),
  );

  void sendNec(int address, int command, int repeats) =>
      sendNecRaw(IrEncode.necData(address, command), repeats);

  void sendRc5(int address, int command, int repeats, bool autoToggle) {
    if (autoToggle) _toggle ^= 1;
    final frame = IrEncode.rc5(
      IrEncode.rc5Data(address, command, toggle: _toggle == 1),
    );
    _sendRepeated(
      frame,
      null,
      repeats,
      IrTiming.rc5Period,
      IrTiming.carrierHz(IrProtocol.rc5),
    );
  }

  void sendSony(int address, int command, int repeats, int bits) {
    final data = (address << 7) | (command & 0x7F);
    _sendRepeated(
      IrEncode.sony(data, bits),
      null,
      repeats,
      IrTiming.sonyPeriod,
      IrTiming.carrierHz(IrProtocol.sony),
    );
  }
}

IrRemoteRecv _rx(Object? o) => o as IrRemoteRecv;
IrRemoteSend _tx(Object? o) => o as IrRemoteSend;

NativeFn _rxVoid(void Function(IrRemoteRecv r) f) => NativeFn((c) {
  final self = c.selfEv;
  return voidCall(c, (s) => f(_rx(self(s))));
});

final _recvClass = NativeClass(
  'IRrecv',
  construct: (c) => c.error(
    'This version of IRremote has one receiver, IrReceiver. Call IrReceiver.begin(pin).',
  ),
  fields: {'decodedIRData': NativeField(0, (t) => irDataClass.type)},
  methods: {
    'begin': NativeFn((c) {
      c.need(1, 3);
      final self = c.selfEv;
      final pin = c.u8(0);
      return voidCall(c, (s) => _rx(self(s)).begin(pin(s) as int));
    }),
    'start': _rxVoid((r) => r.start()),
    'enableIRIn': _rxVoid((r) => r.start()),
    'restartAfterSend': _rxVoid((r) => r.start()),
    'stop': _rxVoid((r) => r.stop()),
    'disableIRIn': _rxVoid((r) => r.stop()),
    'end': _rxVoid((r) => r.stop()),
    'resume': _rxVoid((r) => r.resume()),
    'available': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _rx(self(s)).available() ? 1 : 0);
    }),
    'decode': NativeFn((c) {
      c.need(0);
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _rx(self(s)).decode() ? 1 : 0);
    }),
    'read': NativeFn((c) {
      final self = c.selfEv;
      return Bound(PointerType(irDataClass.type), (s) {
        final r = _rx(self(s));
        return r.decode() ? Ptr([r.data], 0) : null;
      });
    }),
    'isIdle': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _rx(self(s)).available() ? 0 : 1);
    }),
    'getProtocolString': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        PointerType(c.t.char),
        (s) => Ptr(
          cStringList(
            irRemoteProtocolName(_rx(self(s)).data[IrData.protocol]),
            c.t.char,
          ),
          0,
        ),
      );
    }),
    'printIRResultShort': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final out = c.raw(0);
      return voidCall(c, (s) {
        final line = _rx(self(s)).shortLine();
        nativeArg<SerialPort>(out(s)).write('$line\r\n');
      });
    }),
    'printIRSendUsage': NativeFn((c) => voidCall(c, (_) {})),
  },
);

NativeFn _sendFn(
  int min,
  int max,
  void Function(IrRemoteSend tx, List<int> args) f,
  List<int> defaults,
) => NativeFn((c) {
  c.need(min, max);
  final self = c.selfEv;
  final args = [for (var i = 0; i < c.n; i++) c.ulong(i)];
  return voidCall(c, (s) {
    final v = [for (final a in args) a(s) as int];
    for (var i = v.length; i < max; i++) {
      v.add(defaults[i]);
    }
    f(_tx(self(s)), v);
  });
});

final _sendClass = NativeClass(
  'IRsend',
  construct: (c) => c.error(
    'This version of IRremote has one sender, IrSender. Call IrSender.begin(pin).',
  ),
  methods: {
    'begin': NativeFn((c) {
      c.need(0, 3);
      final self = c.selfEv;
      final pin = c.n > 0 ? c.u8(0) : null;
      return voidCall(c, (s) {
        final t = _tx(self(s));
        t.begin(pin == null ? t.defaultPin : pin(s) as int);
      });
    }),
    'enableIROut': NativeFn((c) => voidCall(c, (_) {})),
    'sendNEC': _sendFn(
      3,
      3,
      (t, a) => t.sendNec(a[0], a[1], a[2].toSigned(8)),
      const [0, 0, 0],
    ),
    'sendNECRaw': _sendFn(
      1,
      2,
      (t, a) => t.sendNecRaw(a[0], a[1].toSigned(8)),
      const [0, 0],
    ),
    'sendRC5': _sendFn(
      3,
      4,
      (t, a) => t.sendRc5(a[0], a[1], a[2].toSigned(8), a[3] != 0),
      const [0, 0, 0, 1],
    ),
    'sendSony': _sendFn(
      3,
      4,
      (t, a) => t.sendSony(a[0], a[1], a[2].toSigned(8), a[3]),
      const [0, 0, 0, 12],
    ),
  },
);

final irRemoteLibrary = Library(
  name: 'IRremote',
  headers: const ['IRremote.hpp', 'IRremote.h', 'TinyIRReceiver.hpp'],
  macros: {
    for (final (i, p) in irRemoteProtocols.indexed) p: '$i',
    'decode_type_t': 'int',
    'IRDATA_FLAGS_EMPTY': '0x00',
    'IRDATA_FLAGS_IS_REPEAT': '0x01',
    'IRDATA_FLAGS_IS_AUTO_REPEAT': '0x02',
    'IRDATA_FLAGS_PARITY_FAILED': '0x04',
    'IRDATA_FLAGS_TOGGLE_BIT': '0x08',
    'IRDATA_TOGGLE_BIT_MASK': '0x08',
    'IRDATA_FLAGS_EXTRA_INFO': '0x10',
    'IRDATA_FLAGS_IS_PROTOCOL_WITH_DIFFERENT_REPEAT': '0x20',
    'IRDATA_FLAGS_WAS_OVERFLOW': '0x40',
    'IRDATA_FLAGS_IS_MSB_FIRST': '0x80',
    'IRDATA_FLAGS_IS_LSB_FIRST': '0x00',
    'DISABLE_LED_FEEDBACK': 'false',
    'ENABLE_LED_FEEDBACK': 'true',
    'USE_DEFAULT_FEEDBACK_LED_PIN': '0',
    'NO_REPEATS': '0',
    'SIRCS_12_PROTOCOL': '12',
    'SIRCS_15_PROTOCOL': '15',
    'SIRCS_20_PROTOCOL': '20',
    'NEC_KHZ': '38',
    'SONY_KHZ': '40',
    'RC5_RC6_KHZ': '36',
  },
  classes: [irDataClass, _recvClass, _sendClass],
  objects: {
    'IrReceiver': ('IRrecv', IrRemoteRecv.new),
    'IrSender': ('IRsend', IrRemoteSend.new),
  },
  functions: {
    'getProtocolString': NativeFn((c) {
      c.need(1);
      final p = c.int_(0);
      return Bound(
        PointerType(c.t.char),
        (s) => Ptr(cStringList(irRemoteProtocolName(p(s) as int), c.t.char), 0),
      );
    }),
  },
);
