import 'dart:async';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const buttons = '''
format: 1
board: uno
parts:
  - {id: b2, kind: button}
  - {id: a0, kind: button}
nets:
  - [board.D2, b2.a]
  - [board.A0, a0.a]
  - [b2.b, a0.b, board.GND]
''';

String lastLine(Simulation s) => s.serialText.trim().split('\r\n').last;

void main() {
  test('external INT0 and a pin-change interrupt both count', () {
    final s = simulate('interrupts', buttons);
    s.runFor(const Duration(milliseconds: 50));
    for (var i = 0; i < 3; i++) {
      s.control('b2', 'pressed', true);
      s.runFor(const Duration(milliseconds: 20));
      s.control('b2', 'pressed', false);
      s.runFor(const Duration(milliseconds: 20));
    }
    s.control('a0', 'pressed', true);
    s.runFor(const Duration(milliseconds: 20));
    s.control('a0', 'pressed', false);
    s.runFor(const Duration(milliseconds: 150));
    expect(lastLine(s), 'falls=3 changes=2');
  });

  test('EEPROM keeps its count across a reset', () {
    final s = simulate('eeprom_count', bareUno);
    s.runFor(const Duration(milliseconds: 100));
    expect(s.serialText, 'boot 1\r\n');
    s.reset();
    expect(s.timeNs, 0);
    s.runFor(const Duration(milliseconds: 100));
    expect(s.serialText, 'boot 2\r\n');
    expect(s.chip!.eeprom[0], 2);
  });

  test('SLEEP skips idle time and keeps millis right', () {
    final s = simulate('sleep_idle', bareUno);
    final sw = Stopwatch()..start();
    s.runFor(const Duration(seconds: 5));
    sw.stop();
    final busy = simulate('blink', bareUno);
    final sw2 = Stopwatch()..start();
    busy.runFor(const Duration(seconds: 5));
    expect(s.serialText, 't=1000\r\nt=2000\r\nt=3000\r\nt=4000\r\n');
    // Asleep it runs far fewer instructions than busy-waiting.
    expect(s.chip!.instructions, lessThan(busy.chip!.instructions ~/ 5));
    expect(sw.elapsedMicroseconds, lessThan(sw2.elapsedMicroseconds));
  });

  test('power-down sleeps until the watchdog, with the timers stopped', () {
    final s = simulate('sleep_power_down', bareUno);
    s.runFor(const Duration(milliseconds: 3500));
    // The watchdog's 1 s, not timer 0's 1 ms, ends each sleep, as on a
    // real Uno: three wakes, not thousands.
    final wakes = s.serialText
        .split('\r\n')
        .where((l) => l.startsWith('wake'))
        .toList();
    expect(wakes, ['wake 1', 'wake 2', 'wake 3']);
  });

  test('step runs one instruction at a time', () {
    final s = simulate('blink', bareUno);
    s.step();
    s.step();
    expect(s.chip!.instructions, 2);
    expect(s.timeNs, greaterThan(0));
  });

  test('streams: pin changes, serial output, part states, problems', () async {
    final s = simulate('button_debounce', '''
format: 1
board: uno
parts:
  - {id: btn, kind: button}
  - {id: led, kind: led}
nets:
  - [board.D2, btn.a]
  - [btn.b, board.GND]
  - [board.D13, led.anode]
  - [led.cathode, board.GND]
''');
    final pins = <PinChange>[];
    final serial = StringBuffer();
    final parts = <String>[];
    final problems = <String>[];
    s.pinChanges.listen(pins.add);
    s.serialOutput.listen(serial.write);
    s.partStates.listen((u) => parts.add(u.id));
    s.problemsFound.listen((p) => problems.add(p.code));
    s.runFor(const Duration(milliseconds: 100));
    s.control('btn', 'pressed', true);
    s.runFor(const Duration(milliseconds: 100));
    await Future<void>.delayed(Duration.zero);
    expect(serial.toString(), 'ready\r\npresses: 1\r\n');
    expect(pins.any((c) => c.gpio == 13 && c.drive == Drive.high), isTrue);
    expect(parts, containsAll(['btn', 'led']));
    // No resistor on the LED: the run reports it.
    expect(problems, containsAll(['led_overcurrent', 'pin_overcurrent']));
    expect(s.history(2).last.level, isFalse);
    await s.dispose();
  });

  test('start and pause run at the set speed', () async {
    final s = simulate('blink', bareUno);
    s.speed = 4;
    s.start();
    expect(s.running, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    s.pause();
    expect(s.running, isFalse);
    // About 2 s of simulated time in half a second at 4x.
    expect(s.time.inMilliseconds, inInclusiveRange(1200, 2300));
    final at = s.timeNs;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.timeNs, at);
    s.speed = 100;
    expect(s.speed, 10);
    s.speed = 0.01;
    expect(s.speed, 0.25);
  });

  test('a circuit with no program still solves and takes controls', () {
    final s = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: k, kind: knob}
nets:
  - [k.a, board.GND]
  - [k.b, board.3V3]
  - [k.wiper, board.IO34]
''');
    expect(s.chip, isNull);
    s.control('k', 'position', 0.2);
    expect(s.wiring.pins[34]!.volts, closeTo(0.66, 0.001));
    s.runFor(const Duration(seconds: 1));
    expect(s.time, const Duration(seconds: 1));
  });

  test('a program for a board with no chip model is refused plainly', () {
    expect(
      () => Simulation.load(
        'format: 1\nboard: esp32\n',
        hex: fixtureHex('blink'),
      ),
      throwsA(
        isA<UnsupportedError>().having(
          (e) => e.message,
          'message',
          contains('no chip model for the ESP32 DevKitC'),
        ),
      ),
    );
  });
}
