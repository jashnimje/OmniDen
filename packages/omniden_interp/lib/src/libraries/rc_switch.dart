/// The rc-switch library, version 2.6.4: `RCSwitch` sends and receives
/// the on-off keyed codes of 433 MHz remote sockets, door contacts and
/// handsets, in its twelve pulse protocols.
///
/// API and protocol table from
/// https://github.com/sui77/rc-switch/blob/2.6.4/RCSwitch.h and
/// https://github.com/sui77/rc-switch/blob/2.6.4/RCSwitch.cpp
library;

import '../core_lib.dart' show interruptPinOf;
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// One of the library's protocols: the base pulse in microseconds, and the
/// high and low lengths, in pulses, of the sync, a 0 and a 1.
class RcProtocol {
  const RcProtocol(
    this.pulseLength,
    this.sync,
    this.zero,
    this.one, {
    this.inverted = false,
  });

  final int pulseLength;
  final (int, int) sync;
  final (int, int) zero;
  final (int, int) one;
  final bool inverted;

  RcProtocol withPulse(int us) =>
      RcProtocol(us, sync, zero, one, inverted: inverted);
}

/// `proto[]`, protocols 1 to 12.
const rcProtocols = [
  RcProtocol(350, (1, 31), (1, 3), (3, 1)),
  RcProtocol(650, (1, 10), (1, 2), (2, 1)),
  RcProtocol(100, (30, 71), (4, 11), (9, 6)),
  RcProtocol(380, (1, 6), (1, 3), (3, 1)),
  RcProtocol(500, (6, 14), (1, 2), (2, 1)),
  RcProtocol(450, (23, 1), (1, 2), (2, 1), inverted: true),
  RcProtocol(150, (2, 62), (1, 6), (6, 1)),
  RcProtocol(200, (3, 130), (7, 16), (3, 16)),
  RcProtocol(200, (130, 7), (16, 7), (16, 3), inverted: true),
  RcProtocol(365, (18, 1), (3, 1), (1, 3), inverted: true),
  RcProtocol(270, (36, 1), (1, 2), (2, 1), inverted: true),
  RcProtocol(320, (36, 1), (1, 2), (2, 1), inverted: true),
];

/// The levels and lengths one transmission of [code] makes, as `send`
/// does it: the bits highest first, then the sync. Each pair is (high,
/// microseconds).
List<(bool, int)> rcPulses(int code, int length, RcProtocol p) {
  final out = <(bool, int)>[];
  void pulse((int, int) hl) {
    out
      ..add((!p.inverted, p.pulseLength * hl.$1))
      ..add((p.inverted, p.pulseLength * hl.$2));
  }

  for (var i = length - 1; i >= 0; i--) {
    pulse((code >> i) & 1 == 1 ? p.one : p.zero);
  }
  pulse(p.sync);
  return out;
}

/// What the receiver last decoded.
class RcReceived {
  const RcReceived(this.value, this.bits, this.delay, this.protocol);
  final int value;
  final int bits;
  final int delay;
  final int protocol;

  @override
  String toString() => '$value/$bits bits/protocol $protocol';
}

/// `handleInterrupt` and `receiveProtocol`: fed the time between edges, it
/// decodes a code once the same sync gap has been seen twice.
class RcDecoder {
  int tolerance = 60;
  static const separationLimit = 4300;
  static const maxChanges = 67;

  final List<int> timings = List.filled(maxChanges, 0);
  int _changeCount = 0;
  int _repeatCount = 0;

  /// The time since the last edge, at an edge. Returns what decoded, if
  /// anything.
  RcReceived? edge(int duration) {
    RcReceived? got;
    if (duration > separationLimit) {
      if (_repeatCount == 0 || (duration - timings[0]).abs() < 200) {
        _repeatCount++;
        if (_repeatCount == 2) {
          for (var p = 1; p <= rcProtocols.length; p++) {
            got = _protocol(p, _changeCount);
            if (got != null) break;
          }
          _repeatCount = 0;
        }
      }
      _changeCount = 0;
    }
    if (_changeCount >= maxChanges) {
      _changeCount = 0;
      _repeatCount = 0;
    }
    timings[_changeCount++] = duration;
    return got;
  }

  RcReceived? _protocol(int p, int changeCount) {
    final pro = rcProtocols[p - 1];
    var code = 0;
    final syncPulses = pro.sync.$2 > pro.sync.$1 ? pro.sync.$2 : pro.sync.$1;
    final delay = timings[0] ~/ syncPulses;
    final tol = delay * tolerance ~/ 100;
    for (var i = pro.inverted ? 2 : 1; i < changeCount - 1; i += 2) {
      code = (code << 1) & 0xFFFFFFFF;
      bool near(int t, int pulses) => (t - delay * pulses).abs() < tol;
      if (near(timings[i], pro.zero.$1) && near(timings[i + 1], pro.zero.$2)) {
      } else if (near(timings[i], pro.one.$1) &&
          near(timings[i + 1], pro.one.$2)) {
        code |= 1;
      } else {
        return null;
      }
    }
    if (changeCount > 7) {
      return RcReceived(code, (changeCount - 1) ~/ 2, delay, p);
    }
    return null;
  }
}

