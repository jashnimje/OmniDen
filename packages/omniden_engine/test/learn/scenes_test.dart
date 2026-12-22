import 'package:omniden_engine/src/learn/built_in_lessons.g.dart';
import 'package:omniden_engine/src/learn/code_pins.dart';
import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/lesson_validate.dart';
import 'package:omniden_engine/src/learn/scene_models.dart' show debounced;
import 'package:omniden_engine/src/learn/scenes.dart';
import 'package:test/test.dart';

Map<String, Object?> _scene(
  String line, {
  String board = 'uno',
  Map<String, Object?> values = const {},
  String? circuit,
}) => lessonSceneModel(
  parseLessonSceneLine(line)!,
  board: board,
  values: values,
  circuit: circuit,
);

String _readout(Map<String, Object?> m, String label) =>
    ((m['readouts'] as List).firstWhere((r) => (r as Map)['label'] == label)
            as Map)['text']
        as String;

final _lessons = LessonSet.read(builtInLessonFiles);

void main() {
  group('a scene line', () {
    test('reads its kind and its values', () {
      final s = parseLessonSceneLine('### Scene: divider (r1: 10k, r2: 4k7)')!;
      expect(s.kind, 'divider');
      expect(s.args, {'r1': '10k', 'r2': '4k7'});
      expect(parseLessonSceneLine('### Scene: pinout')!.args, isEmpty);
    });

    test('written wrong, says how to write it', () {
      for (final bad in [
        '### Scene: divider (r1 10k)',
        '### Scene: divider (r1: 10k, r1: 1k)',
        '### Scene: Divider',
      ]) {
        expect(parseLessonSceneLine(bad), isNull, reason: bad);
        expect(
          lessonSceneLineProblems(bad, board: 'uno').single,
          contains('### Scene: kind (name: value'),
          reason: bad,
        );
      }
    });

    test('names a kind, values and pins that exist', () {
      expect(
        lessonSceneLineProblems('### Scene: dividr', board: 'uno').single,
        contains('There is no scene "dividr"'),
      );
      expect(
        lessonSceneLineProblems(
          '### Scene: divider (r3: 1k)',
          board: 'uno',
        ).single,
        contains('divider has no "r3"'),
      );
      expect(
        lessonSceneLineProblems(
          '### Scene: divider (r1: lots)',
          board: 'uno',
        ).single,
        contains('is not a number'),
      );
      expect(
        lessonSceneLineProblems(
          '### Scene: pull (mode: sideways)',
          board: 'uno',
        ).single,
        contains('up, down, none'),
      );
      expect(
        lessonSceneLineProblems(
          '### Scene: pinout (pins: IO23)',
          board: 'uno',
        ).single,
        contains('Uno has no pin IO23'),
      );
      expect(
        lessonSceneLineProblems(
          '### Scene: pinout (pins: IO23)',
          board: 'esp32',
        ),
        isEmpty,
      );
    });

    test('a timing scene draws only pins the circuit wires', () {
      const circuit =
          'format: 1\nboard: uno\nparts:\n'
          '  - {id: r1, kind: resistor, props: {ohms: 220}}\n'
          '  - {id: led1, kind: led}\n'
          'nets:\n  - [board.D9, r1.a]\n  - [r1.b, led1.anode]\n'
          '  - [led1.cathode, board.GND]\n';
      expect(
        lessonSceneLineProblems(
          '### Scene: timing (pins: D9)',
          board: 'uno',
          circuit: circuit,
        ),
        isEmpty,
      );
      expect(
        lessonSceneLineProblems(
          '### Scene: timing (pins: D8)',
          board: 'uno',
          circuit: circuit,
        ).single,
        contains('does not wire D8'),
      );
      // The board's own LED pin needs no wiring.
      expect(
        lessonSceneLineProblems(
          '### Scene: timing (pins: D13)',
          board: 'uno',
          circuit: circuit,
        ),
        isEmpty,
      );
    });
  });

  group('every scene in every lesson', () {
    test('validates, draws and has a sentence for a screen reader', () {
      final issues = validateLessons(_lessons, requireHex: false);
      expect(issues.where((i) => i.message.contains('Scene')), isEmpty);
      var count = 0;
      for (final l in _lessons.lessons) {
        for (final md in l.sections.values) {
          for (final line in lessonSceneLinesIn(md)) {
            count++;
            expect(
              lessonSceneLineProblems(line, board: l.board, circuit: l.circuit),
              isEmpty,
              reason: '${l.id}: $line',
            );
            final s = parseLessonSceneLine(line)!;
            if (s.kind == 'timing') continue;
            final m = lessonSceneModel(s, board: l.board, circuit: l.circuit);
            expect('${m['describe']}', isNotEmpty, reason: '${l.id}: $line');
            expect(m['problem'], isNull, reason: '${l.id}: $line');
          }
        }
      }
      // The illustrated lessons: every track places scenes.
      expect(count, greaterThan(90));
      for (final track in ['foundations', 'uno', 'esp32', 'esp32_s3_c3']) {
        expect(
          _lessons.lessons
              .where((l) => l.track == track)
              .where(
                (l) => l.sections.values.any((m) => m.contains('### Scene:')),
              )
              .length,
          greaterThan(4),
          reason: track,
        );
      }
    });

    test('a scene line written wrong in a lesson is a validation issue', () {
      final files = {...builtInLessonFiles};
      const path = 'uno/06-button-led/lesson.md';
      files[path] = files[path]!.replaceFirst(
        '## Wire',
        '### Scene: divider (r9: 1k)\n\n## Wire',
      );
      final issues = validateLessons(LessonSet.read(files), requireHex: false);
      expect(
        issues.map((i) => '$i'),
        contains(allOf(contains('uno/06'), contains('divider has no "r9"'))),
      );
    });

    test('scene lines inside a code block are code, not scenes', () {
      expect(
        lessonSceneLinesIn('```text\n### Scene: divider\n```\n### Scene: pwm'),
        ['### Scene: pwm'],
      );
    });
  });

  group('the labels follow the values', () {
    test('Ohm\'s law gives I = V / R from the solver', () {
      final m = _scene('### Scene: ohms-law (volts: 5, ohms: 1k)');
      expect(_readout(m, 'I = V / R'), '5.0 mA');
      final changed = _scene(
        '### Scene: ohms-law (volts: 5, ohms: 1k)',
        values: {'ohms': '500'},
      );
      expect(_readout(changed, 'I = V / R'), '10.0 mA');
      expect(changed['describe'], contains('10.0 mA'));
    });

    test('a divider shares the supply in proportion', () {
      final m = _scene('### Scene: divider (r1: 10k, r2: 4k7)');
      expect(_readout(m, 'Out'), '1.60 V');
      final equal = _scene(
        '### Scene: divider (r1: 10k, r2: 4k7)',
        values: {'r2': '10k'},
      );
      expect(_readout(equal, 'Out'), '2.50 V');
    });

    test('a loop carries current only while it is closed', () {
      final closed = _scene('### Scene: loop (ohms: 470)');
      expect(_readout(closed, 'Current'), '6.7 mA');
      expect(closed['flow'] as double, greaterThan(0));
      final open = _scene(
        '### Scene: loop (ohms: 470)',
        values: {'closed': 'no'},
      );
      expect(_readout(open, 'Current'), '0 mA');
      expect(open['flow'], 0);
      expect(open['describe'], contains('no current flows'));
    });

    test('a pull-up reads HIGH until the button joins it to ground, and '
        'nothing floats', () {
      String read(String mode, String pressed) => _readout(
        _scene('### Scene: pull (mode: $mode)', values: {'pressed': pressed}),
        'digitalRead',
      );
      expect(read('up', 'no'), 'HIGH');
      expect(read('up', 'yes'), 'LOW');
      expect(read('down', 'no'), 'LOW');
      expect(read('down', 'yes'), 'HIGH');
      expect(read('none', 'no'), 'floating');
    });

    test('an LED with too small a resistor is over the pin\'s rating', () {
      final ok = _scene('### Scene: led-resistor (ohms: 220)');
      expect(ok['over'], isFalse);
      final hot = _scene(
        '### Scene: led-resistor (ohms: 220)',
        values: {'ohms': '22'},
      );
      expect(hot['over'], isTrue);
      expect(hot['describe'], contains('more than the pin'));
      // The sum names the pin's own resistance, so it adds up.
      expect(ok['sum'], contains('the pin\'s 25 Ohm'));
    });

    test('an ADC reads with the board\'s range and attenuation', () {
      expect(_scene('### Scene: adc (volts: 2.5)')['reading'], 512);
      final esp = _scene(
        '### Scene: adc (volts: 1.65, atten: 11db)',
        board: 'esp32',
      );
      expect(esp['reading'], 2082);
      expect(esp['sum'], contains('(1.65 V - 0.15 V)'));
      final low = _scene(
        '### Scene: adc (volts: 1.65, atten: 11db)',
        board: 'esp32',
        values: {'atten': '0db'},
      );
      expect(low['reading'], 4095);
    });

    test('a transistor and a relay switch from the solver', () {
      final on = _scene('### Scene: transistor (load: 100)');
      expect(on['mode'], 'fully on');
      final off = _scene(
        '### Scene: transistor (load: 100)',
        values: {'on': 'no'},
      );
      expect(_readout(off, 'Load gets'), '0 mA');
      final relay = _scene('### Scene: relay (coil: 70)');
      expect(_readout(relay, 'Contact'), 'closed');
      final bare = _scene(
        '### Scene: relay (coil: 70)',
        values: {'diode': 'no'},
      );
      expect(bare['describe'], contains('kill the transistor'));
    });

    test('a capacitor is 63 % full after R x C', () {
      final m = _scene('### Scene: capacitor (ohms: 10k, farads: 100u)');
      expect(m['tau'], closeTo(1.0, 1e-9));
      expect(_readout(m, 'After R x C'), startsWith('3.16 V'));
      final curve = m['curve']! as List;
      expect(((curve[10] as List)[1] as num), closeTo(5 * 0.632, 0.01));
    });

    test('the breadboard lights the strip a hole is on', () {
      final m = _scene('### Scene: breadboard (hole: a5)');
      expect(m['lit'], ['a5', 'b5', 'c5', 'd5', 'e5']);
      final rail = _scene(
        '### Scene: breadboard (size: full, rails: split, hole: w5)',
      );
      expect((rail['lit']! as List).length, 31);
      final whole = _scene(
        '### Scene: breadboard (size: full, rails: split, hole: w5)',
        values: {'rails': 'continuous'},
      );
      expect((whole['lit']! as List).length, 63);
    });

    test('a 5 V signal is safe on a 3.3 V pin only through a divider or a '
        'shifter', () {
      expect(_scene('### Scene: level-shift (mode: direct)')['ok'], isFalse);
      expect(_scene('### Scene: level-shift (mode: divider)')['ok'], isTrue);
      expect(_scene('### Scene: level-shift (mode: shifter)')['ok'], isTrue);
    });
  });

  group('the timings', () {
    List<List<num>> levels(Map<String, Object?> m, [int lane = 0]) => [
      for (final l in ((m['lanes']! as List)[lane] as Map)['levels'] as List)
        [for (final v in l as List) v as num],
    ];

    test('PWM is high for its duty of each period', () {
      final m = _scene('### Scene: pwm (duty: 25%, hz: 500)');
      expect(levels(m).take(2).toList(), [
        [0, 1],
        [500, 0],
      ]);
      expect(_readout(m, 'Average'), '1.25 V');
    });

    test('a serial frame has a start bit, the bits lowest first, and a stop '
        'bit', () {
      final m = _scene('### Scene: serial (byte: A, baud: 9600)');
      final marks = [
        for (final k in m['marks']! as List) '${(k as Map)['label']}',
      ];
      // 0x41 is 01000001: lowest bit first is 1 0 0 0 0 0 1 0.
      expect(marks, ['start', '1', '0', '0', '0', '0', '0', '1', '0', 'stop']);
      expect(_readout(m, 'One bit'), '104 us');
    });

    test('I2C clocks the address highest bit first, then the ack', () {
      final m = _scene('### Scene: i2c (address: 0x27, rw: write)');
      final marks = [
        for (final k in m['marks']! as List) '${(k as Map)['label']}',
      ];
      expect(marks, [
        'start',
        '0',
        '1',
        '0',
        '0',
        '1',
        '1',
        '1',
        'W',
        'ACK',
        'stop',
      ]);
      final nack = _scene(
        '### Scene: i2c (address: 0x27)',
        values: {'ack': 'no'},
      );
      expect(nack['describe'], contains('NACK'));
    });

    test('one-wire answers its reset with a presence pulse', () {
      final m = _scene('### Scene: onewire');
      expect(levels(m).sublist(0, 5), [
        [0, 1],
        [20, 0],
        [500, 1],
        [530, 0],
        [650, 1],
      ]);
    });

    test('an ultrasonic echo is 58 us a centimetre at 20 C', () {
      final m = _scene('### Scene: ultrasonic (cm: 20)');
      final echo = levels(m, 1);
      expect(echo[2][0] - echo[1][0], closeTo(1165, 2));
    });

    test('the button bounces in the simulator and the debounce changes once '
        'each way', () {
      final m = _scene('### Scene: bounce (bounce_ms: 10, debounce_ms: 20)');
      final raw = levels(m);
      expect(raw.length - 1, 14);
      expect(levels(m, 1).length - 1, 2);
      // A wait shorter than the bounce lets it through more than once.
      final short = _scene(
        '### Scene: bounce (bounce_ms: 10, debounce_ms: 20)',
        values: {'debounce_ms': '1'},
      );
      expect(levels(short, 1).length - 1, greaterThan(2));
      expect(
        debounced(
          [
            [0, 1],
            [10, 0],
            [12, 1],
            [14, 0],
          ],
          5,
          40,
        ),
        [
          [0, 1],
          [19, 0],
        ],
      );
    });

    test('a timing scene draws a run of the lesson from its pin history', () {
      final l = _lessons.byId['uno-07']!;
      final trace = traceLessonPins(
        l.check,
        circuit: l.circuit,
        hex: l.hex,
        source: l.sketch,
        pins: ['D9'],
        toMs: 3000,
      );
      final pin = (trace['pins']! as List).single as Map;
      // Two presses toggle the LED on, then off.
      expect(pin['rising'], 1);
      final m = lessonSceneModel(
        parseLessonSceneLine('### Scene: timing (pins: D9, to_ms: 3000)')!,
        circuit: l.circuit,
        lessonTrace: trace,
      );
      expect(m['pending'], isFalse);
      expect(m['describe'], contains('D9 rises once'));
    });
  });

  group('the systems', () {
    test(
      'Wi-Fi joins with the circuit\'s signal and the router\'s address',
      () {
        const circuit =
            'format: 1\nboard: esp32\nnetwork:\n  wifi:\n'
            '    - {ssid: Home, password: pass1234, rssi: -61}\n';
        final m = _scene(
          '### Scene: wifi-join',
          board: 'esp32',
          circuit: circuit,
        );
        final labels = [
          for (final x in m['messages']! as List) '${(x as Map)['label']}',
        ];
        expect(labels, contains('"Home" here, signal -61 dBm'));
        expect(labels, contains('Use 192.168.1.100'));
        final quiet = _scene('### Scene: wifi-join (mdns: no)', board: 'esp32');
        expect(quiet['messages']! as List, hasLength(6));
      },
    );

    test('deep sleep averages the awake and asleep currents', () {
      final m = _scene(
        '### Scene: deep-sleep (awake_ms: 500, sleep_s: 60, awake_ma: 80, '
        'sleep_ua: 10, battery_mah: 2000)',
      );
      // (80 x 0.5 + 0.01 x 60) / 60.5 = 0.671 mA.
      expect(m['average'] as double, closeTo(0.671, 0.001));
      expect(_readout(m, 'Battery lasts'), '124.2 days');
    });

    test('the C3 takes turns on its one core', () {
      final m = _scene('### Scene: cores (cores: 1)', board: 'esp32c3');
      expect(m['lanes'], hasLength(1));
      expect(_scene('### Scene: cores')['lanes'], hasLength(2));
    });

    test('a pinout lights the lesson\'s pins and marks the ones to leave '
        'alone, from the board map', () {
      final m = _scene('### Scene: pinout (pins: IO23)', board: 'esp32');
      final pins = [for (final p in m['pins']! as List) (p as Map)];
      expect(pins.where((p) => p['lit'] == true).map((p) => p['label']), [
        'IO23',
      ]);
      expect(
        pins.firstWhere((p) => p['gpio'] == 0)['note'],
        'boot pin: leave free',
      );
      expect(
        pins.firstWhere((p) => p['gpio'] == 6)['note'],
        'flash: never use',
      );
    });
  });

  group('code to effect', () {
    test('a block lights the pins its calls name, by number, by A0 or by a '
        'constant', () {
      const sketch =
          'const int LED_PIN = 9;\n#define BUTTON 2\n'
          'void setup() {\n  pinMode(LED_PIN, OUTPUT);\n'
          '  pinMode(BUTTON, INPUT_PULLUP);\n}\n'
          'void loop() {\n  int v = analogRead(A0);\n'
          '  digitalWrite(13, HIGH);\n  Serial.println(v);\n}\n';
      expect(codeBlockPins(sketch, ['pinMode(LED_PIN, OUTPUT);'], 'uno'), [
        'board.D9',
      ]);
      expect(codeBlockPins(sketch, ['int v = analogRead(A0);'], 'uno'), [
        'board.A0',
      ]);
      expect(
        codeBlockPins(sketch, [
          'const int LED_PIN = 9;',
          '#define BUTTON 2',
        ], 'uno'),
        ['board.D2', 'board.D9'],
      );
      expect(codeBlockPins(sketch, ['Serial.println(v);'], 'uno'), isEmpty);
      expect(codeBlockPins(sketch, ['lcd.print("hi");'], 'uno'), [
        'board.A4',
        'board.A5',
      ]);
      expect(
        codeBlockPins(sketch, ['digitalWrite(LED_BUILTIN, HIGH);'], 'uno'),
        ['board.D13'],
      );
    });

    test('every explained block of every lesson resolves on its board', () {
      var lit = 0;
      for (final l in _lessons.lessons) {
        final md = l.sections['Code']!;
        final blocks = RegExp(r'```[a-z]*\n([\s\S]*?)```').allMatches(md);
        for (final b in blocks) {
          final pins = codeBlockPins(l.sketch, b[1]!.split('\n'), l.board);
          lit += pins.isEmpty ? 0 : 1;
        }
      }
      expect(lit, greaterThan(40));
    });
  });
}
