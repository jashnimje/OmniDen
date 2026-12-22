/// A serial port on pin edges: a transmitter that toggles a line bit by bit
/// on the simulated clock, and a receiver that samples a net in the middle
/// of each bit. Parts with a UART (the HC-05) use them, and so does
/// SoftwareSerial, which a chip runs on ordinary pins.
///
/// The frame is 8N1: a low start bit, eight data bits least significant
/// first, and a high stop bit. The line idles high.
library;

import '../core/time.dart';
import '../electrical/network.dart';

/// The time from the start of a frame to bit [bit] at [baud], rounded to
/// the nanosecond so long runs of bytes do not drift.
int _bitTime(int bit, int baud) => (bit * nsPerSecond / baud).round();

/// Sends bytes by driving a line high and low.
class PinUartTx {
  PinUartTx(this.clock, this.drive, {this.baud = 9600});

  final SimClock clock;

  /// Drives the line: true for high (idle, a 1), false for low.
  final void Function(bool high) drive;

  /// Bits a second. A change takes effect from the next byte.
  int baud;

  final List<int> _queue = [];
  bool _busy = false;

  /// Bytes waiting or on the line now.
  int get pending => _queue.length + (_busy ? 1 : 0);

  /// Queues [byte] and sends it once the bytes before it have gone.
  void write(int byte) {
    _queue.add(byte & 0xff);
    if (!_busy) _next();
  }

  void _next() {
    if (_queue.isEmpty) {
      _busy = false;
      return;
    }
    _busy = true;
    final byte = _queue.removeAt(0);
    final b = baud;
    final start = clock.now;
    drive(false);
    for (var i = 0; i < 8; i++) {
      final high = (byte >> i) & 1 == 1;
      clock.at(start + _bitTime(i + 1, b), () => drive(high));
    }
    clock.at(start + _bitTime(9, b), () => drive(true));
    clock.at(start + _bitTime(10, b), _next);
  }
}

/// Receives bytes by watching a net: a fall from idle is a start bit, and
/// each bit is read in its middle.
class PinUartRx {
  PinUartRx(this.clock, this.net, this.onByte, {this.baud = 9600}) {
    _last = net.level;
    net.listen(_onLevel);
  }

  final SimClock clock;
  final Net net;
  final void Function(int byte) onByte;

  /// Bits a second.
  int baud;

  bool? _last;
  bool _busy = false;
  bool _stopped = false;

  /// Frames whose stop bit was low, so the byte was dropped.
  int framingErrors = 0;

  /// Stops listening for good.
  void stop() => _stopped = true;

  void _onLevel(Net n) {
    final level = n.level;
    final was = _last;
    _last = level;
    if (_stopped || _busy || level != false || was != true) return;
    _busy = true;
    final b = baud;
    final start = clock.now;
    var value = 0;
    for (var i = 0; i < 8; i++) {
      final bit = i;
      clock.at(start + (_bitTime(2 * bit + 3, b) ~/ 2), () {
        if (net.level != false) value |= 1 << bit;
      });
    }
    clock.at(start + (_bitTime(19, b) ~/ 2), () {
      _busy = false;
      if (_stopped) return;
      if (net.level == false) {
        framingErrors++;
        return;
      }
      onByte(value);
    });
  }
}