/// The class's static receive state, shared by every RCSwitch the sketch
/// makes, as the library keeps it.
class RcShared {
  final RcDecoder decoder = RcDecoder();
  int value = 0, bits = 0, delay = 0, protocol = 0;
  int lastTime = 0;
}

class RcSwitchModel {
  RcSwitchModel(this.m);
  final Machine m;
  int txPin = -1;
  int rxInterrupt = -1;
  int repeat = 10;
  RcProtocol protocol = rcProtocols[0];

  RcShared get shared =>
      m.libraryState.putIfAbsent(RcShared, RcShared.new) as RcShared;

  int get _rxPin => interruptPinOf(m.board, rxInterrupt);

  void enableReceive(int interrupt) {
    rxInterrupt = interrupt;
    if (interrupt == -1) return;
    final sh = shared
      ..value = 0
      ..bits = 0;
    final pin = _rxPin;
    if (pin < 0) return;
    m.hal.attachInterrupt(pin, InterruptMode.change, () {
      final now = m.hal.micros & 0xFFFFFFFF;
      final got = sh.decoder.edge((now - sh.lastTime) & 0xFFFFFFFF);
      sh.lastTime = now;
      if (got != null) {
        sh
          ..value = got.value
          ..bits = got.bits
          ..delay = got.delay
          ..protocol = got.protocol;
      }
    });
  }

  void disableReceive() {
    final pin = _rxPin;
    if (rxInterrupt != -1 && pin >= 0) m.hal.detachInterrupt(pin);
    rxInterrupt = -1;
  }

  void enableTransmit(int pin) {
    txPin = pin;
    m.hal.pinMode(pin, PinMode.output);
  }

  void send(int code, int length) {
    if (txPin == -1) return;
    final backup = rxInterrupt;
    if (backup != -1) disableReceive();
    m.sync();
    final pulses = rcPulses(code, length, protocol);
    for (var r = 0; r < repeat; r++) {
      for (final (high, us) in pulses) {
        m.hal.digitalWrite(txPin, high);
        m.advance(us);
      }
    }
    m.hal.digitalWrite(txPin, false);
    if (backup != -1) enableReceive(backup);
  }

  void sendTriState(String? word) {
    if (word == null) return;
    var code = 0, length = 0;
    for (final ch in word.split('')) {
      code <<= 2;
      if (ch == 'F') code |= 1;
      if (ch == '1') code |= 3;
      length += 2;
    }
    send(code, length);
  }

  void sendBits(String word) {
    var code = 0;
    for (final ch in word.split('')) {
      code = (code << 1) | (ch != '0' ? 1 : 0);
    }
    send(code, word.length);
  }
}

String rcCodeWordA(String group, String device, bool on) =>
    '${[for (var i = 0; i < 5; i++) i < group.length && group[i] == '0' ? 'F' : '0'].join()}'
    '${[for (var i = 0; i < 5; i++) i < device.length && device[i] == '0' ? 'F' : '0'].join()}'
    '${on ? '0F' : 'F0'}';

String? rcCodeWordB(int address, int channel, bool on) {
  if (address < 1 || address > 4 || channel < 1 || channel > 4) return null;
  return '${[for (var i = 1; i <= 4; i++) address == i ? '0' : 'F'].join()}'
      '${[for (var i = 1; i <= 4; i++) channel == i ? '0' : 'F'].join()}'
      'FFF${on ? 'F' : '0'}';
}

String? rcCodeWordC(int family, int group, int device, bool on) {
  final f = family - 0x61;
  if (f < 0 || f > 15 || group < 1 || group > 4 || device < 1 || device > 4) {
    return null;
  }
  String b(int v, int bit) => v & bit != 0 ? 'F' : '0';
  return '${b(f, 1)}${b(f, 2)}${b(f, 4)}${b(f, 8)}'
      '${b(device - 1, 1)}${b(device - 1, 2)}${b(group - 1, 1)}${b(group - 1, 2)}'
      '0FF${on ? 'F' : '0'}';
}

String? rcCodeWordD(int group, int device, bool on) {
  final g = group >= 0x61 ? group - 0x61 : group - 0x41;
  if (g < 0 || g > 3 || device < 1 || device > 3) return null;
  return '${[for (var i = 0; i < 4; i++) g == i ? '1' : 'F'].join()}'
      '${[for (var i = 1; i <= 3; i++) device == i ? '1' : 'F'].join()}'
      '000${on ? '10' : '01'}';
}

RcSwitchModel _rc(Object? o) => o as RcSwitchModel;

