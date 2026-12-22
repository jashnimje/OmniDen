/// The IR link both IR libraries share: the NEC, RC5 and Sony frames as
/// mark and space times, the carrier they flash at, sending a frame on a
/// pin, and capturing one from a receiver's output.
///
/// The timings are the ones both libraries use:
/// - NEC: https://github.com/Arduino-IRremote/Arduino-IRremote/blob/v4.7.1/src/ir_NEC.hpp
///   and https://github.com/crankyoldgit/IRremoteESP8266/blob/v2.9.0/src/ir_NEC.h
/// - RC5: https://github.com/Arduino-IRremote/Arduino-IRremote/blob/v4.7.1/src/ir_RC5_RC6.hpp
///   and https://github.com/crankyoldgit/IRremoteESP8266/blob/v2.9.0/src/ir_RC5_RC6.cpp
/// - Sony: https://github.com/Arduino-IRremote/Arduino-IRremote/blob/v4.7.1/src/ir_Sony.hpp
///   and https://github.com/crankyoldgit/IRremoteESP8266/blob/v2.9.0/src/ir_Sony.cpp
library;

import '../hal.dart';
import '../runtime.dart';

/// The IR protocols the simulator sends and decodes.
enum IrProtocol { nec, rc5, sony }

/// One decoded frame, as the bits came over the air, before a library
/// turns them into its own fields.
class IrFrame {
  const IrFrame(this.protocol, this.bits, {this.repeat = false});

  final IrProtocol protocol;

  /// The data bits in the order they were sent. For RC5 the start bit is
  /// left out, so the field bit comes first.
  final List<int> bits;

  /// An NEC repeat frame: a held button, with no data of its own.
  final bool repeat;

  /// The bits read first-sent as the lowest bit.
  int get lsbFirst {
    var v = 0;
    for (var i = bits.length - 1; i >= 0; i--) {
      v = (v << 1) | bits[i];
    }
    return v;
  }

  /// The bits read first-sent as the highest bit.
  int get msbFirst {
    var v = 0;
    for (final b in bits) {
      v = (v << 1) | b;
    }
    return v;
  }

  /// The address and command a remote's button sends, as both libraries
  /// report them for this frame: NEC's 8-bit address (16 when its inverse
  /// does not match) and command, RC5's 5-bit address and 6 or 7-bit
  /// command, Sony's 7-bit command and 5, 8 or 13-bit address.
  (int address, int command) get fields => switch (protocol) {
    IrProtocol.nec => (_necAddress(lsbFirst), (lsbFirst >> 16) & 0xFF),
    IrProtocol.rc5 => (
      (msbFirst >> 6) & 0x1F,
      (msbFirst & 0x3F) | ((msbFirst >> 12) & 1 == 0 ? 0x40 : 0),
    ),
    IrProtocol.sony => (lsbFirst >> 7, lsbFirst & 0x7F),
  };

  static int _necAddress(int raw) {
    final lo = raw & 0xFF, hi = (raw >> 8) & 0xFF;
    return lo == (~hi & 0xFF) ? lo : raw & 0xFFFF;
  }

  @override
  String toString() {
    final (a, c) = fields;
    final name = protocol.name.toUpperCase();
    if (repeat) return '$name repeat';
    return '$name address 0x${a.toRadixString(16)} command 0x${c.toRadixString(16)}';
  }
}

/// Frame timings in microseconds.
abstract final class IrTiming {
  static const necUnit = 560;
  static const necHeaderMark = 16 * necUnit;
  static const necHeaderSpace = 8 * necUnit;
  static const necRepeatSpace = 4 * necUnit;
  static const necOneSpace = 3 * necUnit;

  /// From the start of one NEC frame to the next while a key is held.
  static const necPeriod = 110000;

  static const rc5Unit = 889;

  /// From the start of one RC5 frame to the next.
  static const rc5Period = 128 * rc5Unit;

  static const sonyUnit = 600;
  static const sonyHeaderMark = 4 * sonyUnit;

  /// From the start of one Sony frame to the next.
  static const sonyPeriod = 45000;

  static int carrierHz(IrProtocol p) => switch (p) {
    IrProtocol.nec => 38000,
    IrProtocol.rc5 => 36000,
    IrProtocol.sony => 40000,
  };
}

/// The mark and space times of frames: marks at even places, spaces at odd,
/// starting and ending with a mark.
abstract final class IrEncode {
  /// An NEC frame of 32 bits, the first-sent bit lowest in [lsbFirstData].
  static List<int> nec(int lsbFirstData) => [
    IrTiming.necHeaderMark,
    IrTiming.necHeaderSpace,
    for (var i = 0; i < 32; i++) ...[
      IrTiming.necUnit,
      (lsbFirstData >> i) & 1 == 1 ? IrTiming.necOneSpace : IrTiming.necUnit,
    ],
    IrTiming.necUnit,
  ];

