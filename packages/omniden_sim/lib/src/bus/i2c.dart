/// I2C at transaction level: start, address, bytes with their acks, stop.
///
/// The chip side (the AVR's TWI, later the RP2040's I2C block) calls the bus
/// one step at a time; a part listens at its 7-bit address.
library;

/// A part on an I2C bus.
abstract class I2cDevice {
  /// The 7-bit address it answers.
  int get i2cAddress;

  /// A start (or repeated start) addressed to this device. Returns the ack.
  bool i2cStart(bool read) => true;

  /// A byte written by the controller. Returns the ack.
  bool i2cWrite(int byte);

  /// A byte the controller reads. [ack] says whether the controller will
  /// ack it, that is, read another.
  int i2cRead(bool ack);

  void i2cStop() {}
}

/// One transfer seen on the bus, for the logic view and tests.
class I2cTransfer {
  I2cTransfer(this.time, this.address, this.read);

  final int time;
  final int address;
  final bool read;
  final List<int> bytes = [];
  bool acked = false;

  @override
  String toString() =>
      '${read ? 'R' : 'W'} 0x${address.toRadixString(16)}${acked ? '' : ' NACK'} '
      '[${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}]';
}

class I2cBus {
  I2cBus({this.now});

  /// The current time, for the [log].
  final int Function()? now;

  final Map<int, I2cDevice> _devices = {};
  I2cDevice? _active;

  /// The last transfers, newest last, at most [logLimit].
  final List<I2cTransfer> log = [];
  int logLimit = 256;

  /// Adds [device]. Two devices at one address is a wiring mistake the
  /// checks report, so the second one is refused here.
  bool attach(I2cDevice device) {
    if (_devices.containsKey(device.i2cAddress)) return false;
    _devices[device.i2cAddress] = device;
    return true;
  }

  Iterable<I2cDevice> get devices => _devices.values;

  /// The address byte after a start: returns the device's ack. Nobody at the
  /// address is a nack, as on a real bus.
  bool start(int address, {required bool read}) {
    _active = _devices[address];
    final ack = _active?.i2cStart(read) ?? false;
    final t = I2cTransfer(now?.call() ?? 0, address, read)..acked = ack;
    log.add(t);
    if (log.length > logLimit) log.removeAt(0);
    if (!ack) _active = null;
    return ack;
  }

  bool write(int byte) {
    final d = _active;
    if (d == null) return false;
    log.last.bytes.add(byte & 0xff);
    return d.i2cWrite(byte & 0xff);
  }

  int read({required bool ack}) {
    final d = _active;
    if (d == null) return 0xff;
    final b = d.i2cRead(ack) & 0xff;
    log.last.bytes.add(b);
    return b;
  }

  void stop() {
    _active?.i2cStop();
    _active = null;
  }
}
