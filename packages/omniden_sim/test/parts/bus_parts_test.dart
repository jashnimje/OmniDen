/// The DS18B20, the BME280 and the SSD1306 driven at their protocol: the
/// one-wire slots with the timing the OneWire library uses, the I2C
/// register map with the datasheet's compensation, and the display
/// controller's command stream.
library;

import 'package:omniden_interp/omniden_interp.dart' show gfxFont5x7;
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

Simulation sim(String parts, String nets, {String board = 'uno'}) =>
    Simulation.load('format: 1\nboard: $board\nparts:\n$parts\nnets:\n$nets');

/// A one-wire controller on [gpio] with the OneWire library's slot timing.
class Master {
  Master(this.s, int gpio) : pin = s.wiring.pins[gpio]! {
    pin.setDrive(Drive.floating);
  }

  final Simulation s;
  final BoardPin pin;

  void _us(int us) => s.runFor(Duration(microseconds: us));

  bool reset() {
    pin.setDrive(Drive.low);
    _us(480);
    pin.setDrive(Drive.floating);
    _us(70);
    final present = pin.level == false;
    _us(410);
    return present;
  }

  void writeBit(int b) {
    pin.setDrive(Drive.low);
    _us(b == 1 ? 10 : 65);
    pin.setDrive(Drive.floating);
    _us(b == 1 ? 55 : 5);
  }

  int readBit() {
    pin.setDrive(Drive.low);
    _us(3);
    pin.setDrive(Drive.floating);
    _us(10);
    final b = pin.level == true ? 1 : 0;
    _us(53);
    return b;
  }

  void write(int byte) {
    for (var i = 0; i < 8; i++) {
      writeBit((byte >> i) & 1);
    }
  }

  int read() {
    var v = 0;
    for (var i = 0; i < 8; i++) {
      v |= readBit() << i;
    }
    return v;
  }

  List<int> readN(int n) => [for (var i = 0; i < n; i++) read()];
}

const _oneSensor = '''
  - [board.D4, t.dq, r.a]
  - [r.b, t.vcc, board.5V]
  - [t.gnd, board.GND]
''';
const _resistor = '  - {id: r, kind: resistor, props: {ohms: 4700}}\n';

