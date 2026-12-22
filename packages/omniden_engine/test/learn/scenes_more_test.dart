import 'package:omniden_engine/src/learn/built_in_lessons.g.dart';
import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/lesson_validate.dart';
import 'package:omniden_engine/src/learn/scene_models.dart'
    show s3FreeHeap, s3LargestBlock;
import 'package:omniden_engine/src/learn/scenes.dart';
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

final _lessons = LessonSet.read(builtInLessonFiles);

Map<String, Object?> _scene(
  String line, {
  String board = 'uno',
  Map<String, Object?> values = const {},
  String? circuit,
  Map<String, Object?>? trace,
}) => lessonSceneModel(
  parseLessonSceneLine(line)!,
  board: board,
  values: values,
  circuit: circuit,
  lessonTrace: trace,
);

String _readout(Map<String, Object?> m, String label) =>
    ((m['readouts'] as List).firstWhere((r) => (r as Map)['label'] == label)
            as Map)['text']
        as String;

List<String> _problems(String line, {String board = 'uno', String? circuit}) =>
    lessonSceneLineProblems(line, board: board, circuit: circuit);

/// The run a scene drawn from the lesson asks for, as the app and
/// `tool/lesson_scenes.dart` make it.
Map<String, Object?> _traceFor(Lesson l, String line) {
  final ask = lessonSceneTraceArgs(
    parseLessonSceneLine(line)!,
    board: l.board,
    circuit: l.circuit,
  )!;
  return traceLessonPins(
    l.check,
    circuit: l.circuit,
    hex: l.hex,
    source: l.sketch,
    pins: [for (final p in ask['pins'] as List) '$p'],
    fromMs: ask['from_ms'] as int? ?? 0,
    toMs: ask['to_ms'] as int? ?? 2000,
    spi: ask['spi'] as int?,
    frames: ask['frames'] == true,
    ble: ask['ble'] == true,
  );
}

const _newKinds = [
  'resistor-bands',
  'meter',
  'build-order',
  'mains-safety',
  'memory-map',
  'psram-map',
  'supply-budget',
  'input-thresholds',
  'touch',
  'dac',
  'rssi',
  'nvs',
  'ota',
  'gatt',
  'spi',
  'ws2812',
];

