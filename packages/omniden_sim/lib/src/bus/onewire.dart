/// One-wire at transaction level: resets with their presence pulse, and
/// single bits written or read in time slots.
///
/// Chips drive one-wire by toggling a GPIO in software, so this bus watches
/// the wire's level and turns the controller's low pulses into resets and
/// bits for the devices: low for 300 us or more is a reset (the controller
/// holds it 480 us, give or take a microsecond of its loop), under 15 us a 1
/// (or a read slot), 15 to 120 us a 0. A device answers by pulling the wire
/// low itself: 120 us after a reset for presence, and for 30 us from the
/// start of a read slot to send a 0.
library;

import '../core/time.dart';
import '../electrical/network.dart';

/// A part on a one-wire bus, such as a DS18B20.
abstract class OneWireDevice {
  /// A reset pulse ended. Return true to answer with a presence pulse.
  bool oneWireReset();

  /// True when the device has a bit to send in the next slot.
  bool get oneWireSending;

  /// The bit the device sends in a read slot: 0 pulls the wire low.
  int oneWireReadBit();

  /// The controller wrote [bit].
  void oneWireWriteBit(int bit);
}

/// Bytes on top of bits, least significant bit first.
mixin OneWireBytes on OneWireDevice {
  int _inByte = 0, _inBits = 0;
  int _outByte = 0, _outBits = 0;
  final List<int> _outQueue = [];

  /// A whole byte arrived.
  void oneWireByte(int byte);

  /// Queues [bytes] to send in the coming read slots.
  void oneWireSend(List<int> bytes) => _outQueue.addAll(bytes);

  void oneWireClear() {
    _inBits = 0;
    _outBits = 0;
    _outQueue.clear();
  }

  @override
  bool get oneWireSending => _outBits > 0 || _outQueue.isNotEmpty;

  @override
  int oneWireReadBit() {
    if (_outBits == 0) {
      if (_outQueue.isEmpty) return 1;
      _outByte = _outQueue.removeAt(0);
      _outBits = 8;
    }
    final bit = _outByte & 1;
    _outByte >>= 1;
    _outBits--;
    return bit;
  }

  @override
  void oneWireWriteBit(int bit) {
    _inByte |= (bit & 1) << _inBits;
    if (++_inBits == 8) {
      final b = _inByte;
      _inByte = 0;
      _inBits = 0;
      oneWireByte(b);
    }
  }
}

class OneWireBus {
  /// The shortest low a device takes as a reset. Every write slot is
  /// under 120 us.
  static const resetNs = 300 * nsPerUs;

  /// Watches [net]. [pull] is the devices' shared open-drain output on it.
  OneWireBus(this.clock, this.net, this.pull) {
    net.listen(_onLevel);
  }

  final SimClock clock;
  final Net net;
  final Driver pull;
  final List<OneWireDevice> _devices = [];

  int? _fallAt;
  bool _self = false;
  bool _readSlot = false;

  /// Resets and bits seen, for tests and the logic view.
  final List<String> log = [];

  void attach(OneWireDevice device) => _devices.add(device);

  /// The devices on the bus, in the order they were attached.
  List<OneWireDevice> get devices => List.unmodifiable(_devices);

  void _hold(int ns) {
    _self = true;
    pull.set(0, 30, strong: false);
    _self = false;
    clock.after(ns, () {
      _self = true;
      pull.release();
      _self = false;
    });
  }

  void _onLevel(Net n) {
    if (_self) return;
    final level = n.level;
    if (level == false) {
      _fallAt = clock.now;
      // Every device with a bit to send drives the slot at once, and any
      // one sending 0 pulls the wire low: a wired AND, which is how the
      // search finds a bit where devices differ.
      final senders = _devices.where((d) => d.oneWireSending).toList();
      _readSlot = senders.isNotEmpty;
      if (senders.isNotEmpty) {
        var bit = 1;
        for (final d in senders) {
          bit &= d.oneWireReadBit();
        }
        log.add('read $bit');
        if (bit == 0) _hold(30 * nsPerUs);
      }
      return;
    }
    if (level != true || _fallAt == null) return;
    final low = clock.now - _fallAt!;
    _fallAt = null;
    if (low >= resetNs) {
      log.add('reset');
      var present = false;
      for (final d in _devices) {
        if (d.oneWireReset()) present = true;
      }
      if (present) {
        clock.after(30 * nsPerUs, () => _hold(120 * nsPerUs));
      }
      return;
    }
    if (_readSlot) {
      _readSlot = false;
      return;
    }
    final bit = low < 15 * nsPerUs ? 1 : 0;
    log.add('write $bit');
    for (final d in _devices) {
      d.oneWireWriteBit(bit);
    }
  }
}
