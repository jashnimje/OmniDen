import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('Servo library sweep: the arm follows 0, 90, 180', () {
    final sim = simulate('servo_sweep', '''
format: 1
board: uno
parts:
  - {id: arm, kind: servo}
nets:
  - [board.D9, arm.signal]
  - [arm.vcc, board.5V]
  - [arm.gnd, board.GND]
''');
    final servo = sim.part<ServoModel>('arm');
    for (final angle in [0, 90, 180]) {
      sim.runUntil(() => sim.serialText.contains('angle $angle\r\n'));
      sim.runFor(const Duration(milliseconds: 600));
      expect(servo.angle, closeTo(angle, 1.5), reason: 'angle $angle');
    }
    // Servo.write(180) is 2400 us with the library defaults.
    expect(servo.pulseUs, closeTo(2400, 6));
  });

  test('LiquidCrystal_I2C hello shows on the LCD model', () {
    final sim = simulate('lcd_hello', '''
format: 1
board: uno
parts:
  - {id: lcd, kind: lcd1602_i2c}
nets:
  - [lcd.gnd, board.GND]
  - [lcd.vcc, board.5V]
  - [lcd.sda, board.A4]
  - [lcd.scl, board.A5]
''');
    expect(sim.runUntil(() => sim.serialText.contains('done')), isTrue);
    final lcd = sim.part<LcdI2cModel>('lcd');
    expect(lcd.lines[0], 'Hello, world!   ');
    expect(lcd.lines[1], 'Omni Den       ');
    expect(lcd.lcd.pattern(0), [0, 10, 31, 31, 14, 4, 0, 0]);
    expect(lcd.backlight, isTrue);
    expect(sim.problems, isEmpty);
  });

  test('the LCD on the wrong pins is flagged and stays blank', () {
    final sim = simulate('lcd_hello', '''
format: 1
board: uno
parts:
  - {id: lcd, kind: lcd1602_i2c}
nets:
  - [lcd.gnd, board.GND]
  - [lcd.vcc, board.5V]
  - [lcd.sda, board.D2]
  - [lcd.scl, board.D3]
''');
    sim.runFor(const Duration(milliseconds: 300));
    expect(sim.problems.map((p) => p.code), contains('bus_pins'));
    expect(sim.part<LcdI2cModel>('lcd').lines[0].trim(), isEmpty);
  });

  test('the DHT sensor library reads the DHT22 model', () {
    final sim = simulate('dht22_read', '''
format: 1
board: uno
parts:
  - {id: dht, kind: dht22, props: {temperature: 23.4, humidity: 56.7}}
nets:
  - [dht.vcc, board.5V]
  - [dht.data, board.D2]
  - [dht.gnd, board.GND]
''');
    expect(
      sim.runUntil(
        () => sim.serialText.contains('\n'),
        limit: const Duration(seconds: 3),
      ),
      isTrue,
    );
    expect(sim.serialText, 'T=23.4 H=56.7\r\n');
    sim.control('dht', 'temperature', -5.5);
    sim.control('dht', 'humidity', 20);
    final before = sim.serialText.length;
    sim.runUntil(
      () => sim.serialText.length > before && sim.serialText.endsWith('\n'),
      limit: const Duration(seconds: 3),
    );
    expect(sim.serialText.substring(before), 'T=-5.5 H=20.0\r\n');
  });

  test('pulseIn measures the HC-SR04 echo for the set distance', () {
    final sim = simulate('hcsr04_distance', '''
format: 1
board: uno
parts:
  - {id: sonar, kind: hcsr04, props: {distance_cm: 50}}
nets:
  - [sonar.vcc, board.5V]
  - [sonar.trig, board.D9]
  - [sonar.echo, board.D10]
  - [sonar.gnd, board.GND]
''');
    double last() =>
        double.parse(sim.serialText.trim().split('\r\n').last.substring(3));
    sim.runFor(const Duration(milliseconds: 250));
    // The sketch uses 343 m/s; the model 343.4 at 20 C, so 49.9 to 50.
    expect(last(), closeTo(50, 0.5));
    sim.control('sonar', 'distance_cm', 123);
    sim.runFor(const Duration(milliseconds: 250));
    expect(last(), closeTo(123, 1));
  });
}
