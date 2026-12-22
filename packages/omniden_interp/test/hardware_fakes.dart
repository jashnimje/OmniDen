import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';

/// A FakeHal with a one-wire bus on one pin: a pull-up, the board's
/// output, and DS18B20 sensors that answer each slot by its timing, as a
/// real sensor does. It checks the library's pin-level protocol, not just
/// its bytes.
class OneWireHal extends FakeHal {
  OneWireHal(this.busPin, this.sensors) {
    for (final s in sensors) {
      s.hal = this;
    }
  }

  final int busPin;
  final List<FakeDs18b20> sensors;

  bool _masterLow = false;
  int _fellAt = 0;
  bool _readSlot = false;

  /// Until when a sensor holds the line low.
  int _heldUntil = -1;

  /// Every reset, write and read the bus saw, for tests.
  final List<String> log = [];

  bool get _low => _masterLow || micros < _heldUntil;

  @override
  void pinMode(int pin, PinMode mode) {
    super.pinMode(pin, mode);
    if (pin == busPin) {
      _drive(mode == PinMode.output && !(outputs[pin] ?? false));
    }
  }

  @override
  void digitalWrite(int pin, bool high) {
    super.digitalWrite(pin, high);
    if (pin == busPin && modes[pin] == PinMode.output) _drive(!high);
  }

  @override
  bool digitalRead(int pin) => pin == busPin ? !_low : super.digitalRead(pin);

  void _drive(bool low) {
    if (low == _masterLow) return;
    _masterLow = low;
    if (low) {
      _fellAt = micros;
      _slotStart();
    } else {
      _released(micros - _fellAt);
    }
  }

  List<FakeDs18b20> get _live => [
    for (final s in sensors)
      if (s.awake) s,
  ];

  void _slotStart() {
    // A read slot: a sensor sending a 0 holds the line for 30 us.
    final senders = _live.where((s) => s.sending).toList();
    _readSlot = senders.isNotEmpty;
    if (senders.isEmpty) return;
    var bit = 1;
    for (final s in senders) {
      bit &= s.sendBit();
    }
    log.add('read $bit');
    if (bit == 0) _heldUntil = micros + 30;
  }

  void _released(int lowUs) {
    if (lowUs >= 480) {
      log.add('reset');
      var present = false;
      for (final s in sensors) {
        if (s.reset()) present = true;
      }
      if (present) {
        final from = micros + 30;
        at(from, () => _heldUntil = from + 120);
      }
      return;
    }
    if (_readSlot) {
      _readSlot = false;
      return;
    }
    final bit = lowUs < 15 ? 1 : 0;
    log.add('write $bit');
    for (final s in _live) {
      s.writeBit(bit);
    }
  }
}

/// A DS18B20 on [OneWireHal]: its ROM, the search, and the scratchpad.
class FakeDs18b20 {
  FakeDs18b20(this.serial, {this.celsius = 21.5, this.conversionUs = 750000});

  /// The six serial bytes; family 0x28 and the CRC are added.
  final List<int> serial;
  double celsius;
  int conversionUs;
  int resolutionByte = 0x7F;
  int high = 0x4B;
  int low = 0x46;
  OneWireHal? hal;

  late final List<int> rom = () {
    final r = [0x28, ...serial];
    return [...r, crc(r)];
  }();

  bool awake = true;
  int _in = 0, _inBits = 0;
  final List<int> _out = [];
  int _outBits = 0;
  int _outByte = 0;
  String _phase = 'rom';
  int _searchBit = 0;
  int _searchStep = 0;
  int _convertUntil = -1;
  final List<int> _writes = [];

  static int crc(List<int> bytes) {
    var c = 0;
    for (var b in bytes) {
      for (var i = 0; i < 8; i++) {
        final mix = (c ^ b) & 1;
        c >>= 1;
        if (mix != 0) c ^= 0x8C;
        b >>= 1;
      }
    }
    return c;
  }

  List<int> get scratchpad {
    final raw = (celsius * 16).round() & 0xFFFF;
    final pad = [
      raw & 0xFF,
      raw >> 8,
      high,
      low,
      resolutionByte,
      0xFF,
      0x0C,
      0x10,
    ];
    return [...pad, crc(pad)];
  }

  bool reset() {
    awake = true;
    _phase = 'rom';
    _in = 0;
    _inBits = 0;
    _out.clear();
    _outBits = 0;
    return true;
  }

  bool get _converting => hal != null && hal!.micros < _convertUntil;

  bool get sending =>
      _phase == 'search' && _searchStep < 2 ||
      _outBits > 0 ||
      _out.isNotEmpty ||
      _phase == 'converting' ||
      _phase == 'power';