const _channelCodes = ['00000', '10000', '01000', '00100', '00010', '00001'];

NativeFn _switch(bool on) => NativeFn((c) {
  c.need(2, 3);
  final self = c.selfEv;
  if (c.n == 3) {
    final f = c.u8(0), g = c.int_(1), d = c.int_(2);
    return voidCall(
      c,
      (s) => _rc(self(s))
          .sendTriState(rcCodeWordC(f(s) as int, g(s) as int, d(s) as int, on)),
    );
  }
  if (c.isText(0)) {
    final group = c.text(0);
    if (c.isText(1)) {
      final dev = c.text(1);
      return voidCall(
        c,
        (s) => _rc(
          self(s),
        ).sendTriState(rcCodeWordA(group(s) as String, dev(s) as String, on)),
      );
    }
    final ch = c.int_(1);
    return voidCall(c, (s) {
      final n = ch(s) as int;
      if (n < 0 || n > 5) return;
      _rc(self(s))
          .sendTriState(rcCodeWordA(group(s) as String, _channelCodes[n], on));
    });
  }
  final a = c.int_(0), b = c.int_(1);
  final t0 = c.type(0);
  final isChar = t0 is IntType && t0.isChar;
  return voidCall(c, (s) {
    final x = a(s) as int, y = b(s) as int;
    _rc(self(s))
        .sendTriState(isChar ? rcCodeWordD(x, y, on) : rcCodeWordB(x, y, on));
  });
});

NativeFn _getter(int Function(RcSwitchModel r) f, CType Function(Types t) ty) =>
    NativeFn((c) {
      final self = c.selfEv;
      return Bound(ty(c.t), (s) => f(_rc(self(s))));
    });

final rcSwitchClass = NativeClass(
  'RCSwitch',
  construct: (c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.void_, (_) => RcSwitchModel(m));
  },
  methods: {
    'enableReceive': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      final n = c.n == 1 ? c.int_(0) : null;
      return voidCall(c, (s) {
        final r = _rc(self(s));
        r.enableReceive(n == null ? r.rxInterrupt : n(s) as int);
      });
    }),
    'disableReceive': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _rc(self(s)).disableReceive());
    }),
    'available': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _rc(self(s)).shared.value != 0 ? 1 : 0);
    }),
    'resetAvailable': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _rc(self(s)).shared.value = 0);
    }),
    'getReceivedValue': _getter((r) => r.shared.value, (t) => t.ulong),
    'getReceivedBitlength': _getter((r) => r.shared.bits, (t) => t.uint),
    'getReceivedDelay': _getter((r) => r.shared.delay, (t) => t.uint),
    'getReceivedProtocol': _getter((r) => r.shared.protocol, (t) => t.uint),
    'getReceivedRawdata': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        PointerType(c.t.uint),
        (s) => Ptr(List<Object?>.of(_rc(self(s)).shared.decoder.timings), 0),
      );
    }),
    'enableTransmit': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final pin = c.int_(0);
      return voidCall(c, (s) => _rc(self(s)).enableTransmit(pin(s) as int));
    }),
    'disableTransmit': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _rc(self(s)).txPin = -1);
    }),
    'setPulseLength': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.int_(0);
      return voidCall(c, (s) {
        final r = _rc(self(s));
        r.protocol = r.protocol.withPulse(v(s) as int);
      });
    }),
    'setRepeatTransmit': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.int_(0);
      return voidCall(c, (s) => _rc(self(s)).repeat = v(s) as int);
    }),
    'setReceiveTolerance': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.int_(0);
      return voidCall(
        c,
        (s) => _rc(self(s)).shared.decoder.tolerance = v(s) as int,
      );
    }),
    'setProtocol': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final p = c.int_(0);
      final len = c.n > 1 ? c.int_(1) : null;
      return voidCall(c, (s) {
        final r = _rc(self(s));
        var n = p(s) as int;
        if (n < 1 || n > rcProtocols.length) n = 1;
        r.protocol = rcProtocols[n - 1];
        if (len != null) r.protocol = r.protocol.withPulse(len(s) as int);
      });
    }),
    'send': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      if (c.n == 1) {
        final w = c.text(0);
        return voidCall(c, (s) => _rc(self(s)).sendBits(w(s) as String));
      }
      final code = c.ulong(0), len = c.uint(1);
      return voidCall(
        c,
        (s) => _rc(self(s)).send(code(s) as int, len(s) as int),
      );
    }),
    'sendTriState': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final w = c.text(0);
      return voidCall(c, (s) => _rc(self(s)).sendTriState(w(s) as String));
    }),
    'switchOn': _switch(true),
    'switchOff': _switch(false),
  },
);

final rcSwitchLibrary = Library(
  name: 'rc-switch',
  headers: const ['RCSwitch.h'],
  macros: const {'RCSWITCH_MAX_CHANGES': '67'},
  classes: [rcSwitchClass],
);