void main() {
  group('DS18B20', () {
    test('presence, READ ROM with its CRC, and the power-on 85 C', () {
      final s = sim('  - {id: t, kind: ds18b20}\n$_resistor', _oneSensor);
      final m = Master(s, 4);
      final t = s.part<Ds18b20Model>('t');
      expect(m.reset(), isTrue);
      m.write(0x33);
      final rom = m.readN(8);
      expect(rom, t.rom);
      expect(rom.first, 0x28);
      expect(crc8(rom.sublist(0, 7)), rom[7]);
      expect(crc8([...rom.sublist(0, 7), rom[7]]), 0);
      expect(m.reset(), isTrue);
      m.write(0xcc);
      m.write(0xbe);
      final pad = m.readN(9);
      expect(pad.sublist(0, 2), [0x50, 0x05]);
      expect(crc8(pad.sublist(0, 8)), pad[8]);
      expect(t.state['address'], startsWith('28:'));
    });

    test('convert at 9 bits: busy for 93.75 ms, then the reading', () {
      final s = sim(
        '  - {id: t, kind: ds18b20, props: {temperature: 25.0625}}\n$_resistor',
        _oneSensor,
      );
      final m = Master(s, 4);
      // WRITE SCRATCHPAD: TH 30, TL 10, 9-bit resolution.
      m.reset();
      m.write(0xcc);
      m.write(0x4e);
      m.write(30);
      m.write(10);
      m.write(0x1f);
      expect(s.partState('t')['resolution'], 9);
      m.reset();
      m.write(0xcc);
      m.write(0x44);
      final start = s.clock.now;
      while (m.readBit() == 0) {}
      final took = (s.clock.now - start) / nsPerMs;
      expect(took, closeTo(93.75, 0.2));
      m.reset();
      m.write(0xcc);
      m.write(0xbe);
      final pad = m.readN(9);
      // 25.0625 C is 401 sixteenths; 9 bits keeps halves: 25.0 C, 400.
      expect(pad[0] | pad[1] << 8, 400);
      expect(pad.sublist(2, 5), [30, 10, 0x1f]);
      expect(s.partState('t')['reading'], 25.0);
      expect(s.partState('t')['conversions'], 1);
    });

    test('copy to EEPROM and recall it, and the alarm search', () {
      final s = sim(
        '  - {id: t, kind: ds18b20, props: {temperature: 40}}\n$_resistor',
        _oneSensor,
      );
      final m = Master(s, 4);
      final chip = s.part<Ds18b20Model>('t').chip;
      m.reset();
      m.write(0xcc);
      m.write(0x4e);
      m.write(35);
      m.write(0);
      m.write(0x7f);
      m.reset();
      m.write(0xcc);
      m.write(0x48);
      m.reset();
      m.write(0xcc);
      m.write(0x4e);
      m.write(99);
      m.write(1);
      m.write(0x7f);
      m.reset();
      m.write(0xcc);
      m.write(0xb8);
      expect(m.readBit(), 1);
      expect((chip.th, chip.tl), (35, 0));
      // Before a conversion it reads 85 C, over TH, so it is in alarm.
      m.reset();
      m.write(0xec);
      expect([m.readBit(), m.readBit()], [0, 1]);
      // Out of alarm, it keeps quiet in an alarm search.
      m.reset();
      m.write(0xcc);
      m.write(0x4e);
      m.write(125);
      m.write(0xc9);
      m.write(0x7f);
      m.reset();
      m.write(0xcc);
      m.write(0x44);
      s.runFor(const Duration(milliseconds: 800));
      m.reset();
      m.write(0xec);
      expect([m.readBit(), m.readBit()], [1, 1]);
    });

    test('a ROM search walks its 64 bits', () {
      final s = sim('  - {id: t, kind: ds18b20}\n$_resistor', _oneSensor);
      final m = Master(s, 4);
      final rom = s.part<Ds18b20Model>('t').rom;
      m.reset();
      m.write(0xf0);
      final found = List.filled(8, 0);
      for (var i = 0; i < 64; i++) {
        final b = m.readBit(), c = m.readBit();
        expect(b, isNot(c));
        found[i >> 3] |= b << (i & 7);
        m.writeBit(b);
      }
      expect(found, rom);
      // Then it takes a function command, as after MATCH ROM.
      m.write(0xb4);
      expect(m.readBit(), 1);
    });

    test('MATCH ROM: the right address answers, a wrong one is silent', () {
      final s = sim('  - {id: t, kind: ds18b20}\n$_resistor', _oneSensor);
      final m = Master(s, 4);
      final rom = s.part<Ds18b20Model>('t').rom;
      m.reset();
      m.write(0x55);
      rom.forEach(m.write);
      m.write(0xbe);
      expect(m.read(), 0x50);
      m.reset();
      m.write(0x55);
      [...rom.take(7), rom[7] ^ 1].forEach(m.write);
      m.write(0xbe);
      expect(m.read(), 0xff);
      // An unknown ROM or function command is silent too.
      m.reset();
      m.write(0x99);
      expect(m.read(), 0xff);
      m.reset();
      m.write(0xcc);
      m.write(0x99);
      expect(m.read(), 0xff);
    });

    test('parasite power reads 0, an unpowered sensor gives no presence', () {
      final s = sim(
        '  - {id: t, kind: ds18b20}\n$_resistor',
        '  - [board.D4, t.dq, r.a]\n  - [r.b, board.5V]\n'
            '  - [t.gnd, t.vcc, board.GND]\n',
      );
      final m = Master(s, 4);
      expect(s.part<Ds18b20Model>('t').parasite, isTrue);
      expect(m.reset(), isTrue);
      m.write(0xcc);
      m.write(0xb4);
      expect(m.readBit(), 0);
      final off = sim(
        '  - {id: t, kind: ds18b20, props: {pullup: true}}\n',
        '  - [board.D4, t.dq]\n',
      );
      off.wiring.pins[4]!.setDrive(Drive.pullUp);
      expect(Master(off, 4).reset(), isFalse);
      expect(off.partState('t')['powered'], isFalse);
    });

    test('the temperature control and its range', () {
      final s = sim('  - {id: t, kind: ds18b20}\n$_resistor', _oneSensor);
      s.control('t', 'temperature', 200);
      expect(s.part<Ds18b20Model>('t').temperature, 125);
      expect(s.part<Ds18b20Model>('t').controlValues, {'temperature': 125.0});
      expect(() => s.control('t', 'temperature', 'hot'), throwsArgumentError);
    });

    test('negative temperatures in two\'s complement', () {
      final s = sim(
        '  - {id: t, kind: ds18b20, props: {temperature: -10.125}}\n$_resistor',
        _oneSensor,
      );
      final m = Master(s, 4);
      m.reset();
      m.write(0xcc);
      m.write(0x44);
      s.runFor(const Duration(milliseconds: 760));
      m.reset();
      m.write(0xcc);
      m.write(0xbe);
      final pad = m.readN(2);
      expect((pad[0] | pad[1] << 8).toSigned(16), -162);
    });
  });

  group('BME280', () {
    Simulation bme({String props = ''}) => sim(
      '  - {id: b, kind: bme280$props}\n',
      '  - [board.5V, b.vcc]\n  - [board.GND, b.gnd]\n'
          '  - [board.A4, b.sda]\n  - [board.A5, b.scl]\n',
    );

    List<int> read(Simulation s, int reg, int n) {
      final bus = s.wiring.i2c;
      expect(bus.start(0x76, read: false), isTrue);
      bus.write(reg);
      bus.stop();
      bus.start(0x76, read: true);
      final out = [for (var i = 0; i < n; i++) bus.read(ack: i < n - 1)];
      bus.stop();
      return out;
    }

    void write(Simulation s, Map<int, int> regs) {
      final bus = s.wiring.i2c..start(0x76, read: false);
      for (final MapEntry(key: r, value: v) in regs.entries) {
        bus
          ..write(r)
          ..write(v);
      }
      bus.stop();
    }

    // The datasheet's integer compensation, written out again here so the
    // test does not lean on the part's own copy.
    int s16(int lo, int hi) => ((hi << 8) | lo).toSigned(16);
    int u16(int lo, int hi) => (hi << 8) | lo;

    test('chip id, calibration, and readings the datasheet sums agree on', () {
      final s = bme(
        props: ', props: {temperature: -3.7, humidity: 72.25, pressure: 87650}',
      );
      expect(read(s, 0xd0, 1), [0x60]);
      final cal = read(s, 0x88, 26);
      final h = read(s, 0xe1, 7);
      final t1 = u16(cal[0], cal[1]), t2 = s16(cal[2], cal[3]);
      final t3 = s16(cal[4], cal[5]);
      final p = [
        u16(cal[6], cal[7]),
        for (var i = 8; i < 24; i += 2) s16(cal[i], cal[i + 1]),
      ];
      final h1 = cal[25], h2 = s16(h[0], h[1]), h3 = h[2];
      final h4 = (h[3].toSigned(8) << 4) | (h[4] & 0xf);
      final h5 = (h[5].toSigned(8) << 4) | (h[4] >> 4);
      final h6 = h[6].toSigned(8);
      // Normal mode, oversampling x1 on all three, as the library sets.
      write(s, {0xf2: 0x01, 0xf5: 0x00, 0xf4: 0x27});
      final d = read(s, 0xf7, 8);
      final adcP = (d[0] << 12) | (d[1] << 4) | (d[2] >> 4);
      final adcT = (d[3] << 12) | (d[4] << 4) | (d[5] >> 4);
      final adcH = (d[6] << 8) | d[7];
      final v1 = ((adcT ~/ 8) - t1 * 2) * t2 ~/ 2048;
      final dt = (adcT ~/ 16) - t1;
      final tFine = v1 + (dt * dt ~/ 4096) * t3 ~/ 16384;
      expect(((tFine * 5 + 128) ~/ 256) / 100, closeTo(-3.7, 0.011));
      var a = tFine - 128000;
      var b = a * a * p[5] + (a * p[4]) * 131072 + p[3] * 34359738368;
      a = ((a * a * p[2]) ~/ 256) + (a * p[1] * 4096);
      a = (140737488355328 + a) * p[0] ~/ 8589934592;
      var q = 1048576 - adcP;
      q = ((q * 2147483648) - b) * 3125 ~/ a;
      a = p[8] * (q ~/ 8192) * (q ~/ 8192) ~/ 33554432;
      b = p[7] * q ~/ 524288;
      final pa = (((q + a + b) ~/ 256) + p[6] * 16) / 256;
      expect(pa, closeTo(87650, 1));
      final x1 = tFine - 76800;
      var x5 = ((adcH * 16384 - h4 * 1048576 - h5 * x1) + 16384) ~/ 32768;
      final x2 = x1 * h6 ~/ 1024, x3 = x1 * h3 ~/ 2048;
      final x4 = (x2 * (x3 + 32768) ~/ 1024) + 2097152;
      final x = x5 * ((x4 * h2 + 8192) ~/ 16384);
      x5 = x - (((x ~/ 32768) * (x ~/ 32768) ~/ 128) * h1 ~/ 16);
      expect((x5.clamp(0, 419430400) ~/ 4096) / 1024, closeTo(72.25, 0.01));
      expect(s.partState('b')['mode'], 'normal');
    });

    test('sleep holds nothing, forced measures once, a channel can be off', () {
      final s = bme();
      expect(read(s, 0xfa, 3), [0x80, 0, 0]);
      // Forced, with humidity left off.
      write(s, {0xf2: 0x00, 0xf4: 0x25});
      expect(s.partState('b')['mode'], 'sleep');
      expect(read(s, 0xf4, 1), [0x24]);
      expect(read(s, 0xfa, 3), isNot([0x80, 0, 0]));
      expect(read(s, 0xfd, 2), [0x80, 0x00]);
      expect(read(s, 0xf3, 1), [0]);
      expect(s.part<Bme280Model>('b').measurements, 1);
      // Soft reset clears the settings.
      write(s, {0xf4: 0x27, 0xf5: 0xa0});
      expect(read(s, 0xf5, 1), [0xa0]);
      write(s, {0xe0: 0xb6});
      expect(read(s, 0xf4, 2), [0, 0]);
      expect(read(s, 0xe0, 1), [0]);
      expect(read(s, 0x00, 1), [0]);
    });

    test('controls clamp to the sensor range; unpowered it does not ack', () {
      final s = bme();
      s.control('b', 'pressure', 1);
      s.control('b', 'humidity', 120);
      s.control('b', 'temperature', 99);
      expect(s.part<Bme280Model>('b').controlValues, {
        'temperature': 85.0,
        'humidity': 100.0,
        'pressure': 30000.0,
      });
      expect(() => s.control('b', 'wind', 3), throwsArgumentError);
      final b = s.part<Bme280Model>('b');
      expect((b.temperature, b.humidity, b.pressure), (85.0, 100.0, 30000.0));
      final off = sim(
        '  - {id: b, kind: bme280}\n',
        '  - [board.A4, b.sda]\n  - [board.A5, b.scl]\n',
      );
      expect(off.wiring.i2c.start(0x76, read: false), isFalse);
      expect(off.part<Bme280Model>('b').i2cWrite(0xd0), isFalse);
    });
  });

  group('SSD1306', () {
    Simulation oled({String props = ''}) => sim(
      '  - {id: o, kind: ssd1306$props}\n',
      '  - [board.5V, o.vcc]\n  - [board.GND, o.gnd]\n'
          '  - [board.A4, o.sda]\n  - [board.A5, o.scl]\n',
    );

    void send(Simulation s, int control, List<int> bytes) {
      final bus = s.wiring.i2c;
      expect(bus.start(0x3c, read: false), isTrue);
      bus.write(control);
      bytes.forEach(bus.write);
      bus.stop();
    }

    test('off until 0xAF, and the RAM shown turned until A1 and C8', () {
      final s = oled();
      final o = s.part<Ssd1306Model>('o');
      send(s, 0x40, [0x01]);
      expect(o.pixel(127, 63), isFalse);
      send(s, 0x00, [0xaf]);
      // Reset remap: column 0 and row 0 of RAM show at the far corner.
      expect(o.pixel(127, 63), isTrue);
      send(s, 0x00, [0xa1, 0xc8]);
      expect(o.pixel(0, 0), isTrue);
      expect(o.litPixels, 1);
      send(s, 0x00, [0xa7]);
      expect(o.pixel(0, 0), isFalse);
      expect(o.litPixels, 128 * 64 - 1);
      send(s, 0x00, [0xa6, 0xa5]);
      expect(o.litPixels, 128 * 64);
      send(s, 0x00, [0xa4, 0x81, 0x40, 0x8d, 0x14, 0xae]);
      expect(o.contrast, 0x40);
      expect(o.chargePump, isTrue);
      expect(o.litPixels, 0);
      expect(o.state['on'], isFalse);
      expect(o.i2cRead(false), 0x40);
    });

    test('vertical and page addressing, and single-byte control', () {
      final s = oled();
      final o = s.part<Ssd1306Model>('o');
      send(s, 0x00, [0xaf, 0xa1, 0xc8, 0x20, 0x01, 0x21, 10, 11, 0x22, 0, 1]);
      send(s, 0x40, [1, 2, 3, 4, 5]);
      expect(o.ram[1 * 128 + 10], 2);
      expect(o.ram[0 * 128 + 11], 3);
      expect(o.ram[1 * 128 + 11], 4);
      // The fifth byte wraps back to the window's start.
      expect(o.ram[0 * 128 + 10], 5);
      expect(o.dataBytes, 5);
      // Page mode, page 3, column 0x25, sent as single-byte commands.
      send(s, 0x80, [0x20]);
      send(s, 0x80, [0x02]);
      send(s, 0x80, [0xb3]);
      send(s, 0x80, [0x05]);
      send(s, 0x80, [0x12]);
      send(s, 0xc0, [0xff]);
      expect(o.ram[3 * 128 + 0x25], 0xff);
      expect(o.pixel(0x25, 24), isTrue);
      // Scroll and other commands with arguments are taken and ignored.
      send(s, 0x00, [0x26, 0, 0, 0, 7, 0, 0xff, 0x2e, 0xd5, 0x80, 0xe3]);
      expect(o.addressing, 2);
    });

    test('a 128x32 panel shows four pages; text is found by its pixels', () {
      final s = oled(props: ', props: {height: 32}');
      final o = s.part<Ssd1306Model>('o');
      expect(o.height, 32);
      send(s, 0x00, [0xa8, 31, 0xaf, 0xa1, 0xc8, 0x20, 0x00]);
      // "Hi" at (2, 8) in the classic font, as the library draws it.
      final hi = <int>[
        for (final c in 'Hi'.codeUnits) ...[
          for (var col = 0; col < 5; col++) gfxFont5x7[c * 5 + col],
          0,
        ],
      ];
      send(s, 0x00, [0x21, 2, 127, 0x22, 1, 3]);
      send(s, 0x40, hi);
      expect(o.findText('Hi'), (2, 8));
      expect(o.shows('Hi', size: 1), isTrue);
      expect(o.shows('Hi', size: 2), isFalse);
      expect(o.shows(''), isTrue);
      expect(o.shows('x' * 30), isFalse);
      expect(o.pixel(0, 40), isFalse);
      expect(o.rows.length, 32);
      expect((o.state['panel'] as List).length, 512);
      expect((o.state['ram'] as List).length, 1024);
    });

    test('unpowered it neither acks nor shows', () {
      final s = sim(
        '  - {id: o, kind: ssd1306}\n',
        '  - [board.A4, o.sda]\n  - [board.A5, o.scl]\n',
      );
      final o = s.part<Ssd1306Model>('o');
      expect(o.i2cWrite(0x00), isFalse);
      expect(o.pixel(0, 0), isFalse);
    });
  });
}
