import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const ledOn13 = '''
format: 1
board: uno
parts:
  - {id: r1, kind: resistor, props: {ohms: 220}}
  - {id: led1, kind: led, props: {color: red}}
nets:
  - [board.D13, r1.a]
  - [r1.b, led1.anode]
  - [led1.cathode, board.GND]
''';

void main() {
  test('Blink toggles pin 13 every second and lights the LED', () {
    final sim = simulate('blink', ledOn13);
    sim.runFor(const Duration(milliseconds: 4500));
    final edges = [
      for (final c in sim.history(13))
        if (c.drive == Drive.high || c.drive == Drive.low) c,
    ];
    final highs = [
      for (final c in edges)
        if (c.drive == Drive.high) c.time / nsPerMs,
    ];
    expect(highs.length, 3);
    // Each high is 2000 ms after the last, within 0.5 ms.
    expect(highs[1] - highs[0], closeTo(2000, 0.5));
    expect(highs[2] - highs[1], closeTo(2000, 0.5));
    final led = sim.part<LedModel>('led1');
    // 4500 ms is in the third on half: (5 - 1.8) / (220 + 25 + 10) = 12.5 mA.
    expect(led.current * 1000, closeTo(12.55, 0.1));
    expect(sim.problems, isEmpty);
  });

  test('a debounced button counts each press once, even with bounce', () {
    final sim = simulate('button_debounce', '''
format: 1
board: uno
parts:
  - {id: btn, kind: button, props: {bounce_ms: 5}}
nets:
  - [board.D2, btn.a]
  - [btn.b, board.GND]
''');
    sim.runFor(const Duration(milliseconds: 200));
    expect(sim.serialText, 'ready\r\n');
    for (var i = 0; i < 3; i++) {
      sim.control('btn', 'pressed', true);
      sim.runFor(const Duration(milliseconds: 150));
      sim.control('btn', 'pressed', false);
      sim.runFor(const Duration(milliseconds: 150));
    }
    expect(
      sim.serialText,
      'ready\r\npresses: 1\r\npresses: 2\r\npresses: 3\r\n',
    );
    // The bounce really reached the pin: more than two edges per press.
    final levels = [for (final c in sim.history(2)) c.level];
    expect(levels.where((l) => l == false).length, greaterThan(3));
    expect(sim.wiring.pins[13]!.drive, Drive.high);
    // digitalRead(2) reads all of port D, where D3 to D7 are unwired
    // inputs. They are not a wiring problem.
    expect(sim.problems, isEmpty);
  });

  test('analogRead of a knob follows the solved wiper voltage', () {
    final sim = simulate('pot_read', '''
format: 1
board: uno
parts:
  - {id: knob, kind: knob, props: {position: 0.25}}
nets:
  - [knob.a, board.GND]
  - [knob.b, board.5V]
  - [knob.wiper, board.A0]
''');
    int lastReading() {
      final lines = sim.serialText.trim().split('\r\n');
      return int.parse(lines.last.substring(3));
    }

    sim.runFor(const Duration(milliseconds: 150));
    // 5 V x 0.25 = 1.25 V, so 1.25 / 5 x 1024 = 256.
    expect(lastReading(), closeTo(256, 1));
    for (final (pos, want) in [
      (0.0, 0),
      (0.5, 512),
      (0.75, 768),
      (1.0, 1023),
    ]) {
      sim.control('knob', 'position', pos);
      sim.runFor(const Duration(milliseconds: 150));
      expect(lastReading(), closeTo(want, 1), reason: 'at $pos');
    }
  });

  test('PWM on pin 9: LED brightness follows the duty', () {
    final sim = simulate('pwm_fade', '''
format: 1
board: uno
parts:
  - {id: r1, kind: resistor, props: {ohms: 220}}
  - {id: led1, kind: led}
nets:
  - [board.D9, r1.a]
  - [r1.b, led1.anode]
  - [led1.cathode, board.GND]
''');
    final led = sim.part<LedModel>('led1');
    final full = (5 - 1.8) / (220 + 25 + 10);
    for (final duty in [0, 64, 128, 192, 255]) {
      sim.runUntil(() => sim.serialText.contains('duty $duty\r\n'));
      sim.runFor(const Duration(milliseconds: 100));
      expect(
        led.averageCurrent / full,
        closeTo(duty / 255, 0.03),
        reason: 'duty $duty',
      );
    }
  });
}