void main() {
  group('the new scene kinds', () {
    test('are listed with their parameters, and each has a title, a summary '
        'and a sentence for a screen reader', () {
      for (final k in _newKinds) {
        final kind = lessonSceneKinds[k];
        expect(kind, isNotNull, reason: k);
        expect(kind!.title, isNotEmpty);
        expect(kind.summary, isNotEmpty);
        final board = switch (k) {
          'psram-map' || 'touch' || 'dac' || 'nvs' || 'ota' => 'esp32',
          _ => 'uno',
        };
        final m = _scene(
          '### Scene: $k',
          board: board,
          circuit: k == 'ws2812' ? null : 'format: 1\nboard: $board\n',
        );
        expect('${m['describe']}', isNotEmpty, reason: k);
      }
    });

    test('read their values and refuse the wrong ones', () {
      expect(
        _problems('### Scene: resistor-bands (ohms: 4k7, bands: 5)'),
        isEmpty,
      );
      expect(
        _problems('### Scene: resistor-bands (bands: 6)').single,
        contains('one of 4, 5'),
      );
      expect(
        _problems('### Scene: meter (measure: watts)').single,
        contains('volts, amps, ohms'),
      );
      expect(
        _problems('### Scene: build-order (step: 8)').single,
        contains('above 7'),
      );
      expect(
        _problems('### Scene: mains-safety (volts: 230)').single,
        contains('has no "volts"'),
      );
      expect(
        _problems('### Scene: memory-map (board: esp32s3)').single,
        contains('psram-map'),
      );
      expect(
        _problems('### Scene: psram-map (buffer: 100)').single,
        contains('below'),
      );
      expect(
        _problems('### Scene: supply-budget (loads: Uno 50)').single,
        contains('Uno=50'),
      );
      expect(
        _problems('### Scene: input-thresholds (volts: 9)').single,
        contains('above 6'),
      );
      expect(_problems('### Scene: touch').single, contains('no touch pins'));
      expect(_problems('### Scene: touch', board: 'esp32'), isEmpty);
      expect(_problems('### Scene: dac').single, contains('no DAC'));
      expect(
        _problems('### Scene: dac (shape: square)', board: 'esp32').single,
        contains('steady, triangle, sine'),
      );
      expect(
        _problems('### Scene: rssi (metres: 0.1)').single,
        contains('below 0.5'),
      );
      expect(
        _problems('### Scene: nvs (writes: -1)').single,
        contains('below 0'),
      );
      expect(_problems('### Scene: ota (step: 6)').single, contains('above 5'));
      expect(
        _problems('### Scene: spi (cs: D99)').single,
        contains('no pin D99'),
      );
      expect(
        _problems(
          '### Scene: ws2812',
          circuit: 'format: 1\nboard: uno\n',
        ).single,
        contains('data pin'),
      );
      expect(_problems('### Scene: ws2812 (pin: D6)'), isEmpty);
    });
  });

  group('the parts and the meter', () {
    test('the value picks the bands, and the tolerance gives the range', () {
      final m = _scene('### Scene: resistor-bands (ohms: 10k)');
      expect(_readout(m, 'Bands'), 'brown black orange gold');
      expect(_readout(m, 'At 5 %'), '9.5 k Ohm to 10.5 k Ohm');
      expect(
        _readout(_scene('### Scene: resistor-bands (ohms: 4k7)'), 'Bands'),
        'yellow violet red gold',
      );
      expect(
        _readout(
          _scene(
            '### Scene: resistor-bands (ohms: 10k, bands: 5, tolerance: 1)',
          ),
          'Bands',
        ),
        'brown black black red brown',
      );
      // A value between two the bands show is drawn as the nearest.
      final near = _scene('### Scene: resistor-bands (ohms: 10234)');
      expect(_readout(near, 'Reads'), '10 k Ohm');
      expect(near['describe'], contains('nearest'));
      // Gold as a multiplier: 4.7 Ohm.
      expect(
        _readout(_scene('### Scene: resistor-bands (ohms: 4.7)'), 'Bands'),
        'yellow violet gold gold',
      );
      // The control changes the bands.
      expect(
        _readout(
          _scene(
            '### Scene: resistor-bands (ohms: 10k)',
            values: {'bands': '5'},
          ),
          'Bands',
        ),
        'brown black black red gold',
      );
    });

    test('the meter reads across, in series, or with the power off, from '
        'the solver', () {
      final v = _scene('### Scene: meter (measure: volts)');
      final a = _scene('### Scene: meter (measure: amps)');
      final o = _scene('### Scene: meter (measure: ohms)');
      expect(_readout(v, 'Red lead'), 'V Ohm socket');
      expect(_readout(a, 'Red lead'), 'mA socket');
      expect(_readout(o, 'Power'), 'off');
      expect(_readout(o, 'Reads'), '220 Ohm');
      // Volts across the resistor and the loop current agree by Ohm's law.
      final volts = double.parse(_readout(v, 'Reads').split(' ').first);
      final ma = double.parse(_readout(a, 'Reads').split(' ').first);
      expect(volts / 220 * 1000, closeTo(ma, 0.2));
      expect(volts, inInclusiveRange(2.8, 3.3));
      expect(o['led'], 0.0);
    });

    test('a supply budget adds what can run at once against the supply', () {
      final m = _scene(
        '### Scene: supply-budget (limit_ma: 500, loads: Uno=50 servo=250, '
        'count: 2)',
      );
      expect(_readout(m, 'All at once'), '550 mA');
      expect(_readout(m, 'Over by'), '50 mA');
      expect(m['sum'], '50 + 250 + 250 = 550 mA');
      final one = _scene(
        '### Scene: supply-budget (loads: Uno=50 servo=250, count: 2)',
        values: {'count': '1'},
      );
      expect(_readout(one, 'Left'), '200 mA');
    });

    test('input thresholds are the simulator\'s for the board', () {
      final uno = _scene('### Scene: input-thresholds (volts: 3.3)');
      expect(_readout(uno, 'LOW below'), '1.50 V');
      expect(_readout(uno, 'HIGH above'), '3.00 V');
      expect(_readout(uno, 'digitalRead'), 'HIGH');
      expect(
        _readout(
          _scene('### Scene: input-thresholds (volts: 2)'),
          'digitalRead',
        ),
        'not sure',
      );
      expect(
        _readout(
          _scene('### Scene: input-thresholds (volts: 4, board: esp32)'),
          'digitalRead',
        ),
        'too high for the pin',
      );
      expect(esp32Pins.inputLimit, lessThan(4));
    });
  });

  group('steps and do-nots', () {
    test('a safe build unplugs for every change and measures the rails at '
        'step 3', () {
      final one = _scene('### Scene: build-order');
      expect(_readout(one, 'Board'), 'unplugged');
      final three = _scene('### Scene: build-order', values: {'step': '3'});
      expect(_readout(three, 'Board'), 'plugged in');
      expect(_readout(three, 'The meter reads'), '5.00 V between the rails');
      final items = three['items'] as List;
      expect([for (final i in items) (i as Map)['mark']].take(4), [
        'done',
        'done',
        'now',
        'next',
      ]);
    });

    test('mains safety is do-nots with no values to change', () {
      final m = _scene('### Scene: mains-safety');
      expect(m['controls'], isEmpty);
      expect(m['items'], hasLength(4));
      final marks = {for (final i in m['items'] as List) (i as Map)['mark']};
      expect(marks, {'no'});
      expect(m['describe'], isNot(contains('230')));
    });
  });

  group('memory', () {
    test('the Uno\'s flash, SRAM and EEPROM, and to scale', () {
      final m = _scene('### Scene: memory-map (globals: 192)');
      expect(_readout(m, 'Flash'), '32 KB');
      expect(_readout(m, 'SRAM'), '2 KB');
      expect(_readout(m, 'EEPROM'), '1 KB');
      final rows = m['rows'] as List;
      final sram = (rows[1] as Map)['segments'] as List;
      expect((sram.first as Map)['amount'], 192);
      expect((sram.last as Map)['amount'], 2048 - 192);
      expect([for (final r in rows) (r as Map)['width']], [1.0, 1.0, 1.0]);
      final scaled = _scene(
        '### Scene: memory-map',
        values: {'scale': 'to-scale'},
      );
      expect(((scaled['rows'] as List)[1] as Map)['width'], 2048 / 32768);
    });

    test('the ESP32\'s flash, SRAM, PSRAM and settings pages', () {
      final m = _scene('### Scene: memory-map (board: esp32)');
      expect(_readout(m, 'Flash'), '4 MB');
      expect(_readout(m, 'SRAM'), '520 KB');
      expect(_readout(m, 'PSRAM'), 'none');
      expect(_readout(m, 'NVS'), '20 KB');
    });

    test('the S3 puts a big buffer in PSRAM, a small one inside, and one '
        'too big for the largest free block nowhere', () {
      final big = _scene('### Scene: psram-map (buffer: 153600)');
      expect(_readout(big, 'The buffer goes to'), 'PSRAM');
      final off = _scene(
        '### Scene: psram-map (buffer: 153600)',
        values: {'psram': 'no'},
      );
      expect(_readout(off, 'The buffer goes to'), contains('nowhere'));
      expect(_readout(off, 'PSRAM'), 'off');
      final small = _scene('### Scene: psram-map (buffer: 8192)');
      expect(_readout(small, 'The buffer goes to'), 'internal SRAM');
    });

    test('the S3 numbers are the simulator\'s own', () {
      final l = _lessons.byId['esp32_s3_c3-02']!;
      final r = runLessonCheck(l.check, circuit: l.circuit, source: l.sketch);
      expect(r.serial.replaceAll(',', ''), contains('$s3FreeHeap'));
      expect(r.serial.replaceAll(',', ''), contains('$s3LargestBlock'));
    });

    test('the settings pages fill in turn, and a page is erased only once '
        'the five are full', () {
      final full = _scene('### Scene: nvs (writes: 630)');
      expect(_readout(full, 'Most erases of a page'), '0');
      final pages = full['rows'] as List;
      final texts = {for (final p in pages) (p as Map)['text']};
      expect(texts, {'126 of 126'});
      final next = _scene('### Scene: nvs', values: {'writes': '631'});
      expect(((next['rows'] as List)[0] as Map)['note'], 'erased 1 time');
      expect(((next['rows'] as List)[1] as Map)['note'], 'never erased');
      expect(_readout(full, 'The pages last'), 'about 63 million writes');
    });

    test('an update goes into the free slot and is kept or rolled back', () {
      Map<String, Object?> at(int step, {bool confirms = true}) => _scene(
        '### Scene: ota',
        values: {'step': '$step', 'confirms': confirms ? 'yes' : 'no'},
      );
      expect(_readout(at(1), 'Running'), 'app0');
      expect(_readout(at(2), 'app1'), 'being written');
      expect(_readout(at(3), 'Boot note says'), 'app1');
      expect(_readout(at(4), 'Running'), 'app1');
      expect(_readout(at(5), 'app1'), 'kept');
      expect(_readout(at(5, confirms: false), 'Running'), 'app0');
      expect(_readout(at(5, confirms: false), 'app1'), 'rolled back');
      final sizes = [
        for (final s
            in ((at(1)['rows'] as List).single as Map)['segments'] as List)
          (s as Map)['amount'] as int,
      ];
      expect(sizes.fold(0, (a, b) => a + b), lessThanOrEqualTo(4194304));
      expect(sizes[2], 1310720);
    });
  });

  group('curves', () {
    test(
      'touch falls on the ESP32 and rises on the S3, from the simulator',
      () {
        final esp = _scene('### Scene: touch', board: 'esp32');
        expect(_readout(esp, 'Nothing on it'), '70');
        expect(_readout(esp, 'A firm touch'), '12');
        expect(_readout(esp, 'The sketch sees'), 'a touch');
        final low = _scene(
          '### Scene: touch',
          board: 'esp32',
          values: {'threshold': '15'},
        );
        expect(_readout(low, 'The sketch sees'), 'nothing');
        final s3 = _scene(
          '### Scene: touch (threshold: 150)',
          board: 'esp32s3',
        );
        expect(_readout(s3, 'Nothing on it'), '26000');
        expect(_readout(s3, 'A firm touch'), '76000');
        expect(s3['describe'], contains('39000'));
        // The same numbers touchRead gives in the simulator.
        final spec = boardById('esp32')!;
        expect(SimBoardHal.touchReading(spec, pad: true, touch: 1), 12);
      },
    );

    test('the DAC steps by 3.3 V / 256 and a 32-value sine at 0.5 ms is '
        '62.5 Hz', () {
      final steady = _scene(
        '### Scene: dac (shape: steady, value: 128)',
        board: 'esp32',
      );
      expect(_readout(steady, 'dacWrite(128)'), '1.65 V');
      expect(_readout(steady, 'One step'), '12.9 mV');
      final sine = _scene('### Scene: dac', board: 'esp32');
      expect(_readout(sine, 'Frequency'), '62.5 Hz');
      expect(sine['hideControls'], ['value']);
      final points = ((sine['series'] as List).single as Map)['points'] as List;
      expect(points, hasLength(64));
    });

    test('the signal falls 6 dB each time the distance doubles from the '
        'lesson\'s own network', () {
      final l = _lessons.byId['esp32-06']!;
      final m = _scene(
        '### Scene: rssi (at_m: 2, metres: 4)',
        circuit: l.circuit,
      );
      expect(_readout(m, 'At 2 m'), '-58 dBm');
      expect(_readout(m, 'At 4 m'), '-64 dBm, fair');
      final far = _scene(
        '### Scene: rssi (at_m: 2)',
        circuit: l.circuit,
        values: {'metres': '40'},
      );
      expect(_readout(far, 'At 40 m'), contains('about to drop'));
    });
  });

  group('drawn from the lesson\'s run', () {
    test('a trace window under a millisecond, in microseconds', () {
      final l = _lessons.byId['uno-20']!;
      final t = traceLessonPins(
        l.check,
        circuit: l.circuit,
        hex: l.hex,
        source: l.sketch,
        pins: ['D13'],
        fromUs: 0,
        toUs: 2000,
      );
      expect(t['unit'], 'us');
      expect(t['to_us'], 2000);
      final levels = ((t['pins'] as List).single as Map)['levels'] as List;
      // The first two bytes clock 16 times on SCK in the first 2 ms.
      expect(((t['pins'] as List).single as Map)['rising'], 16);
      expect(levels.every((p) => ((p as List)[0] as num) <= 2000), isTrue);
    });

    test('the SPI byte has its eight clocks, its bits on MOSI, a floating '
        'MISO and the latch round it', () {
      final l = _lessons.byId['uno-20']!;
      const line = '### Scene: spi (byte: 2, from_ms: 0, to_ms: 3500)';
      expect(
        lessonSceneTraceArgs(parseLessonSceneLine(line)!, circuit: l.circuit),
        {
          'pins': ['D13', 'D11', 'D12', 'D10'],
          'from_ms': 0,
          'to_ms': 3500,
          'spi': 2,
        },
      );
      final trace = _traceFor(l, line);
      final pins = {
        for (final p in trace['pins'] as List) (p as Map)['pin']: p,
      };
      expect(pins['D13']!['rising'], 8);
      expect(pins['D12']!['start'], -1);
      // The latch falls before the byte and rises after it.
      expect(pins['D10']!['rising'], 1);
      final m = _scene(line, circuit: l.circuit, trace: trace);
      expect(_readout(m, 'Sent on MOSI'), '0xFF = 11111111');
      expect(_readout(m, 'Clock'), '1 MHz, mode 0, highest bit first');
      expect(_readout(m, 'Back on MISO'), 'floating, so 0xFF');
      expect(m['lanes'], hasLength(4));
      // Byte 3 is the next pattern, 10101010.
      final third = _scene(
        '### Scene: spi (byte: 3, to_ms: 3500)',
        circuit: l.circuit,
        trace: _traceFor(l, '### Scene: spi (byte: 3, to_ms: 3500)'),
      );
      expect(_readout(third, 'Sent on MOSI'), '0xAA = 10101010');
      final none = _traceFor(l, '### Scene: spi (byte: 99, to_ms: 3500)');
      expect(none['problem'], contains('no byte 99'));
    });

    test(
      'a WS2812 frame shows one LED\'s 24 bits from what the sketch sent',
      () {
        final l = _lessons.byId['esp32_s3_c3-03']!;
        const line = '### Scene: ws2812 (pin: GPIO38, frame: 2)';
        final m = _scene(
          line,
          board: l.board,
          circuit: l.circuit,
          trace: _traceFor(l, line),
        );
        // The second frame is green at 40.
        expect(_readout(m, 'Sent as'), 'G 0x28, R 0x00, B 0x00');
        expect(_readout(m, 'LED 1'), startsWith('#002800'));
        final levels = ((m['lanes'] as List).single as Map)['levels'] as List;
        // 24 bits, each a rise and a fall.
        expect(levels, hasLength(1 + 48));
        // A 1 is high 0.8 us and a 0 is high 0.4 us, at 1.25 us a bit.
        final widths = [
          for (var i = 1; i < levels.length; i += 2)
            ((levels[i + 1] as List)[0] as num) -
                ((levels[i] as List)[0] as num),
        ];
        expect(widths.where((w) => (w - 0.8).abs() < 1e-9), hasLength(2));
        expect(widths.where((w) => (w - 0.4).abs() < 1e-9), hasLength(22));
      },
    );

    test('a strip on a compiled program records its frames too', () {
      const circuit =
          'format: 1\nboard: uno\nparts:\n'
          '  - {id: strip, kind: led_strip, props: {count: 1}}\n'
          'nets:\n  - [board.D6, strip.din]\n  - [board.5V, strip.vcc]\n'
          '  - [board.GND, strip.gnd]\n';
      expect(ws2812Pin(null, circuit), 'D6');
    });

    test('the GATT table is the board\'s own from the run', () {
      final l = _lessons.byId['esp32-09']!;
      final trace = _traceFor(l, '### Scene: gatt');
      final m = _scene('### Scene: gatt', board: l.board, trace: trace);
      expect(_readout(m, 'Name'), 'Den Button');
      expect(_readout(m, 'Characteristics'), '2');
      final props = [
        for (final n in m['nodes'] as List)
          if ((n as Map)['kind'] == 'characteristic')
            (n['props'] as List).join(' '),
      ];
      expect(props, containsAll(['read write', 'read notify']));
      expect(_scene('### Scene: gatt')['pending'], isTrue);
    });

    test('every scene drawn from a lesson\'s run draws with no problem', () {
      var count = 0;
      for (final l in _lessons.lessons) {
        for (final md in l.sections.values) {
          for (final line in lessonSceneLinesIn(md)) {
            final s = parseLessonSceneLine(line)!;
            if (s.kind == 'timing' || !lessonSceneKinds[s.kind]!.needsLesson) {
              continue;
            }
            count++;
            final m = _scene(
              line,
              board: l.board,
              circuit: l.circuit,
              trace: _traceFor(l, line),
            );
            expect(m['problem'], isNull, reason: '${l.id}: $line');
            expect(m['pending'], isNot(true), reason: '${l.id}: $line');
          }
        }
      }
      expect(count, greaterThanOrEqualTo(3));
    });

    test('every new kind is placed in a lesson', () {
      final placed = {
        for (final l in _lessons.lessons)
          for (final md in l.sections.values)
            for (final s in lessonScenesIn(md)) s.kind,
      };
      expect(placed, containsAll(_newKinds));
    });
  });

  group('a DIP chip straddles the channel', () {
    test('every lesson and exercise circuit passes the rule', () {
      final issues = validateLessons(_lessons, requireHex: false);
      expect(issues.where((i) => i.message.contains('DIP')), isEmpty);
    });

    test('uno-20\'s 74HC595 sits in rows e and f, and every LED lights on '
        'the all-on pattern', () {
      final l = _lessons.byId['uno-20']!;
      final c = loadCircuit(l.circuit).orThrow;
      expect(dipStraddleProblems(c), isEmpty);
      final doc = benchFromCircuit(c);
      final holes = doc.seatsOf(doc.part('sr')!).values.toSet();
      expect({for (final h in holes) h![0]}, {'e', 'f'});
      final sim = Simulation(c, hex: l.hex);
      // The first pattern, all on, is latched by 300 ms.
      sim.runFor(const Duration(milliseconds: 300));
      for (var i = 0; i < 8; i++) {
        final ma = sim.partState('led$i')['current_ma'] as num;
        expect(ma, greaterThan(2), reason: 'led$i');
      }
      expect(sim.problems.where((p) => p.severity == Severity.danger), isEmpty);
      sim.dispose().ignore();
    });

    test('a chip in one row, or across the wrong rows, fails', () {
      String circuit(String seat) =>
          'format: 1\nboard: uno\nlayout: {breadboard: full}\nparts:\n'
          '  - {id: sr, kind: shift_register_74hc595, seat: {$seat}}\n';
      // Pins 1 to 8 in row c and the rest in row f: two pins share each
      // strip of the top half's columns, so the seat does not even fit.
      final wrong = loadCircuit(
        circuit(
          'q1: c1, q2: c2, q3: c3, q4: c4, q5: c5, q6: c6, q7: c7, gnd: c8, '
          'q7s: f8, srclr: f7, srclk: f6, rclk: f5, oe: f4, ser: f3, q0: f2, '
          'vcc: f1',
        ),
      );
      expect(wrong.ok, isFalse);
      final right = loadCircuit(
        circuit(
          'q1: f1, q2: f2, q3: f3, q4: f4, q5: f5, q6: f6, q7: f7, gnd: f8, '
          'q7s: e8, srclr: e7, srclk: e6, rclk: e5, oe: e4, ser: e3, q0: e2, '
          'vcc: e1',
        ),
      ).orThrow;
      expect(dipStraddleProblems(right), isEmpty);
      // A chip on a breadboard with no seat is laid out across the channel.
      final laid = loadCircuit(
        'format: 1\nboard: uno\nlayout: {breadboard: half}\nparts:\n'
        '  - {id: sr, kind: shift_register_74hc595}\n'
        'nets:\n  - [board.5V, sr.vcc, sr.srclr]\n  - [board.GND, sr.gnd, sr.oe]\n'
        '  - [board.D11, sr.ser]\n',
      ).orThrow;
      expect(dipStraddleProblems(laid), isEmpty);
    });

    test('a 16-pin DIP seated in row a alone is a validation issue', () {
      // The old uno-20 layout: all sixteen pins along row a.
      final files = {...builtInLessonFiles};
      const path = 'uno/20-spi-shift-register/circuit.yaml';
      files[path] =
          'format: 1\nboard: uno\nlayout: {breadboard: full, board: left}\n'
          'parts:\n'
          '  - {id: sr, kind: shift_register_74hc595, at: {x: 3, y: 0}, rot: 90}\n';
      final set = LessonSet.read(files);
      final issues = validateLessons(set, requireHex: false);
      expect(
        issues.where((i) => i.message.contains('A DIP chip straddles')),
        isNotEmpty,
      );
    });
  });
}
