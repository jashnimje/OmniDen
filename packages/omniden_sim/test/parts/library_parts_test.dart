/// The new parts driven by the real libraries, compiled for the Uno and run
/// on its chip model: what the library sends is what the part decodes.
library;

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

import '../e2e/helpers.dart';

String uno(String parts, String nets) =>
    'format: 1\nboard: uno\nparts:\n$parts\nnets:\n$nets';

/// Types [text] on the serial monitor a key at a time, as a person does:
/// the bridge sketch sends each byte on at 38400 with interrupts off, so
/// bytes arriving back to back at 115200 would overrun the Uno's receiver,
/// as they do on the real board.
void type(Simulation s, String text) {
  for (final c in text.split('')) {
    s.writeSerial(c);
    s.runFor(const Duration(milliseconds: 2));
  }
}

void main() {
  test('DS18B20: the library finds two sensors and reads each one', () {
    final s = simulate(
      'ds18b20_read',
      uno(
        '''
  - {id: t1, kind: ds18b20, props: {temperature: 23.25}}
  - {id: t2, kind: ds18b20, props: {temperature: -10.5}}
  - {id: r, kind: resistor, props: {ohms: 4700}}
''',
        '''
  - [board.D4, t1.dq, t2.dq, r.a]
  - [r.b, t1.vcc, t2.vcc, board.5V]
  - [t1.gnd, t2.gnd, board.GND]
''',
      ),
    );
    s.runUntil(
      () => RegExp(r'T=-?[\d.]+\r\n').allMatches(s.serialText).length >= 2,
    );
    final text = s.serialText;
    expect(text, contains('Found 2'));
    expect(text, contains('Parasite no'));
    final t1 = s.part<Ds18b20Model>('t1'), t2 = s.part<Ds18b20Model>('t2');
    String hex(List<int> rom) =>
        [for (final b in rom) b.toRadixString(16).padLeft(2, '0').toUpperCase()]
            .join();
    expect(text, contains('${hex(t1.rom)} T=23.25'));
    expect(text, contains('${hex(t2.rom)} T=-10.50'));
    // At 12 bits the library waits for the sensor's 750 ms conversion.
    final took = RegExp(r'Took (\d+)').firstMatch(text)!.group(1)!;
    expect(int.parse(took), inInclusiveRange(740, 800));
    expect(s.problems.where((p) => p.severity == Severity.danger), isEmpty);
  });

  test('BME280: the library reads what the part is set to', () {
    final s = simulate(
      'bme280_read',
      uno(
        '''
  - {id: bme, kind: bme280, props: {temperature: 24.3, humidity: 51.5, pressure: 98765}}
''',
        '''
  - [board.5V, bme.vcc]
  - [board.GND, bme.gnd]
  - [board.A4, bme.sda]
  - [board.A5, bme.scl]
''',
      ),
    );
    s.runUntil(
      () => RegExp(r'P=\d+\r\n').hasMatch(s.serialText),
      limit: const Duration(seconds: 3),
    );
    final m = RegExp(r'T=([\d.-]+) H=([\d.]+) P=(\d+)')
        .firstMatch(s.serialText);
    expect(s.serialText, contains('found'));
    expect(m, isNotNull, reason: s.serialText);
    expect(double.parse(m!.group(1)!), closeTo(24.3, 0.011));
    expect(double.parse(m.group(2)!), closeTo(51.5, 0.11));
    expect(double.parse(m.group(3)!), closeTo(98765, 2));
  });

  test('BME280 at the other address is not found', () {
    final s = simulate(
      'bme280_read',
      uno(
        '  - {id: bme, kind: bme280, props: {address: 0x77}}\n',
        '  - [board.5V, bme.vcc]\n  - [board.GND, bme.gnd]\n'
            '  - [board.A4, bme.sda]\n  - [board.A5, bme.scl]\n',
      ),
    );
    s.runFor(const Duration(milliseconds: 400));
    expect(s.serialText, contains('no sensor'));
  });

  test('SSD1306: the library\'s text and frame land on the panel', () {
    final s = simulate(
      'oled_hello',
      uno(
        '  - {id: oled, kind: ssd1306}\n',
        '  - [board.5V, oled.vcc]\n  - [board.GND, oled.gnd]\n'
            '  - [board.A4, oled.sda]\n  - [board.A5, oled.scl]\n',
      ),
    );
    s.runUntil(() => s.serialText.contains('drawn'));
    final oled = s.part<Ssd1306Model>('oled');
    expect(oled.displayOn, isTrue);
    expect(oled.findText('Hello, den'), (4, 4));
    expect(oled.findText('42', size: 2), (10, 30));
    expect(oled.shows('42'), isTrue);
    expect(oled.shows('Hello'), isTrue);
    expect(oled.shows('Goodbye'), isFalse);
    // The frame's corners, the right way up.
    expect(oled.pixel(0, 0), isTrue);
    expect(oled.pixel(127, 63), isTrue);
    expect(oled.pixel(64, 20), isFalse);
    expect(oled.state['on'], isTrue);
  });

  test('HC-05 in AT mode answers through SoftwareSerial', () {
    final s = simulate(
      'hc05_bridge',
      uno(
        '''
  - {id: bt, kind: hc05, props: {mode: at}}
  - {id: rt, kind: resistor, props: {ohms: 1000}}
  - {id: rb, kind: resistor, props: {ohms: 2000}}
''',
        '''
  - [board.5V, bt.vcc]
  - [board.GND, bt.gnd, rb.b]
  - [bt.txd, board.D10]
  - [board.D11, rt.a]
  - [rt.b, rb.a, bt.rxd]
''',
      ),
    );
    s.runUntil(() => s.serialText.contains('bridge'));
    type(s, 'AT\r\n');
    s.runUntil(() => s.serialText.contains('OK'));
    expect(s.serialText, contains('OK\r\n'));
    type(s, 'AT+NAME?\r\n');
    s.runUntil(() => s.serialText.contains('+NAME'));
    s.runFor(const Duration(milliseconds: 20));
    expect(s.serialText, contains('+NAME:HC-05\r\nOK\r\n'));
    // The divider keeps RXD at 3.3 V.
    expect(s.problems.where((p) => p.code == 'part_overvoltage'), isEmpty);
  });

  test('HC-05 RXD straight on a 5 V pin is a danger', () {
    final s = simulate(
      'hc05_bridge',
      uno(
        '  - {id: bt, kind: hc05}\n',
        '  - [board.5V, bt.vcc]\n  - [board.GND, bt.gnd]\n'
            '  - [bt.txd, board.D10]\n  - [board.D11, bt.rxd]\n',
      ),
    );
    s.runFor(const Duration(milliseconds: 50));
    final p = s.problems.firstWhere((p) => p.code == 'part_overvoltage');
    expect(p.severity, Severity.danger);
    expect(p.message, contains('RXD'));
  });

  test('74HC595: SPI.transfer and shiftOut both land on the outputs', () {
    final s = simulate(
      'shift595',
      uno(
        '''
  - {id: a, kind: shift_register_74hc595}
  - {id: b, kind: shift_register_74hc595}
''',
        '''
  - [board.5V, a.vcc, a.srclr, b.vcc, b.srclr]
  - [board.GND, a.gnd, a.oe, b.gnd, b.oe]
  - [board.D11, a.ser]
  - [board.D13, a.srclk]
  - [board.D10, a.rclk]
  - [board.D4, b.ser]
  - [board.D5, b.srclk]
  - [board.D6, b.rclk]
''',
      ),
    );
    s.runUntil(() => s.serialText.contains('sent'));
    final a = s.part<ShiftRegisterModel>('a');
    final b = s.part<ShiftRegisterModel>('b');
    expect(a.onSpi, isTrue);
    expect(b.onSpi, isFalse);
    expect(a.pattern, '10100101');
    expect(b.pattern, '00111100');
    expect(s.wiring.netOf('a', 'q0').level, isTrue);
    expect(s.wiring.netOf('a', 'q1').level, isFalse);
    expect(s.wiring.netOf('b', 'q2').voltage, closeTo(5, 0.01));
  });

  test('WS2812: the library\'s bit stream sets each LED', () {
    final s = simulate(
      'strip_colors',
      uno(
        '  - {id: strip, kind: led_strip, props: {count: 4}}\n',
        '  - [board.5V, strip.vcc]\n  - [board.GND, strip.gnd]\n'
            '  - [board.D6, strip.din]\n',
      ),
    );
    s.runUntil(() => s.serialText.contains('shown'));
    s.runFor(const Duration(milliseconds: 1));
    final strip = s.part<LedStripModel>('strip');
    expect(strip.frames, greaterThanOrEqualTo(1));
    expect(strip.state['colors'], ['#ff0000', '#00ff00', '#0000ff', '#101010']);
    // Three colours at full and three at 16: 3 x 20 + 3 x 1.25 + 4 x 1 mA.
    expect(strip.state['current_ma'] as double, closeTo(67.8, 0.5));
  });
}