  int sendBit() {
    if (_phase == 'search') {
      final bit = rom[_searchBit ~/ 8] >> (_searchBit % 8) & 1;
      final out = _searchStep == 0 ? bit : 1 - bit;
      _searchStep++;
      return out;
    }
    if (_phase == 'converting') return _converting ? 0 : 1;
    if (_phase == 'power') {
      _phase = 'done';
      return 1;
    }
    if (_outBits == 0) {
      _outByte = _out.removeAt(0);
      _outBits = 8;
    }
    final bit = _outByte & 1;
    _outByte >>= 1;
    _outBits--;
    return bit;
  }

  void writeBit(int bit) {
    if (_phase == 'search') {
      final mine = rom[_searchBit ~/ 8] >> (_searchBit % 8) & 1;
      if (bit != mine) awake = false;
      _searchBit++;
      _searchStep = 0;
      if (_searchBit == 64) _phase = 'done';
      return;
    }
    _in |= bit << _inBits;
    if (++_inBits < 8) return;
    final b = _in;
    _in = 0;
    _inBits = 0;
    _byte(b);
  }

  void _byte(int b) {
    switch (_phase) {
      case 'rom':
        switch (b) {
          case 0xF0:
            _phase = 'search';
            _searchBit = 0;
            _searchStep = 0;
          case 0xCC:
            _phase = 'fn';
          case 0x55:
            _phase = 'match';
            _writes.clear();
          default:
            _phase = 'done';
        }
      case 'match':
        _writes.add(b);
        if (_writes.length == 8) {
          final me = List.generate(
            8,
            (i) => _writes[i] == rom[i],
          ).every((x) => x);
          if (!me) awake = false;
          _phase = 'fn';
        }
      case 'fn':
        switch (b) {
          case 0x44:
            _convertUntil = hal!.micros + conversionUs;
            _phase = 'converting';
          case 0xBE:
            _out.addAll(scratchpad);
            _phase = 'done';
          case 0xB4:
            _phase = 'power';
          case 0x4E:
            _phase = 'scratch';
            _writes.clear();
          case 0x48:
            _phase = 'done';
          default:
            _phase = 'done';
        }
      case 'scratch':
        _writes.add(b);
        if (_writes.length == 3) {
          high = _writes[0];
          low = _writes[1];
          resolutionByte = _writes[2];
          _phase = 'done';
        }
    }
  }
}

/// An I2C device that records every transmission.
class RecordingI2c implements FakeI2cDevice {
  final List<List<int>> writes = [];

  @override
  bool write(List<int> bytes) {
    writes.add(List.of(bytes));
    return true;
  }

  @override
  List<int> read(int count) => List.filled(count, 0);
}

/// A BME280's registers with the datasheet's example calibration.
class FakeBme280 implements FakeI2cDevice {
  FakeBme280({this.chipId = 0x60});

  final int chipId;
  int _reg = 0;
  final List<List<int>> writes = [];
  final Map<int, int> regs = {};
  int adcT = 519888;
  int adcP = 415148;
  int adcH = 30000;

  /// The status register's measuring bit stays set for this many reads.
  int busyReads = 0;

  static const calibration = <int, int>{
    0x88: 27504,
    0x8A: 26435,
    0x8C: -1000,
    0x8E: 36477,
    0x90: -10685,
    0x92: 3024,
    0x94: 2855,
    0x96: 140,
    0x98: -7,
    0x9A: 15500,
    0x9C: -14600,
    0x9E: 6000,
  };

  int _byte(int r) {
    for (final e in calibration.entries) {
      if (r == e.key) return e.value & 0xFF;
      if (r == e.key + 1) return (e.value >> 8) & 0xFF;
    }
    switch (r) {
      case 0xD0:
        return chipId;
      case 0xF3:
        if (busyReads > 0) {
          busyReads--;
          return 0x08;
        }
        return 0;
      case 0xA1:
        return 75;
      case 0xE1:
        return 362 & 0xFF;
      case 0xE2:
        return 362 >> 8;
      case 0xE3:
        return 0;
      case 0xE4:
        return 309 >> 4;
      case 0xE5:
        return (309 & 0xF) | ((50 & 0xF) << 4);
      case 0xE6:
        return 50 >> 4;
      case 0xE7:
        return 30;
      case 0xF7:
        return adcP >> 12 & 0xFF;
      case 0xF8:
        return adcP >> 4 & 0xFF;
      case 0xF9:
        return (adcP & 0xF) << 4;
      case 0xFA:
        return adcT >> 12 & 0xFF;
      case 0xFB:
        return adcT >> 4 & 0xFF;
      case 0xFC:
        return (adcT & 0xF) << 4;
      case 0xFD:
        return adcH >> 8;
      case 0xFE:
        return adcH & 0xFF;
    }
    return regs[r] ?? 0;
  }

  @override
  bool write(List<int> bytes) {
    writes.add(List.of(bytes));
    if (bytes.isEmpty) return true;
    _reg = bytes[0];
    if (bytes.length > 1) regs[bytes[0]] = bytes[1];
    return true;
  }

  @override
  List<int> read(int count) => [
    for (var k = 0; k < count; k++) _byte(_reg + k),
  ];
}
