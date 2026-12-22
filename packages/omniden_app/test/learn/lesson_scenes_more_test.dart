import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/learn/illustrations/lesson_scene.dart';
import 'package:omniden_app/ui/learn/lesson_text.dart';
import 'package:omniden_engine/omniden_engine.dart';

import '../fake_engine.dart';
import '../screen_harness.dart';
import 'scene_runs.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

/// [markdown] in a lesson's scope, as a section shows it.
Future<void> _pump(
  WidgetTester tester,
  String markdown, {
  FakeEngine? engine,
  bool reduced = false,
  String board = 'uno',
  String lesson = 'uno-02',
  String? circuit,
  double textScale = 1,
}) => pumpScreen(
  tester,
  engine ?? FakeEngine(),
  MediaQuery(
    data: MediaQueryData(
      disableAnimations: reduced,
      textScaler: TextScaler.linear(textScale),
      size: const Size(412, 2400),
    ),
    child: LessonSceneScope(
      lesson: lesson,
      board: board,
      circuit: circuit ?? 'format: 1\nboard: $board\n',
      child: Scaffold(
        body: SingleChildScrollView(child: LessonMarkdown(markdown)),
      ),
    ),
  ),
);

/// The text of [kind]'s readout called [label].
String _readout(WidgetTester tester, String kind, String label) {
  for (var i = 0; i < 8; i++) {
    final f = find.descendant(
      of: _key('scene-readout-$kind-$i'),
      matching: find.byType(Text),
    );
    if (f.evaluate().isEmpty) break;
    final text = tester.widget<Text>(f).textSpan!.toPlainText();
    if (text.startsWith('$label  ')) return text.substring(label.length + 2);
  }
  throw StateError('$kind has no readout $label');
}

Future<void> _slide(
  WidgetTester tester,
  String kind,
  String name,
  double dx,
) async {
  final slider = find.descendant(
    of: _key('scene-control-$kind-$name'),
    matching: find.byType(GestureDetector),
  );
  await tester.drag(slider.first, Offset(dx, 0));
  await tester.pumpAndSettle();
}

/// Each new scene on the board its lesson draws it for.
const _lines = {
  'resistor-bands': ('### Scene: resistor-bands (ohms: 10k)', 'uno'),
  'meter': ('### Scene: meter (measure: volts)', 'uno'),
  'build-order': ('### Scene: build-order (step: 1)', 'uno'),
  'mains-safety': ('### Scene: mains-safety', 'uno'),
  'memory-map': ('### Scene: memory-map (globals: 192)', 'uno'),
  'psram-map': ('### Scene: psram-map (buffer: 153600)', 'esp32s3'),
  'supply-budget': (
    '### Scene: supply-budget (loads: Uno=50 servo=250, count: 2)',
    'uno',
  ),
  'input-thresholds': ('### Scene: input-thresholds (volts: 3.3)', 'uno'),
  'touch': ('### Scene: touch (threshold: 67)', 'esp32'),
  'dac': ('### Scene: dac (shape: sine)', 'esp32'),
  'rssi': ('### Scene: rssi (at_m: 2, metres: 10)', 'esp32'),
  'nvs': ('### Scene: nvs (writes: 630)', 'esp32'),
  'ota': ('### Scene: ota (step: 1)', 'esp32'),
};

