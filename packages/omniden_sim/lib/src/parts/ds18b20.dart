/// The DS18B20 one-wire temperature sensor.
library;

import '../bus/onewire.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// The one-wire bus on each net, so several sensors on one wire share it.
final Expando<Map<Net, OneWireBus>> _buses = Expando();

/// The one-wire bus on [net], made on first use with [pull] as the
/// devices' shared open-drain output.
OneWireBus oneWireBusOn(Network network, Net net, SimClock clock, Driver pull) {
  final byNet = _buses[network] ??= {};
  return byNet.putIfAbsent(net, () => OneWireBus(clock, net, pull));
}

/// The Dallas one-wire CRC-8: x^8 + x^5 + x^4 + 1, bits in least
/// significant first.
int crc8(List<int> bytes) {
  var crc = 0;
  for (final b in bytes) {
    var v = b;
    for (var i = 0; i < 8; i++) {
      final mix = (crc ^ v) & 1;
      crc >>= 1;
      if (mix != 0) crc ^= 0x8c;
      v >>= 1;
    }
  }
  return crc;
}

/// A DS18B20 on a one-wire bus. It answers the ROM commands (read, match,
/// skip, search and alarm search), and the function commands: convert,
/// read and write the scratchpad, copy it to its EEPROM, recall it, and
/// read the power supply. A conversion takes 93.75 ms at 9 bits to 750 ms
/// at 12, and until the first one the temperature reads its power-on 85 C.
class Ds18b20Model extends PartModel {
  Ds18b20Model(super.spec, super.kind);

  late final Driver _pull;
  late final Ds18b20Chip chip = Ds18b20Chip(this);
  late double _temperature = number('temperature');
  OneWireBus? bus;

  @override
  void addElements() {
    // About 1 mA while it converts, 750 uA averaged: 5 V over 6.8 kOhm.
    element(Resistor(id, net('vcc'), net('gnd'), 6800));
    if (prop('pullup') == true) {
      element(Resistor(id, net('dq'), net('vcc'), 4700));
    }
    _pull = driver('dq');
  }

  @override
  void start() {
    bus = oneWireBusOn(ctx.network, net('dq'), ctx.clock, _pull)..attach(chip);
    chip.resolutionBits = (prop('resolution') as num).toInt();
  }

  /// Powered from VDD, or by the data line when VDD is tied to GND.
  bool get parasite => net('vcc').isRail && net('vcc').railVolts == 0;

  bool get alive => parasite ? net('dq').level == true : powered;

  double get temperature => _temperature;

  set temperature(double v) {
    _temperature = v.clamp(-55.0, 125.0);
    changed();
  }

  /// The 64-bit ROM: family 0x28, a serial number from the part id, and
  /// the CRC.
  late final List<int> rom = () {
    var h = 0x1d2c3b;
    for (final c in id.codeUnits) {
      h = (h * 131 + c) & 0xffffffffffff;
    }
    final bytes = [0x28, for (var i = 0; i < 6; i++) (h >> (8 * i)) & 0xff];
    return [...bytes, crc8(bytes)];
  }();

  /// The ROM as the library prints it, most significant byte last.
  String get address =>
      rom.map((b) => b.toRadixString(16).padLeft(2, '0')).join(':');

  @override
  void control(String name, Object? value) {
    if (name != 'temperature' || value is! num) {
      return super.control(name, value);
    }
    temperature = value.toDouble();
  }

  @override
  Map<String, Object?> get controlValues => {'temperature': _temperature};

  @override
  Map<String, Object?> get state => {
    'temperature': _temperature,
    'reading': chip.reading,
    'resolution': chip.resolutionBits,
    'conversions': chip.conversions,
    'address': address,
    'powered': alive,
  };
}

enum _Mode { rom, match, function, writeScratch, search, done, deselected }

/// The sensor's side of the one-wire protocol, on the bus.
class Ds18b20Chip extends OneWireDevice with OneWireBytes {
  Ds18b20Chip(this.part);

  final Ds18b20Model part;

  _Mode _mode = _Mode.deselected;
  int th = 0x4b, tl = 0x46;
  int config = 0x7f;
  int _eepromTh = 0x4b, _eepromTl = 0x46, _eepromConfig = 0x7f;

  /// The temperature register, in sixteenths of a degree.
  int raw = 85 * 16;
  int conversions = 0;
  bool _converting = false;

  /// What every read slot gives once a command needs no more bytes: the
  /// conversion's busy bit, or the power supply bit. Null when the slots
  /// are the byte queue's.
  int Function()? _statusBit;

  final List<int> _matched = [];
  final List<int> _written = [];
  int _searchBit = 0;
  int _searchPhase = 0;
  bool _alarmSearch = false;