  /// NEC's frame for [address] and [command], with the inverted copies.
  static int necData(int address, int command) {
    final a = address & 0xFF00 == 0
        ? (address & 0xFF) | ((~address & 0xFF) << 8)
        : address & 0xFFFF;
    return a | ((command & 0xFF) << 16) | ((~command & 0xFF) << 24);
  }

  /// The frame a held NEC button repeats.
  static const necRepeat = [
    IrTiming.necHeaderMark,
    IrTiming.necRepeatSpace,
    IrTiming.necUnit,
  ];

  /// An RC5 frame: the start bit, then [bits] (field, toggle, 5 address and
  /// 6 command bits) highest first. A 1 is a space then a mark.
  static List<int> rc5(int bits, {int count = 13}) {
    final levels = <bool>[];
    for (var i = count; i >= 0; i--) {
      final one = i == count || (bits >> i) & 1 == 1;
      levels
        ..add(!one)
        ..add(one);
    }
    return _runs(levels, IrTiming.rc5Unit);
  }

  /// RC5's 13 bits for [address] and [command]: the field bit is the
  /// inverse of the command's seventh bit.
  static int rc5Data(int address, int command, {bool toggle = false}) =>
      (command & 0x40 == 0 ? 1 << 12 : 0) |
      (toggle ? 1 << 11 : 0) |
      ((address & 0x1F) << 6) |
      (command & 0x3F);

  /// A Sony frame of [nbits], the first-sent bit lowest in [lsbFirstData]:
  /// a 1 is a 1200 us mark, a 0 a 600 us one, each after a 600 us space.
  static List<int> sony(int lsbFirstData, int nbits) => [
    IrTiming.sonyHeaderMark,
    for (var i = 0; i < nbits; i++) ...[
      IrTiming.sonyUnit,
      (lsbFirstData >> i) & 1 == 1 ? 2 * IrTiming.sonyUnit : IrTiming.sonyUnit,
    ],
  ];

  /// Marks for true and spaces for false, a [unit] each, joined into runs
  /// with the leading space dropped.
  static List<int> _runs(List<bool> levels, int unit) {
    final out = <int>[];
    bool? last;
    for (final mark in levels) {
      if (out.isEmpty && !mark) continue;
      if (mark == last) {
        out[out.length - 1] += unit;
      } else {
        out.add(unit);
        last = mark;
      }
    }
    if (out.length.isEven) out.removeLast();
    return out;
  }
}

/// Decodes captured mark and space times. Each time may be off by a
/// quarter, the tolerance both libraries use.
abstract final class IrDecode {
  static bool _near(int measured, int want) =>
      measured >= want * 3 ~/ 4 && measured <= want * 5 ~/ 4;

  /// The frame [times] holds, or null when it is none of the three.
  static IrFrame? frame(List<int> times) =>
      nec(times) ?? rc5(times) ?? sony(times);

  static IrFrame? nec(List<int> t) {
    if (t.isEmpty || !_near(t[0], IrTiming.necHeaderMark)) return null;
    if (t.length == 3) {
      return _near(t[1], IrTiming.necRepeatSpace) &&
              _near(t[2], IrTiming.necUnit)
          ? const IrFrame(IrProtocol.nec, [], repeat: true)
          : null;
    }
    if (t.length != 67 || !_near(t[1], IrTiming.necHeaderSpace)) return null;
    final bits = <int>[];
    for (var i = 0; i < 32; i++) {
      if (!_near(t[2 + 2 * i], IrTiming.necUnit)) return null;
      final space = t[3 + 2 * i];
      if (_near(space, IrTiming.necOneSpace)) {
        bits.add(1);
      } else if (_near(space, IrTiming.necUnit)) {
        bits.add(0);
      } else {
        return null;
      }
    }
    return IrFrame(IrProtocol.nec, bits);
  }