void main() {
  group('the new scenes', () {
    testWidgets('each says what it shows to a screen reader, in the '
        'engine\'s words', (tester) async {
      for (final MapEntry(key: kind, value: (line, board)) in _lines.entries) {
        await _pump(tester, line, board: board);
        final describe =
            lessonSceneModel(
                  parseLessonSceneLine(line)!,
                  board: board,
                  circuit: 'format: 1\nboard: $board\n',
                )['describe']!
                as String;
        expect(
          tester.getSemantics(_key('scene-canvas-$kind')),
          matchesSemantics(label: describe, isImage: true, isLiveRegion: true),
          reason: kind,
        );
        expect(_key('scene-paint-$kind'), findsOneWidget, reason: kind);
      }
    });

    testWidgets('each draws at 200 % text with no overflow, and a reduced-'
        'motion device gets the still', (tester) async {
      for (final MapEntry(key: kind, value: (line, board)) in _lines.entries) {
        await _pump(tester, line, board: board, reduced: true, textScale: 2);
        expect(tester.takeException(), isNull, reason: kind);
        expect(_key('scene-paint-$kind'), findsOneWidget, reason: kind);
        expect(_key('scene-play-$kind'), findsNothing, reason: kind);
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.binding.hasScheduledFrame, isFalse, reason: kind);
      }
    });

    testWidgets('the touch and DAC curves play once with Play to run again, '
        'and rest on the still', (tester) async {
      for (final kind in ['touch', 'dac']) {
        final (line, board) = _lines[kind]!;
        await _pump(tester, line, board: board);
        expect(_key('scene-play-$kind'), findsOneWidget, reason: kind);
        expect(tester.binding.hasScheduledFrame, isFalse, reason: kind);
        await tester.tap(_key('scene-play-$kind'));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.binding.hasScheduledFrame, isTrue, reason: kind);
        await tester.pumpAndSettle();
      }
    });
  });

  group('the controls move the labels', () {
    testWidgets('bands, meter and build order', (tester) async {
      await _pump(tester, _lines['resistor-bands']!.$1);
      expect(
        _readout(tester, 'resistor-bands', 'Bands'),
        'brown black orange gold',
      );
      await tester.tap(find.text('5'));
      await tester.pumpAndSettle();
      expect(
        _readout(tester, 'resistor-bands', 'Bands'),
        'brown black black red gold',
      );

      await _pump(tester, _lines['meter']!.$1);
      expect(_readout(tester, 'meter', 'Red lead'), 'V Ohm socket');
      await tester.tap(find.text('amps'));
      await tester.pumpAndSettle();
      expect(_readout(tester, 'meter', 'Red lead'), 'mA socket');
      expect(
        tester.getSemantics(_key('scene-canvas-meter')).label,
        contains('in the mA socket'),
      );
      await tester.tap(find.text('ohms'));
      await tester.pumpAndSettle();
      expect(_readout(tester, 'meter', 'Power'), 'off');

      await _pump(tester, _lines['build-order']!.$1);
      expect(_readout(tester, 'build-order', 'Step'), '1 of 7');
      await _slide(tester, 'build-order', 'step', 2000);
      expect(_readout(tester, 'build-order', 'Step'), '7 of 7');
      expect(_readout(tester, 'build-order', 'Board'), 'plugged in');
    });

    testWidgets('mains safety has nothing to change', (tester) async {
      await _pump(tester, _lines['mains-safety']!.$1);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('scene-control-'),
        ),
        findsNothing,
      );
      expect(find.textContaining('230'), findsNothing);
    });

    testWidgets('memory, PSRAM, the budget and the thresholds', (tester) async {
      await _pump(tester, _lines['memory-map']!.$1);
      await tester.tap(find.text('to-scale'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(_key('scene-canvas-memory-map')).label,
        contains('a sixteenth of the flash'),
      );

      await _pump(tester, _lines['psram-map']!.$1, board: 'esp32s3');
      expect(_readout(tester, 'psram-map', 'The buffer goes to'), 'PSRAM');
      await tester.tap(_key('scene-control-psram-map-psram'));
      await tester.pumpAndSettle();
      expect(
        _readout(tester, 'psram-map', 'The buffer goes to'),
        contains('nowhere'),
      );

      await _pump(tester, _lines['supply-budget']!.$1);
      expect(_readout(tester, 'supply-budget', 'Over by'), '50 mA');
      await _slide(tester, 'supply-budget', 'count', -2000);
      expect(_readout(tester, 'supply-budget', 'Left'), '450 mA');

      await _pump(tester, _lines['input-thresholds']!.$1);
      expect(_readout(tester, 'input-thresholds', 'digitalRead'), 'HIGH');
      await _slide(tester, 'input-thresholds', 'volts', -2000);
      expect(_readout(tester, 'input-thresholds', 'digitalRead'), 'LOW');
    });

    testWidgets('touch, the DAC and the signal', (tester) async {
      await _pump(tester, _lines['touch']!.$1, board: 'esp32');
      expect(_readout(tester, 'touch', 'The sketch sees'), 'a touch');
      await tester.tap(_key('scene-control-touch-touched'));
      await tester.pumpAndSettle();
      expect(_readout(tester, 'touch', 'The sketch sees'), 'nothing');

      await _pump(tester, _lines['dac']!.$1, board: 'esp32');
      expect(_key('scene-control-dac-value'), findsNothing);
      await tester.tap(find.text('steady'));
      await tester.pumpAndSettle();
      expect(_readout(tester, 'dac', 'dacWrite(128)'), '1.65 V');
      expect(_key('scene-control-dac-value'), findsOneWidget);

      await _pump(tester, _lines['rssi']!.$1, board: 'esp32');
      expect(_readout(tester, 'rssi', 'At 10 m'), startsWith('-69 dBm'));
      await _slide(tester, 'rssi', 'metres', 2000);
      expect(_readout(tester, 'rssi', 'At 100 m'), contains('about to drop'));
    });

    testWidgets('the settings pages and the update slots', (tester) async {
      await _pump(tester, _lines['nvs']!.$1, board: 'esp32');
      expect(_readout(tester, 'nvs', 'Most erases of a page'), '0');
      await _slide(tester, 'nvs', 'writes', 2000);
      expect(_readout(tester, 'nvs', 'Writes'), '3,000');
      expect(_readout(tester, 'nvs', 'Most erases of a page'), '4');

      await _pump(tester, _lines['ota']!.$1, board: 'esp32');
      expect(_readout(tester, 'ota', 'Running'), 'app0');
      await tester.tap(_key('scene-control-ota-confirms'));
      await tester.pumpAndSettle();
      await _slide(tester, 'ota', 'step', 2000);
      expect(_readout(tester, 'ota', 'app1'), 'rolled back');
      await tester.tap(_key('scene-control-ota-confirms'));
      await tester.pumpAndSettle();
      expect(_readout(tester, 'ota', 'app1'), 'kept');
    });
  });

  group('the scenes drawn from the lesson\'s run', () {
    testWidgets('ask learn.trace for what the engine says, and draw the '
        'real run', (tester) async {
      for (final MapEntry(key: kind, value: run) in sceneRuns.entries) {
        final engine = run.answer(FakeEngine());
        await _pump(
          tester,
          run.line,
          engine: engine,
          board: run.l.board,
          lesson: run.lesson,
          circuit: run.l.circuit,
        );
        final ask = lessonSceneTraceArgs(
          parseLessonSceneLine(run.line)!,
          board: run.l.board,
          circuit: run.l.circuit,
        )!;
        expect(engine.callsOf('learn.trace').single.$2, {
          'id': run.lesson,
          ...ask,
        }, reason: kind);
        expect(_key('scene-paint-$kind'), findsOneWidget, reason: kind);
        final describe =
            lessonSceneModel(
                  parseLessonSceneLine(run.line)!,
                  board: run.l.board,
                  circuit: run.l.circuit,
                  lessonTrace: run.trace,
                )['describe']!
                as String;
        expect(
          tester.getSemantics(_key('scene-canvas-$kind')).label,
          describe,
          reason: kind,
        );
      }
      expect(_readout(tester, 'gatt', 'Name'), 'Den Button');
    });

    testWidgets('the SPI byte and the WS2812 frame read their values', (
      tester,
    ) async {
      final spi = sceneRuns['spi']!;
      await _pump(
        tester,
        spi.line,
        engine: spi.answer(FakeEngine()),
        lesson: spi.lesson,
        circuit: spi.l.circuit,
      );
      expect(_readout(tester, 'spi', 'Sent on MOSI'), '0xFF = 11111111');
      expect(_readout(tester, 'spi', 'Back on MISO'), 'floating, so 0xFF');
      final ws = sceneRuns['ws2812']!;
      await _pump(
        tester,
        ws.line,
        engine: ws.answer(FakeEngine()),
        board: ws.l.board,
        lesson: ws.lesson,
        circuit: ws.l.circuit,
        textScale: 2,
        reduced: true,
      );
      expect(tester.takeException(), isNull);
      expect(_readout(tester, 'ws2812', 'Sent as'), 'G 0x00, R 0x28, B 0x00');
    });

    testWidgets('while the lesson runs, a scene says so', (tester) async {
      final engine = FakeEngine();
      engine.answerers['learn.trace'] = (_) => {
        'ok': false,
        'error': {'code': 'unsupported', 'message': 'no run'},
      };
      await _pump(tester, '### Scene: gatt', engine: engine, board: 'esp32');
      expect(_key('scene-pending-gatt'), findsOneWidget);
    });
  });
}
