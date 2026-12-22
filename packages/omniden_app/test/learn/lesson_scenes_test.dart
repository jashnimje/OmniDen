import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/learn/illustrations/lesson_scene.dart';
import 'package:omniden_app/ui/learn/illustrations/scene_canvas.dart';
import 'package:omniden_app/ui/learn/lesson_text.dart';
import 'package:omniden_engine/omniden_engine.dart';

import '../fake_engine.dart';
import '../screen_harness.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

const _circuit =
    'format: 1\nboard: uno\nparts:\n'
    '  - {id: r1, kind: resistor, props: {ohms: 220}}\n'
    '  - {id: led1, kind: led}\n'
    'nets:\n  - [board.D9, r1.a]\n  - [r1.b, led1.anode]\n'
    '  - [led1.cathode, board.GND]\n';

/// [markdown] in a lesson's scope, as a section shows it.
Future<void> _pump(
  WidgetTester tester,
  String markdown, {
  FakeEngine? engine,
  bool reduced = false,
  String board = 'uno',
  double textScale = 1,
}) => pumpScreen(
  tester,
  engine ?? FakeEngine(),
  MediaQuery(
    data: MediaQueryData(
      disableAnimations: reduced,
      textScaler: TextScaler.linear(textScale),
      size: const Size(412, 2000),
    ),
    child: LessonSceneScope(
      lesson: 'uno-02',
      board: board,
      circuit: board == 'uno' ? _circuit : 'format: 1\nboard: $board\n',
      child: Scaffold(
        body: SingleChildScrollView(child: LessonMarkdown(markdown)),
      ),
    ),
  ),
);

String _readout(WidgetTester tester, String kind, int i) {
  final rich = tester.widget<Text>(
    find.descendant(
      of: _key('scene-readout-$kind-$i'),
      matching: find.byType(Text),
    ),
  );
  return rich.textSpan!.toPlainText();
}

void main() {
  group('a scene in a lesson', () {
    testWidgets('draws where its line is, with its values and a sentence '
        'for a screen reader', (tester) async {
      await _pump(
        tester,
        'Before.\n\n### Scene: divider (r1: 10k, r2: 4k7)\n\nAfter.',
      );
      expect(_key('scene-divider-0'), findsOneWidget);
      expect(_key('scene-paint-divider'), findsOneWidget);
      // The line itself is not shown as a heading.
      expect(find.textContaining('### Scene'), findsNothing);
      expect(find.text('Scene: divider (r1: 10k, r2: 4k7)'), findsNothing);
      final before = tester.getTopLeft(find.text('Before.')).dy;
      final scene = tester.getTopLeft(_key('scene-divider-0')).dy;
      final after = tester.getTopLeft(find.text('After.')).dy;
      expect(before < scene && scene < after, isTrue);
      expect(_readout(tester, 'divider', 0), contains('1.60 V'));
      final describe =
          lessonSceneModel(
                parseLessonSceneLine('### Scene: divider (r1: 10k, r2: 4k7)')!,
              )['describe']!
              as String;
      expect(
        tester.getSemantics(_key('scene-canvas-divider')),
        matchesSemantics(label: describe, isImage: true, isLiveRegion: true),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('its labels follow the controls', (tester) async {
      await _pump(tester, '### Scene: pull (mode: up)');
      expect(_readout(tester, 'pull', 0), contains('HIGH'));
      await tester.tap(_key('scene-control-pull-pressed'));
      await tester.pumpAndSettle();
      expect(_readout(tester, 'pull', 0), contains('LOW'));
      await tester.tap(find.text('none'));
      await tester.pumpAndSettle();
      await tester.tap(_key('scene-control-pull-pressed'));
      await tester.pumpAndSettle();
      expect(_readout(tester, 'pull', 0), contains('floating'));
    });

    testWidgets('a slider changes the value, and the sum and the sentence '
        'follow', (tester) async {
      await _pump(tester, '### Scene: ohms-law (volts: 5, ohms: 1k)');
      expect(find.text('I = 5.00 V / 1 k Ohm = 5.0 mA'), findsOneWidget);
      final slider = find.descendant(
        of: _key('scene-control-ohms-law-volts'),
        matching: find.byType(GestureDetector),
      );
      // To the left end: 0 V.
      await tester.drag(slider.first, const Offset(-2000, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('= 0 mA'), findsOneWidget);
      expect(
        tester.getSemantics(_key('scene-canvas-ohms-law')).label,
        contains('0 mA'),
      );
    });

    testWidgets('a breadboard lights the strip of the hole tapped', (
      tester,
    ) async {
      await _pump(tester, '### Scene: breadboard (hole: a5)');
      expect(_readout(tester, 'breadboard', 0), contains('a5'));
      final paint = _key('scene-paint-breadboard');
      final box = tester.getRect(paint);
      // The tenth column, row j: the board is centred, 14 dp a hole.
      final size = box.size;
      Offset? at;
      for (var x = 0.0; x < size.width && at == null; x += 2) {
        for (var y = 0.0; y < size.height && at == null; y += 2) {
          if (breadboardHoleAt({'columns': 30}, size, Offset(x, y)) == 'j10') {
            at = Offset(x, y);
          }
        }
      }
      await tester.tapAt(box.topLeft + at!);
      await tester.pumpAndSettle();
      expect(_readout(tester, 'breadboard', 0), contains('j10'));
    });

    testWidgets('it plays once and comes to rest, with Play to run it again, '
        'and a reduced-motion device gets the still', (tester) async {
      await _pump(tester, '### Scene: loop');
      expect(_key('scene-play-loop'), findsOneWidget);
      // pumpAndSettle finished, so nothing moves for ever.
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.tap(_key('scene-play-loop'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();

      await _pump(tester, '### Scene: loop', reduced: true);
      expect(_key('scene-paint-loop'), findsOneWidget);
      expect(_key('scene-play-loop'), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every kind draws at 200 % text with no overflow', (
      tester,
    ) async {
      for (final kind in lessonSceneKinds.keys) {
        if (kind == 'timing') continue;
        await _pump(
          tester,
          '### Scene: $kind',
          board: kind == 'pinout' || kind == 'cores' ? 'esp32' : 'uno',
          reduced: true,
          textScale: 2,
        );
        expect(_key('scene-$kind-0'), findsOneWidget, reason: kind);
        expect(tester.takeException(), isNull, reason: kind);
        final label = tester.getSemantics(_key('scene-canvas-$kind')).label;
        expect(label, isNotEmpty, reason: kind);
      }
    });

    testWidgets('a timing scene draws the lesson\'s run from learn.trace', (
      tester,
    ) async {
      final engine = FakeEngine();
      engine.answerers['learn.trace'] = (a) => {
        'ok': true,
        'from_ms': 0,
        'to_ms': 2000,
        'pins': [
          {
            'pin': 'D9',
            'start': 0,
            'levels': [
              [0, 0],
              [500, 1],
              [1000, 0],
            ],
            'rising': 1,
            'duty': 0.25,
          },
        ],
      };
      await _pump(
        tester,
        '### Scene: timing (pins: D9, to_ms: 2000)',
        engine: engine,
      );
      expect(engine.callsOf('learn.trace').single.$2, {
        'id': 'uno-02',
        'pins': ['D9'],
        'from_ms': 0,
        'to_ms': 2000,
      });
      expect(_key('scene-paint-timing'), findsOneWidget);
      expect(
        _readout(tester, 'timing', 0),
        contains('1 rising edge, high 25 %'),
      );
    });
  });
}
