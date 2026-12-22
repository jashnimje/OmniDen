/// A strip of WS2812 addressable LEDs.
library;

import '../core/problems.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// A WS2812 (WS2812B) strip on one data line. Each LED takes the first
/// three bytes it hears, green, red and blue, and passes the rest along;
/// a low of 50 us or more ends the frame and every LED shows its colour.
///
/// The compiled program sends the bits itself, 800 thousand a second: a
/// high of about 0.8 us is a 1 and about 0.4 us a 0. The interpreter hands
/// over the bytes whole through [receive].
///
/// Each colour of each LED draws up to about 20 mA from VIN at full
/// brightness, plus about 1 mA for the LED's own chip.
class LedStripModel extends PartModel {
  LedStripModel(super.spec, super.kind);

  late final Load load;
  late final List<int> grb = List.filled(count * 3, 0);
  final List<int> _incoming = [];
  int _bits = 0, _bitCount = 0;
  int? _riseAt;
  int _lastFall = 0;
  SimEvent? _latchCheck;
  bool _levelWas = false;

  /// Frames shown so far.
  int frames = 0;

  /// Below this high time a bit is a 0, above it a 1, in nanoseconds.
  static const oneAboveNs = 600;

  /// A low this long latches the frame.
  static const latchNs = 50 * nsPerUs;

  /// The WS2812B datasheet's bit timing at 800 kHz: each bit is 1.25 us,
  /// high for 0.4 us for a 0 and 0.8 us for a 1, then low for the rest.
  static const bitNs = 1250;
  static const zeroHighNs = 400;
  static const oneHighNs = 800;

  int get count => (prop('count') as num).toInt();

  @override
  void addElements() {
    load = element(Load(id, net('vcc'), net('gnd'), _ohmsFor(0)));
  }

  double _ohmsFor(double amps) => 5 / (amps + count * 0.001);

  @override
  void start() {
    _levelWas = net('din').level == true;
    net('din').listen(_onData);
    final vin = net('vcc');
    if (ctx.board.is3v3 && vin.isRail && vin.railVolts >= 4.5) {
      raise(
        Problem(
          code: 'level_shift',
          severity: Severity.warning,
          message:
              '$displayName runs at ${formatVolts(vin.railVolts)} but the ${ctx.board.name} sends its data at 3.3 V, below the 3.5 V it needs to read a high.',
          physics: 'The strip reads a high only above 70 % of its supply; a 3.3 V signal into a 5 V strip often works but flickers. A level shifter, or the strip on 3.3 V for a few LEDs, fixes it.',
          lesson: 'logic-levels',
          where: [id],
        ),
      );
    }
  }

  void _onData(Net n) {
    final level = n.level == true;
    if (level == _levelWas) return;
    _levelWas = level;
    final now = ctx.clock.now;
    if (level) {
      if (_riseAt != null && now - _lastFall >= latchNs) _latch();
      _riseAt = now;
      return;
    }
    final rise = _riseAt;
    if (rise == null) return;
    _lastFall = now;
    _bits = (_bits << 1) | (now - rise > oneAboveNs ? 1 : 0);
    if (++_bitCount == 8) {
      _incoming.add(_bits & 0xff);
      _bits = 0;
      _bitCount = 0;
    }
    _latchCheck ??= ctx.clock.at(now + latchNs, _checkLatch);
  }

  void _checkLatch() {
    _latchCheck = null;
    final now = ctx.clock.now;
    // While the line is high a frame is still coming: its next fall
    // schedules a new check.
    if (_levelWas) return;
    if (now - _lastFall < latchNs) {
      _latchCheck = ctx.clock.at(_lastFall + latchNs, _checkLatch);
      return;
    }
    _latch();
  }

  /// Told of each frame the strip decodes from the bits on its data line,
  /// for the runner's record of frames.
  void Function(List<int> bytes)? onFrame;

  void _latch() {
    if (_incoming.isEmpty) return;
    onFrame?.call(List.unmodifiable(_incoming));
    receive(_incoming);
    _incoming.clear();
    _bits = 0;
    _bitCount = 0;
  }

  /// A whole frame of colour bytes in wire order, green, red, blue for
  /// each LED from the first.
  void receive(List<int> bytes) {
    if (!powered) return;
    for (var i = 0; i < grb.length && i < bytes.length; i++) {
      grb[i] = bytes[i] & 0xff;
    }
    frames++;
    final sum = grb.fold(0, (a, b) => a + b);
    load.ohms = _ohmsFor(sum / 255 * 0.020);
    changed();
  }

  /// The colour of LED [i] as `#rrggbb`.
  String color(int i) {
    String h(int v) => v.toRadixString(16).padLeft(2, '0');
    return '#${h(grb[i * 3 + 1])}${h(grb[i * 3])}${h(grb[i * 3 + 2])}';
  }

  @override
  Map<String, Object?> get state => {
    'count': count,
    'colors': [for (var i = 0; i < count; i++) color(i)],
    'frames': frames,
    'current_ma': load.current * 1000,
    'powered': powered,
  };
}
