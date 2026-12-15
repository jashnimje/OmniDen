import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// Talks to the backpack the way LiquidCrystal_I2C does: each nibble is
/// put on P4-P7 with E high, then E low, the backlight bit on P3.
class Driver4bit {
  Driver4bit(this.bus, {this.address = 0x27});

  final I2cBus bus;
  final int address;
  int backlight = 0x08;

  void _expander(int v) {
    expect(bus.start(address, read: false), isTrue);
    bus.write(v | backlight);
    bus.stop();
  }

  void nibble(int high4, {bool rs = false}) {
    final v = (high4 << 4) | (rs ? 1 : 0);
    _expander(v);
    _expander(v | 0x04);
    _expander(v);
  }

  void send(int value, {bool rs = false}) {
    nibble(value >> 4, rs: rs);
    nibble(value & 0xf, rs: rs);
  }

  void command(int c) => send(c);
  void print(String s) {
    for (final c in s.codeUnits) {
      send(c, rs: true);
    }
  }

  /// The library's begin(): three 0x3 nibbles, then 0x2 into 4-bit mode.
  void begin({int rows = 2}) {
    nibble(3);
    nibble(3);
    nibble(3);
    nibble(2);
    command(0x20 | (rows > 1 ? 0x08 : 0));
    command(0x0c);
    command(0x01);
    command(0x06);
  }
}

void main() {
  late Simulation s;
  late LcdI2cModel lcd;
  late Driver4bit d;

  setUp(() {
    s = Simulation.load('''
format: 1
board: uno
parts:
  - {id: lcd, kind: lcd1602_i2c}
nets:
  - [lcd.gnd, board.GND]
  - [lcd.vcc, board.5V]
  - [lcd.sda, board.SDA]
  - [lcd.scl, board.SCL]
''');
    lcd = s.part<LcdI2cModel>('lcd');
    d = Driver4bit(s.wiring.i2c);
  });

  test('power-on is blank with the display off', () {
    expect(lcd.lcd.displayOn, isFalse);
    expect(lcd.lines, ['                ', '                ']);
  });

  test('begin, print, setCursor to the second line', () {
    d.begin();
    d.print('Hi');
    d.command(0x80 | 0x40 | 3);
    d.print('there');
    expect(lcd.lines, ['Hi              ', '   there        ']);
    expect(lcd.backlight, isTrue);
  });

  test('clear and home', () {
    d.begin();
    d.print('abc');
    d.command(0x02);
    d.print('X');
    expect(lcd.lines[0], 'Xbc             ');
    d.command(0x01);
    expect(lcd.lines[0].trim(), isEmpty);
    expect(lcd.lcd.address, 0);
  });

  test('display, cursor and blink on and off', () {
    d.begin();
    d.command(0x0f);
    expect(
      [lcd.lcd.displayOn, lcd.lcd.cursorOn, lcd.lcd.blinkOn],
      [true, true, true],
    );
    expect(lcd.state['cursor'], [0, 0]);
    d.print('ab');
    expect(lcd.state['cursor'], [0, 2]);
    d.command(0x08);
    expect(lcd.lines[0].trim(), isEmpty);
    d.command(0x0c);
    expect(lcd.lines[0], startsWith('ab'));
  });

  test('right to left entry and moving the cursor', () {
    d.begin();
    d.command(0x80 | 5);
    d.command(0x04);
    d.print('abc');
    expect(lcd.lines[0], '   cba          ');
    d.command(0x06);
    d.command(0x80);
    d.command(0x14);
    d.command(0x14);
    d.print('Z');
    expect(lcd.lines[0], '  Zcba          ');
  });

  test('scrolling the display left and right', () {
    d.begin();
    d.print('0123456789ABCDEFGH');
    d.command(0x18);
    expect(lcd.lines[0], '123456789ABCDEFG');
    d.command(0x1c);
    d.command(0x1c);
    expect(lcd.lines[0][0], ' ');
    expect(lcd.lines[0].substring(1), '0123456789ABCDE');
  });

  test('a line wraps from 0x27 to 0x40', () {
    d.begin();
    d.command(0x80 | 0x27);
    d.print('xy');
    expect(lcd.lines[1][0], 'y');
  });

  test('custom characters from CGRAM', () {
    d.begin();
    const smile = [0, 10, 10, 0, 17, 14, 0, 0];
    d.command(0x40 | (2 << 3));
    for (final row in smile) {
      d.send(row, rs: true);
    }
    d.command(0x80);
    d.send(2, rs: true);
    d.print('!');
    expect(lcd.lcd.pattern(2), smile);
    expect(lcd.lines[0].codeUnitAt(0), 0xe002);
    expect(lcd.lines[0][1], '!');
    expect((lcd.state['custom_chars'] as List)[2], smile);
  });

  test('backlight off, and nothing answers at another address', () {
    d.begin();
    d.backlight = 0;
    d.command(0x0c);
    expect(lcd.backlight, isFalse);
    expect(s.wiring.i2c.start(0x3f, read: false), isFalse);
  });

  test('re-running begin from 4-bit mode resynchronises', () {
    d.begin();
    d.print('one');
    d.begin();
    d.print('two');
    expect(lcd.lines[0], 'two             ');
  });

  test('a 20x4 shows rows three and four from the line ends', () {
    final s4 = Simulation.load('''
format: 1
board: uno
parts:
  - {id: lcd, kind: lcd1602_i2c, props: {columns: 20, rows: 4}}
nets:
  - [lcd.gnd, board.GND]
  - [lcd.vcc, board.5V]
  - [lcd.sda, board.SDA]
  - [lcd.scl, board.SCL]
''');
    final d4 = Driver4bit(s4.wiring.i2c)..begin(rows: 4);
    d4.command(0x80 | 0x14);
    d4.print('row3');
    d4.command(0x80 | 0x54);
    d4.print('row4');
    final m = s4.part<LcdI2cModel>('lcd');
    expect(m.lines[2], startsWith('row3'));
    expect(m.lines[3], startsWith('row4'));
  });

  test('on a 3.3 V supply it is flagged and stays dark', () {
    final s3 = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: lcd, kind: lcd1602_i2c}
nets:
  - [lcd.gnd, board.GND]
  - [lcd.vcc, board.3V3]
  - [lcd.sda, board.IO21]
  - [lcd.scl, board.IO22]
''');
    expect(s3.problems.map((p) => p.code), contains('needs_5v'));
    expect(s3.wiring.i2c.start(0x27, read: false), isFalse);
  });
}
