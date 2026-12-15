import 'dart:math' as math;

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// A circuit with no program; the test drives the board pins itself.
Simulation sim(String board, String parts, String nets) =>
    Simulation.load('format: 1\nboard: $board\nparts:\n$parts\nnets:\n$nets');

void main() {
  test('5 V through 470 Ohm into a red LED at 2.0 V is 6.4 mA', () {
    final s = sim(
      'uno',
      '''
  - {id: r1, kind: resistor, props: {ohms: 470}}
  - {id: led1, kind: led, props: {vf: 2.0, rs: 0}}
''',
      '''
  - [board.5V, r1.a]
  - [r1.b, led1.anode]
  - [led1.cathode, board.GND]
''',
    );
    // (5 - 2.0) / 470 = 6.38 mA
    expect(s.part<LedModel>('led1').current * 1000, closeTo(6.38, 0.01));
    expect(s.problems, isEmpty);
  });

  test('a red LED with its colour defaults behind 470 Ohm', () {
    final s = sim(
      'uno',
      '''
  - {id: r1, kind: resistor, props: {ohms: 470}}
  - {id: led1, kind: led}
''',
      '''
  - [board.5V, r1.a]
  - [r1.b, led1.anode]
  - [led1.cathode, board.GND]
''',
    );
    // Knee 1.8 V, 10 Ohm: (5 - 1.8) / 480 = 6.67 mA, at 1.87 V across it.
    expect(s.part<LedModel>('led1').current * 1000, closeTo(6.667, 0.005));
  });

  test('a divider, and a knob swept end to end', () {
    final s = sim(
      'uno',
      '''
  - {id: top, kind: resistor, props: {ohms: 4700}}
  - {id: bottom, kind: resistor, props: {ohms: 10000}}
  - {id: knob, kind: knob, props: {ohms: 10000, position: 0}}
''',
      '''
  - [board.5V, top.a, knob.b]
  - name: mid
    pins: [top.b, bottom.a]
  - [bottom.b, board.GND, knob.a]
''',
    );
    // 5 x 10k / 14.7k = 3.401 V
    expect(s.part<ResistorModel>('bottom').r.a.voltage, closeTo(3.4014, 1e-4));
    final knob = s.part<KnobModel>('knob');
    for (final p in [0.0, 0.1, 0.25, 0.5, 0.9, 1.0]) {
      knob.position = p;
      expect(
        knob.state['wiper_volts'] as double,
        closeTo(5 * p, 0.002),
        reason: 'at $p',
      );
    }
  });

  test('a light sensor and 10k divider follow the lux curve', () {
    final s = sim(
      'uno',
      '''
  - {id: ldr, kind: light_sensor, props: {lux: 10}}
  - {id: r, kind: resistor, props: {ohms: 10000}}
''',
      '''
  - [board.5V, ldr.a]
  - [ldr.b, r.a, board.A0]
  - [r.b, board.GND]
''',
    );
    final ldr = s.part<LightSensorModel>('ldr');
    final a0 = s.wiring.pins[14]!;
    // At 10 lux the LDR is its R10, 10k: half the supply.
    expect(a0.volts, closeTo(2.5, 1e-6));
    ldr.lux = 1000;
    final r = 10000 * math.pow(100, -0.7);
    expect(ldr.r.ohms, closeTo(r, 1e-6));
    expect(a0.volts, closeTo(5 * 10000 / (10000 + r), 1e-6));
    ldr.lux = 0;
    expect(a0.volts, closeTo(5 * 10000 / 1010000, 1e-6));
  });

  group('LED and pin over-current', () {
    const parts = '  - {id: led1, kind: led}\n';
    test('an LED with no resistor on a pin is flagged with both', () {
      final s = sim(
        'uno',
        parts,
        '  - [board.D9, led1.anode]\n  - [led1.cathode, board.GND]\n',
      );
      expect(s.problems, isEmpty);
      s.wiring.pins[9]!.setDrive(Drive.high);
      // (5 - 1.8) / (25 + 10) = 91 mA
      expect(s.part<LedModel>('led1').current * 1000, closeTo(91.4, 0.1));
      final codes = s.problems.map((p) => p.code).toSet();
      expect(codes, {'led_overcurrent', 'pin_overcurrent'});
      expect(s.problems.first.message, contains('91 mA'));
      // Messages name the part as a person does; `where` keeps the id.
      final led = s.problems.firstWhere((p) => p.code == 'led_overcurrent');
      expect(led.message, startsWith('LED 1 carries'));
      expect(led.where, ['led1']);
      expect(s.problems.every((p) => !p.message.contains('led1')), isTrue);
      expect(
        s.problems.every((p) => p.physics.isNotEmpty && p.lesson.isNotEmpty),
        isTrue,
      );
    });

    test('with 220 Ohm nothing fires', () {
      final s = sim(
        'uno',
        '$parts  - {id: r, kind: resistor, props: {ohms: 220}}\n',
        '  - [board.D9, r.a]\n  - [r.b, led1.anode]\n  - [led1.cathode, board.GND]\n',
      );
      s.wiring.pins[9]!.setDrive(Drive.high);
      expect(s.problems, isEmpty);
    });

    test('25 mA is over the 20 mA rating but under the limit', () {
      final s = sim(
        'uno',
        '  - {id: r, kind: resistor, props: {ohms: 175}}\n',
        '  - [board.D9, r.a]\n  - [r.b, board.GND]\n',
      );
      s.wiring.pins[9]!.setDrive(Drive.high);
      expect(s.problems.map((p) => p.code), ['pin_over_rated']);
    });
  });

  group('shorts', () {
    test('a pin driven high wired to GND', () {
      final s = sim('uno', '', '  - [board.D7, board.GND]\n');
      expect(s.problems, isEmpty);
      s.wiring.pins[7]!.setDrive(Drive.low);
      expect(s.problems, isEmpty);
      s.wiring.pins[7]!.setDrive(Drive.high);
      expect(s.problems.map((p) => p.code).toSet(), {
        'short',
        'pin_overcurrent',
      });
    });

    test('two outputs fighting', () {
      final s = sim('uno', '', '  - [board.D7, board.D8]\n');
      s.wiring.pins[7]!.setDrive(Drive.high);
      s.wiring.pins[8]!.setDrive(Drive.high);
      expect(s.problems, isEmpty);
      s.wiring.pins[8]!.setDrive(Drive.low);
      expect(s.problems.map((p) => p.code), contains('short'));
    });

    test('5V wired to GND, and a button that does it when pressed', () {
      final s = sim('uno', '', '  - [board.5V, board.GND]\n');
      expect(s.problems.map((p) => p.code), ['supply_short']);
      final b = sim(
        'uno',
        '  - {id: btn, kind: button}\n',
        '  - [board.5V, btn.a]\n  - [btn.b, board.GND]\n',
      );
      expect(b.problems, isEmpty);
      b.control('btn', 'pressed', true);
      expect(b.problems.map((p) => p.code), ['short']);
    });
  });

  group('over-voltage on a 3.3 V pin', () {
    test('5 V straight into an ESP32 GPIO', () {
      final s = sim(
        'esp32',
        '  - {id: r, kind: resistor, props: {ohms: 1000}}\n',
        '  - [board.5V, r.a]\n  - [r.b, board.IO27]\n',
      );
      expect(s.problems.map((p) => p.code), ['overvoltage']);
      expect(s.problems.single.message, contains('IO27 sees 5.0 V'));
    });

    test('3.3 V into it is fine, and so is 5 V on an Uno', () {
      expect(
        sim(
          'esp32',
          '  - {id: r, kind: resistor, props: {ohms: 1000}}\n',
          '  - [board.3V3, r.a]\n  - [r.b, board.IO27]\n',
        ).problems,
        isEmpty,
      );
      expect(
        sim(
          'uno',
          '  - {id: r, kind: resistor, props: {ohms: 1000}}\n',
          '  - [board.5V, r.a]\n  - [r.b, board.D7]\n',
        ).problems,
        isEmpty,
      );
    });
  });

  group('5 V parts on a 3.3 V board', () {
    const sonar = '  - {id: sonar, kind: hcsr04}\n';
    test('an HC-SR04 run from 3.3 V', () {
      final s = sim(
        'esp32',
        sonar,
        '  - [sonar.vcc, board.3V3]\n  - [sonar.gnd, board.GND]\n  - [sonar.trig, board.IO26]\n  - [sonar.echo, board.IO27]\n',
      );
      expect(s.problems.map((p) => p.code), ['needs_5v']);
    });

    test('run from 5 V, its echo into a 3.3 V pin needs a level shift', () {
      final s = sim(
        'esp32',
        sonar,
        '  - [sonar.vcc, board.5V]\n  - [sonar.gnd, board.GND]\n  - [sonar.trig, board.IO26]\n  - [sonar.echo, board.IO27]\n',
      );
      expect(s.problems.map((p) => p.code), ['level_shift']);
    });

    test('on an Uno neither fires', () {
      final s = sim(
        'uno',
        sonar,
        '  - [sonar.vcc, board.5V]\n  - [sonar.gnd, board.GND]\n  - [sonar.trig, board.D9]\n  - [sonar.echo, board.D10]\n',
      );
      expect(s.problems, isEmpty);
    });
  });

  group('floating inputs', () {
    test('a button to GND with no pull-up floats when read', () {
      final s = sim(
        'uno',
        '  - {id: btn, kind: button}\n',
        '  - [board.D2, btn.a]\n  - [btn.b, board.GND]\n',
      );
      final pin = s.wiring.pins[2]!;
      expect(pin.net.floating, isTrue);
      pin.read(() => true);
      // Setup may still be giving it a pull-up: one read is not enough.
      expect(s.problems, isEmpty);
      s.runFor(const Duration(milliseconds: 25));
      pin.read(() => true);
      expect(s.problems.map((p) => p.code), ['floating_input']);
    });

    test('reading an input with nothing wired to it is not a problem', () {
      final s = sim(
        'uno',
        '  - {id: btn, kind: button}\n',
        '  - [board.D2, btn.a]\n  - [btn.b, board.GND]\n',
      );
      final unwired = s.wiring.pins[4]!;
      expect(unwired.net.floating, isTrue);
      unwired.read(() => true);
      expect(s.problems, isEmpty);
    });

    test('a bare wire between two inputs floats when read', () {
      final s = sim('uno', '', '  - [board.D4, board.D5]\n');
      s.wiring.pins[4]!.read(() => true);
      s.runFor(const Duration(milliseconds: 25));
      s.wiring.pins[4]!.read(() => true);
      expect(s.problems.map((p) => p.code), ['floating_input']);
    });

    test('with the pull-up on it reads high and nothing fires', () {
      final s = sim(
        'uno',
        '  - {id: btn, kind: button}\n',
        '  - [board.D2, btn.a]\n  - [btn.b, board.GND]\n',
      );
      final pin = s.wiring.pins[2]!..setDrive(Drive.pullUp);
      expect(pin.read(() => false), isTrue);
      s.control('btn', 'pressed', true);
      expect(pin.read(() => true), isFalse);
      expect(s.problems, isEmpty);
    });
  });

  group('inductive loads', () {
    test('a motor straight on a pin', () {
      final s = sim(
        'uno',
        '  - {id: m, kind: motor}\n',
        '  - [board.D9, m.a]\n  - [m.b, board.GND]\n',
      );
      expect(s.problems.map((p) => p.code), ['inductive_load']);
    });

    test('a motor across the supply rails is not on a pin', () {
      final s = sim(
        'uno',
        '  - {id: m, kind: motor}\n',
        '  - [board.5V, m.a]\n  - [m.b, board.GND]\n',
      );
      expect(s.problems, isEmpty);
      expect(s.part<MotorModel>('m').state['speed'], 1.0);
    });

    test('a relay coil on a pin with no flyback diode fires both', () {
      final s = sim(
        'uno',
        '  - {id: k1, kind: relay}\n',
        '  - [board.D8, k1.coil1]\n  - [k1.coil2, board.GND]\n',
      );
      expect(s.problems.map((p) => p.code).toSet(), {
        'inductive_load',
        'no_flyback',
      });
    });

    test('a relay on the rails with its diode fires neither, and clicks', () {
      final s = sim(
        'uno',
        '''
  - {id: k1, kind: relay}
  - {id: d1, kind: diode}
  - {id: lamp, kind: led}
  - {id: r, kind: resistor, props: {ohms: 330}}
''',
        '''
  - [board.5V, k1.coil1, d1.cathode, k1.com]
  - [k1.coil2, d1.anode, board.GND]
  - [k1.no, r.a]
  - [r.b, lamp.anode]
  - [lamp.cathode, board.GND]
''',
      );
      expect(s.problems, isEmpty);
      expect(s.part<RelayModel>('k1').energized, isTrue);
      expect(s.part<LedModel>('lamp').current, greaterThan(0.005));
    });
  });

  group('board pins', () {
    test('a strapping pin, a flash pin and an input-only pin on an ESP32', () {
      final s = sim(
        'esp32',
        '''
  - {id: a, kind: led}
  - {id: b, kind: led}
  - {id: c, kind: led}
''',
        '''
  - [board.IO12, a.anode]
  - [board.CLK, b.anode]
  - [board.IO34, c.anode]
  - [a.cathode, b.cathode, c.cathode, board.GND]
''',
      );
      expect(s.problems.map((p) => p.code).toSet(), {
        'strapping_pin',
        'flash_pin',
        'input_only_pin',
      });
    });

    test('an LED on IO27 is fine', () {
      final s = sim(
        'esp32',
        '  - {id: a, kind: led}\n  - {id: r, kind: resistor, props: {ohms: 330}}\n',
        '  - [board.IO27, r.a]\n  - [r.b, a.anode]\n  - [a.cathode, board.GND]\n',
      );
      expect(s.problems, isEmpty);
    });

    test('Uno serial pins and the Nano analog-only pins', () {
      final s = sim(
        'uno',
        '  - {id: btn, kind: button}\n',
        '  - [board.D0, btn.a]\n  - [btn.b, board.GND]\n',
      );
      expect(s.problems.map((p) => p.code), ['serial_pin']);
      final n = sim(
        'nano',
        '  - {id: btn, kind: button}\n',
        '  - [board.A6, btn.a]\n  - [btn.b, board.GND]\n',
      );
      expect(n.problems.map((p) => p.code), ['analog_only_pin']);
      final k = sim(
        'nano',
        '  - {id: k, kind: knob}\n',
        '  - [board.A6, k.wiper]\n  - [k.a, board.GND]\n  - [k.b, board.5V]\n',
      );
      expect(k.problems, isEmpty);
    });
  });
}