  static IrFrame? rc5(List<int> t) {
    if (t.length < 7 || t.length > 28) return null;
    const u = IrTiming.rc5Unit;
    // Half bits: the leading space of the start bit, then each run.
    final half = <bool>[false];
    for (var i = 0; i < t.length; i++) {
      final n = (t[i] + u ~/ 2) ~/ u;
      if (n < 1 || n > 2 || !_near(t[i], n * u)) return null;
      for (var k = 0; k < n; k++) {
        half.add(i.isEven);
      }
    }
    if (half.length.isOdd) half.add(false);
    final bits = <int>[];
    for (var i = 0; i + 1 < half.length; i += 2) {
      if (!half[i] && half[i + 1]) {
        bits.add(1);
      } else if (half[i] && !half[i + 1]) {
        bits.add(0);
      } else {
        return null;
      }
    }
    if (bits.length != 14 || bits.first != 1) return null;
    return IrFrame(IrProtocol.rc5, bits.sublist(1));
  }

  static IrFrame? sony(List<int> t) {
    if (t.isEmpty || !_near(t[0], IrTiming.sonyHeaderMark)) return null;
    final n = (t.length - 1) ~/ 2;
    if (t.length.isEven || !const {12, 15, 20}.contains(n)) return null;
    final bits = <int>[];
    for (var i = 0; i < n; i++) {
      if (!_near(t[1 + 2 * i], IrTiming.sonyUnit)) return null;
      final mark = t[2 + 2 * i];
      if (_near(mark, 2 * IrTiming.sonyUnit)) {
        bits.add(1);
      } else if (_near(mark, IrTiming.sonyUnit)) {
        bits.add(0);
      } else {
        return null;
      }
    }
    return IrFrame(IrProtocol.sony, bits);
  }

  /// The libraries' hash of an unknown frame: each time compared with the
  /// one two places on (shorter, about the same, longer), folded with
  /// 32-bit FNV. [times] starts with the first mark.
  static int hash(List<int> times) {
    var h = 2166136261;
    for (var i = 0; i + 2 < times.length; i++) {
      final a = times[i], b = times[i + 2];
      final v = b * 10 < a * 8
          ? 0
          : a * 10 < b * 8
          ? 2
          : 1;
      h = ((h * 16777619) & 0xFFFFFFFF) ^ v;
    }
    return h;
  }
}

/// Sends frames on a pin: the carrier on for each mark, off for each
/// space, on the board's clock. The call takes as long as the frame, as
/// the libraries' own sends do.
class IrTransmitter {
  IrTransmitter(this.m, this.pin);

  final Machine m;
  int pin;

  void send(List<int> times, int carrierHz) {
    m.sync();
    for (var i = 0; i < times.length; i++) {
      if (i.isEven) {
        m.hal.tone(pin, carrierHz, 0);
      } else {
        m.hal.noTone(pin);
      }
      m.advance(times[i]);
    }
    m.hal.noTone(pin);
  }

  /// Waits [us] between frames, the space after a frame.
  void gap(int us) {
    if (us > 0) m.advance(us);
  }
}

/// Records a receiver's output on a pin: it is low while light at the
/// carrier arrives (a mark) and high otherwise. A frame is complete once
/// the line has been high for [gapUs].
class IrCapture {
  IrCapture(this.m, this.pin, {this.gapUs = 5000, this.maxTimes = 200});

  final Machine m;
  final int pin;
  final int gapUs;
  final int maxTimes;

  final List<int> _times = [];
  int? _edgeAt;
  bool _level = true;
  bool _on = false;

  /// When the last complete frame ended, and the gap before it.
  int lastFrameEnd = -1 << 40;
  int gapBefore = 0;
  bool overflow = false;

  void start() {
    if (_on) return;
    _on = true;
    m.hal.pinMode(pin, PinMode.input);
    _level = m.hal.digitalRead(pin);
    m.hal.attachInterrupt(pin, InterruptMode.change, _edge);
  }

  void stop() {
    if (!_on) return;
    _on = false;
    m.hal.detachInterrupt(pin);
    _times.clear();
    _edgeAt = null;
  }

  bool get running => _on;

  void _edge() {
    final level = m.hal.digitalRead(pin);
    if (level == _level) return;
    final now = m.hal.micros;
    _level = level;
    if (_edgeAt == null) {
      // The first fall starts a frame.
      if (!level) {
        gapBefore = now - lastFrameEnd;
        _edgeAt = now;
      }
      return;
    }
    if (_times.length < maxTimes) {
      _times.add(now - _edgeAt!);
    } else {
      overflow = true;
    }
    _edgeAt = now;
  }

  /// The mark and space times of a complete frame, or null while none is.
  /// Taking it clears the capture for the next frame.
  List<int>? take() {
    final at = _edgeAt;
    if (at == null || !_level) return null;
    final now = m.now;
    if (now - at < gapUs) return null;
    final out = List.of(_times);
    _times.clear();
    _edgeAt = null;
    lastFrameEnd = at;
    return out;
  }
}