  int get resolutionBits => ((config >> 5) & 3) + 9;
  set resolutionBits(int bits) {
    config = (((bits.clamp(9, 12) - 9) << 5) | 0x1f) & 0xff;
    _eepromConfig = config;
  }

  double get reading => raw.toSigned(16) / 16;

  int get _convertNs => switch (resolutionBits) {
    9 => 93750 * nsPerUs,
    10 => 187500 * nsPerUs,
    11 => 375 * nsPerMs,
    _ => 750 * nsPerMs,
  };

  bool get _alarm {
    final t = reading;
    return t >= th.toSigned(8) || t <= tl.toSigned(8);
  }

  int _bit(int i) => (part.rom[i >> 3] >> (i & 7)) & 1;

  @override
  bool oneWireReset() {
    oneWireClear();
    _statusBit = null;
    _matched.clear();
    _written.clear();
    if (!part.alive) {
      _mode = _Mode.deselected;
      return false;
    }
    _mode = _Mode.rom;
    return true;
  }

  @override
  bool get oneWireSending {
    if (_mode == _Mode.search) return _searchPhase < 2;
    if (_statusBit != null) return true;
    return super.oneWireSending;
  }

  @override
  int oneWireReadBit() {
    if (_mode == _Mode.search) {
      final b = _bit(_searchBit);
      final out = _searchPhase == 0 ? b : 1 - b;
      _searchPhase++;
      return out;
    }
    final status = _statusBit;
    if (status != null && !super.oneWireSending) return status();
    return super.oneWireReadBit();
  }

  @override
  void oneWireWriteBit(int bit) {
    if (_mode == _Mode.search) {
      if (_searchPhase < 2) return;
      if (bit != _bit(_searchBit)) {
        _mode = _Mode.deselected;
        return;
      }
      _searchPhase = 0;
      if (++_searchBit == 64) _mode = _Mode.function;
      return;
    }
    if (_mode == _Mode.done || _mode == _Mode.deselected) return;
    super.oneWireWriteBit(bit);
  }

  @override
  void oneWireByte(int byte) {
    switch (_mode) {
      case _Mode.rom:
        _romCommand(byte);
      case _Mode.match:
        _matched.add(byte);
        if (_matched.length < 8) return;
        var same = true;
        for (var i = 0; i < 8; i++) {
          if (_matched[i] != part.rom[i]) same = false;
        }
        _mode = same ? _Mode.function : _Mode.deselected;
      case _Mode.function:
        _functionCommand(byte);
      case _Mode.writeScratch:
        _written.add(byte);
        if (_written.length == 3) {
          th = _written[0];
          tl = _written[1];
          config = (_written[2] & 0x60) | 0x1f;
          _mode = _Mode.done;
          part.changed();
        }
      case _Mode.search || _Mode.done || _Mode.deselected:
        break;
    }
  }

  void _romCommand(int byte) {
    switch (byte) {
      case 0x33:
        oneWireSend(part.rom);
        _mode = _Mode.function;
      case 0x55:
        _mode = _Mode.match;
      case 0xcc:
        _mode = _Mode.function;
      case 0xf0 || 0xec:
        _alarmSearch = byte == 0xec;
        if (_alarmSearch && !_alarm) {
          _mode = _Mode.deselected;
          return;
        }
        _mode = _Mode.search;
        _searchBit = 0;
        _searchPhase = 0;
      default:
        _mode = _Mode.deselected;
    }
  }

  void _functionCommand(int byte) {
    switch (byte) {
      case 0x44:
        _convert();
        _mode = _Mode.done;
      case 0xbe:
        final pad = [
          raw & 0xff,
          (raw >> 8) & 0xff,
          th,
          tl,
          config,
          0xff,
          0x0c,
          0x10,
        ];
        oneWireSend([...pad, crc8(pad)]);
        _mode = _Mode.done;
      case 0x4e:
        _written.clear();
        _mode = _Mode.writeScratch;
      case 0x48:
        _eepromTh = th;
        _eepromTl = tl;
        _eepromConfig = config;
        _mode = _Mode.done;
      case 0xb8:
        th = _eepromTh;
        tl = _eepromTl;
        config = _eepromConfig;
        _statusBit = () => 1;
        _mode = _Mode.done;
      case 0xb4:
        final bit = part.parasite ? 0 : 1;
        _statusBit = () => bit;
        _mode = _Mode.done;
      default:
        _mode = _Mode.deselected;
    }
  }

  void _convert() {
    _converting = true;
    _statusBit = () => _converting ? 0 : 1;
    part.ctx.clock.after(_convertNs, () {
      _converting = false;
      final sixteenths = (part.temperature * 16).round();
      // Lower resolutions leave their low bits undefined; the sensor reads
      // them as 0.
      final drop = 12 - resolutionBits;
      raw = ((sixteenths >> drop) << drop) & 0xffff;
      conversions++;
      part.changed();
    });
  }
}
