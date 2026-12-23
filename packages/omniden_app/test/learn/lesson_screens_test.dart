import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/learn/learn_data.dart';
import 'package:omniden_app/ui/learn/learn_page.dart';
import 'package:omniden_app/ui/learn/lesson_page.dart';
import 'package:omniden_app/ui/learn/code_view.dart';
import 'package:omniden_app/ui/learn/lesson_text.dart';
import 'package:omniden_app/ui/shell/links.dart';
import 'package:omniden_app/ui/simulator/circuit_view.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:omniden_engine/omniden_engine.dart';

import '../fake_engine.dart';
import '../screen_harness.dart';

/// Every reply these screens read, taken from a real engine before the
/// tests run, so the screens see exactly what `learn.*` sends.
late Map<String, Object?> listReply;
final showReplies = <String, Map<String, Object?>>{};
final wiringReplies = <String, Map<String, Object?>>{};
final exerciseWiring = <String, Map<String, Object?>>{};
late Map<String, Object?> passReply;
late Map<String, Object?> failReply;
late Map<String, Object?> exerciseFailReply;
late Map<String, Object?> exercisePassReply;
late Map<String, Object?> doneReply;
late List<int> doneAnswers;
late List<int> rightAnswers;

FakeEngine _engine() {
  final e = FakeEngine();
  e.answers['learn.list'] = listReply;
  e.answerers['learn.show'] = (a) => showReplies['${a['id']}']!;
  e.answerers['learn.wiring'] = (a) => wiringReplies['${a['id']}']!;
  e.answers['board.ports'] = {'ok': true, 'ports': <String>[]};
  return e;
}

Future<void> _pumpLesson(
  WidgetTester tester,
  FakeEngine engine,
  String id, {
  Brightness brightness = Brightness.dark,
}) => pumpScreen(
  tester,
  engine,
  LessonPage(id: id),
  brightness: brightness,
  overrides: [
    learnSimHostProvider.overrideWithValue(LocalSimHost.new),
    flashRouteProvider.overrideWithValue(FlashRoute.phone),
  ],
);

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, String key) async {
  await _reach(tester, _key(key));
  await tester.ensureVisible(_key(key));
  await tester.pumpAndSettle();
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
}

/// Scrolls the page down until [f] is built.
Future<void> _reach(WidgetTester tester, Finder f) async {
  if (f.evaluate().isNotEmpty) return;
  // From the top, so it is found wherever it is.
  tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(
    f,
    400,
    maxScrolls: 200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

/// Takes the page down so no simulator timer outlives the test.
Future<void> _done(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(() async {
    final home = await Directory.systemTemp.createTemp('omni_learn_app');
    final engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
    );
    Future<Map<String, Object?>> call(String c, Map<String, Object?> a) async {
      final r = await engine.handle(c, a);
      expect(r['ok'], isTrue, reason: '$c $a: $r');
      return r;
    }

    await call('learn.kit', {
      'have': ['led', 'button'],
    });
    listReply = await call('learn.list', const {});
    for (final t in listReply['tracks']! as List) {
      for (final l in (t as Map)['lessons'] as List) {
        final id = '${(l as Map)['id']}';
        showReplies[id] = await call('learn.show', {'id': id, 'program': true});
        wiringReplies[id] = await call('learn.wiring', {'id': id});
      }
    }
    for (final n in [1, 2, 3]) {
      exerciseWiring['foundations-04 $n'] = await call('learn.wiring', {
        'id': 'foundations-04',
        'exercise': n,
      });
    }
    final sketch =
        ((showReplies['uno-06']!['lesson']! as Map)['sketch'])! as String;
    passReply = await call('learn.verify', {'id': 'uno-06'});
    failReply = await call('learn.verify', {
      'id': 'uno-06',
      'source': sketch.replaceFirst('pressed ? HIGH : LOW', 'HIGH'),
    });
    exerciseFailReply = await call('learn.verify', {
      'id': 'uno-06',
      'exercise': 1,
      'source': sketch,
    });
    exercisePassReply = await call('learn.verify', {
      'id': 'uno-06',
      'exercise': 1,
      'source': sketch.replaceFirst(
        'pressed ? HIGH : LOW',
        'pressed ? LOW : HIGH',
      ),
    });
    final answered = await call('learn.show', {
      'id': 'uno-06',
      'answers': true,
    });
    rightAnswers = [
      for (final q in (answered['lesson']! as Map)['quiz'] as List)
        (q as Map)['answer'] as int,
    ];
    // Two right and the last one wrong.
    doneAnswers = [rightAnswers[0], rightAnswers[1], (rightAnswers[2] + 1) % 3];
    doneReply = await call('learn.done', {'id': 'uno-06', 'quiz': doneAnswers});
    await engine.close();
    await home.delete(recursive: true);
  });

  test('lesson and track links read back as they were written', () {
    for (final path in [
      '/make/learn/uno-06',
      '/make/learn/uno-06/wire',
      '/make/learn/uno-06/simulate/go',
      '/make/learn/track/uno',
    ]) {
      expect(ShellLink.parse(path)?.location, path, reason: path);
    }
    final go = ShellLink.parse('/make/learn/uno-06/simulate/go')! as LessonLink;
    expect((go.id, go.section, go.go), ('uno-06', 'simulate', true));
    expect(LessonSection.named('try-it'), LessonSection.tryIt);
  });

  group('the learn list', () {
    testWidgets('lists the tracks in order with progress and continues to '
        'the next lesson', (tester) async {
      final engine = _engine();
      await pumpScreen(tester, engine, const LearnPage());
      expect(_key('learn-track-foundations'), findsOneWidget);
      expect(_key('learn-track-uno'), findsOneWidget);
      final foundations = tester.getTopLeft(_key('learn-track-foundations'));
      final uno = tester.getTopLeft(_key('learn-track-uno'));
      expect(foundations.dy, lessThan(uno.dy));
      expect(
        tester.widget<Text>(_key('learn-track-count-uno')).data,
        '21 lessons',
      );
      final next = LearnList(listReply).nextLesson!;
      expect(
        find.descendant(
          of: _key('learn-continue-card'),
          matching: find.text(next.title),
        ),
        findsOneWidget,
      );
      await tester.tap(_key('learn-continue'));
      await tester.pumpAndSettle();
      expect(find.byType(LessonPage), findsOneWidget);
      expect(engine.callsOf('learn.show').last.$2, {
        'id': next.id,
        'program': true,
      });
      await _done(tester);
    });

    testWidgets('a track lists its lessons with done and next marked', (
      tester,
    ) async {
      final engine = _engine();
      // The first two Uno lessons done, so the third is next.
      final list = {
        ...listReply,
        'tracks': [
          for (final t in listReply['tracks']! as List)
            {
              ...(t as Map).cast<String, Object?>(),
              if (t['id'] == 'uno') 'done': 2,
              'lessons': [
                for (final l in t['lessons'] as List)
                  {
                    ...(l as Map).cast<String, Object?>(),
                    if (l['id'] == 'uno-01' || l['id'] == 'uno-02')
                      'state': 'done',
                    // Every shipped lesson simulates now; a lesson whose
                    // part has no model still shows it.
                    if (l['id'] == 'uno-10') ...{
                      'needs': ['pir'],
                      'simulates': false,
                    },
                  },
              ],
            },
        ],
      };
      engine.answers['learn.list'] = list;
      await pumpScreen(tester, engine, const TrackPage(id: 'uno'));
      expect(find.text('2 of 21 lessons done'), findsOneWidget);
      final done = tester.getSemantics(_key('learn-lesson-uno-01'));
      expect(done.label, contains('done'));
      final next = tester.getSemantics(_key('learn-lesson-uno-03'));
      expect(next.label, contains('next'));
      expect(
        find.descendant(
          of: _key('learn-lesson-uno-10'),
          matching: find.textContaining('Simulator lacks a part'),
        ),
        findsOneWidget,
      );
      expect(find.text('Continue with lesson 3'), findsOneWidget);
    });
  });

  group('the lesson page', () {
    testWidgets('shows the seven sections in order, with the goal, the '
        'parts had or missing, and the deeper idea collapsed', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      final order = [
        for (final s in LessonSection.values) _key('lesson-section-${s.name}'),
      ];
      var last = -1.0;
      for (final (i, f) in order.indexed) {
        await _reach(tester, f);
        await tester.pumpAndSettle();
        expect(f, findsOneWidget, reason: LessonSection.values[i].title);
        final y =
            tester.getTopLeft(f).dy +
            tester
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .pixels;
        expect(y, greaterThan(last), reason: LessonSection.values[i].title);
        last = y;
      }
      await tester.scrollUntilVisible(
        _key('lesson-goal'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text(
          'Read a push button on pin 2 and light the LED on pin 9 while it '
          'is held.',
        ),
        // The whole page is built now, so the goal also shows further down.
        findsWidgets,
      );
      // The kit has an LED and a button but no resistor.
      expect(find.text('You have it. Tap if you do not'), findsNWidgets(2));
      expect(find.text('Missing. Tap when you have one'), findsOneWidget);
      // The habits from real building show in front, in their own card.
      await tester.scrollUntilVisible(
        _key('lesson-good-practice'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: _key('lesson-good-practice'),
          matching: find.textContaining('pull-up or a pull-down'),
        ),
        findsOneWidget,
      );
      // The deeper idea and the datasheet stay behind a tap.
      expect(_key('lesson-datasheet'), findsNothing);
      await tester.ensureVisible(find.text('The deeper idea'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The deeper idea'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        _key('lesson-datasheet'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(_key('lesson-datasheet'), findsOneWidget);
      await _done(tester);
    });

    testWidgets('the wiring steps light one run at a time', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      await _reach(tester, _key('lesson-wire-steps'));
      expect(find.text('pin 2 -> Button -> GND'), findsOneWidget);
      expect(
        find.text('pin 9 -> 220 Ohm resistor -> Red LED long leg'),
        findsOneWidget,
      );
      await _tap(tester, 'lesson-wire-next');
      expect(find.text('Step 1 of 3: pin 2 -> Button -> GND'), findsOneWidget);
      // Each step's picture draws only the wires built so far.
      Set<int>? built() =>
          tester.widget<CircuitView>(find.byType(CircuitView).first).builtNets;
      final first = built();
      expect(first, isNotNull);
      expect(first, isNotEmpty);
      // Next sits under the breadboard, so the wire it lights is in view.
      final drawing = tester.getRect(find.byType(CircuitView).first);
      final next = tester.getRect(_key('lesson-wire-next'));
      expect(next.top, greaterThan(drawing.bottom));
      expect(next.top - drawing.bottom, lessThan(80));
      await _tap(tester, 'lesson-wire-next');
      expect(
        find.text('Step 2 of 3: pin 9 -> 220 Ohm resistor -> Red LED long leg'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(_key('lesson-wire-step-1')),
        isSemantics(isSelected: true),
      );
      expect(built()!.containsAll(first!), isTrue);
      expect(built()!.length, greaterThan(first.length));
      await _done(tester);
    });

    testWidgets('a lesson with scenes: the drawing in Learn follows its '
        'controls, a wiring step has its numbered picture, and an explained '
        'block lights its pins', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      // Learn draws the pull-up the text explains.
      await _reach(tester, _key('scene-pull-0'));
      String reads() => tester
          .widget<Text>(
            find.descendant(
              of: _key('scene-readout-pull-0'),
              matching: find.byType(Text),
            ),
          )
          .textSpan!
          .toPlainText();
      expect(reads(), contains('HIGH'));
      await _tap(tester, 'scene-control-pull-pressed');
      expect(reads(), contains('LOW'));
      // Wire: each step has its number on the picture, and a chip per step.
      await _reach(tester, _key('lesson-wire-chip-2'));
      await _tap(tester, 'lesson-wire-chip-2');
      expect(_key('lesson-wire-badge-2'), findsOneWidget);
      expect(find.textContaining('Step 2 of 3'), findsOneWidget);
      // Code: a tap on an explained block lights its pins on the circuit.
      final link = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('code-link-note-'),
      );
      await _reach(tester, link.first);
      final index = (tester.widget(link.first).key! as ValueKey<String>).value
          .split('-')
          .last;
      expect(_key('code-link-view-$index'), findsNothing);
      await _tap(tester, 'code-link-note-$index');
      expect(_key('code-link-view-$index'), findsOneWidget);
      expect(find.textContaining('Lit on the circuit: D'), findsOneWidget);
      await _done(tester);
    });

    testWidgets('an ESP32 lesson names its own board, and its install is '
        'greyed with the engine\'s reason', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'esp32-02');
      expect(find.text('ESP32 DevKitC board'), findsOneWidget);
      await _reach(tester, _key('lesson-install'));
      final why =
          (showReplies['esp32-02']!['lesson']! as Map)['install'] as Map;
      expect(why['layer'], 'lesson');
      expect(
        tester.widget<OmniButton>(_key('lesson-install')).onPressed,
        isNull,
      );
      expect(tester.widget<Text>(_key('lesson-install-why')).data, why['why']);
      expect(find.byTooltip('${why['why']}'), findsOneWidget);
      await tester.ensureVisible(_key('lesson-install'));
      await tester.pumpAndSettle();
      await tester.tap(_key('lesson-install'));
      await tester.pump();
      expect(
        tester.widget<Text>(_key('omni-why-not')).data,
        contains('no program built for the ESP32 DevKitC'),
      );
      expect(engine.callsOf('learn.flash'), isEmpty);
      await _done(tester);
    });

    testWidgets('an Uno lesson installs from here', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      await _reach(tester, _key('lesson-install'));
      expect(
        tester.widget<OmniButton>(_key('lesson-install')).onPressed,
        isNotNull,
      );
      expect(_key('lesson-install-why'), findsNothing);
      await _done(tester);
    });

    testWidgets('Check shows a pass', (tester) async {
      final engine = _engine();
      engine.answers['learn.verify'] = passReply;
      await _pumpLesson(tester, engine, 'uno-06');
      await _tap(tester, 'lesson-check');
      expect(_key('check-passed'), findsOneWidget);
      expect(find.text('It works'), findsOneWidget);
      expect(engine.callsOf('learn.verify').single.$2, {'id': 'uno-06'});
      await _done(tester);
    });

    testWidgets('Check shows what failed in plain words', (tester) async {
      final engine = _engine();
      engine.answers['learn.verify'] = failReply;
      await _pumpLesson(tester, engine, 'uno-06');
      await _tap(tester, 'lesson-check');
      expect(_key('check-failed'), findsOneWidget);
      expect(find.text('Not yet'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^Expected D9 is low at \d+ ms, but')),
        findsWidgets,
      );
      await _done(tester);
    });

    testWidgets('the quiz is scored through learn.done, then Next', (
      tester,
    ) async {
      final engine = _engine();
      engine.answerers['learn.done'] = (a) =>
          a['quiz'].toString() == doneAnswers.toString()
          ? doneReply
          : {
              'ok': false,
              'error': {'type': 'invalid', 'message': 'not these answers'},
            };
      await _pumpLesson(tester, engine, 'uno-06');
      for (final (i, a) in doneAnswers.indexed) {
        await _tap(tester, 'quiz-$i-$a');
      }
      await _tap(tester, 'quiz-submit');
      expect(engine.callsOf('learn.done').single.$2, {
        'id': 'uno-06',
        'quiz': doneAnswers,
      });
      expect(find.text('2 of 3 right'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('quiz-mark-0'),
          matching: find.textContaining('Right.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('quiz-mark-2'),
          matching: find.textContaining('The answer is'),
        ),
        findsOneWidget,
      );
      expect(_key('lesson-next'), findsOneWidget);
      await _tap(tester, 'lesson-next');
      expect(engine.callsOf('learn.show').last.$2['id'], doneReply['next']);
      await _done(tester);
    });

    testWidgets('an exercise checks the learner\'s own code, with the hint '
        'and the answer behind a tap', (tester) async {
      final engine = _engine();
      engine.answerers['learn.verify'] = (a) =>
          a['source'] == null || '${a['source']}'.contains('pressed ? HIGH')
          ? exerciseFailReply
          : exercisePassReply;
      await _pumpLesson(tester, engine, 'uno-06');
      await _reach(tester, _key('exercise-1'));
      expect(_key('exercise-1-hint'), findsNothing);
      await _tap(tester, 'exercise-1-show-hint');
      expect(_key('exercise-1-hint'), findsOneWidget);
      await _tap(tester, 'exercise-1-check');
      expect(_key('exercise-1-result'), findsOneWidget);
      expect(find.text('Not yet'), findsOneWidget);
      expect(engine.callsOf('learn.verify').last.$2['exercise'], 1);
      expect(engine.callsOf('learn.verify').last.$2['source'], isA<String>());
      engine.answerers['learn.show'] = (a) => a['answers'] == true
          ? {
              'ok': true,
              'lesson': {
                'exercises': [
                  {'number': 1, 'answer': 'void setup() {}\nvoid loop() {}\n'},
                ],
              },
            }
          : showReplies['${a['id']}']!;
      await _tap(tester, 'exercise-1-show-answer');
      expect(_key('exercise-1-answer'), findsOneWidget);
      await _tap(tester, 'exercise-1-use-answer');
      await _tap(tester, 'exercise-1-check');
      expect(find.text('It works'), findsOneWidget);
      await _done(tester);
    });
  });

  group('what the learner should look at', () {
    test('an explained block marks its own lines, not every brace', () {
      const sketch =
          'void setup() {\n'
          '  pinMode(9, OUTPUT);\n'
          '}\n'
          '\n'
          'void loop() {\n'
          '}\n';
      expect(
        keyLineNumbers(sketch, [
          ['void loop() {', '}'],
        ]),
        {5, 6},
      );
      // A block not found as a run marks only lines the sketch has once.
      expect(
        keyLineNumbers(sketch, [
          ['pinMode(9, OUTPUT);', 'missing();'],
          ['}', 'nothing like this'],
        ]),
        {2},
      );
    });

    testWidgets('a piece of the sketch is numbered as the sketch is', (
      tester,
    ) async {
      final sketch = [for (var i = 1; i <= 12; i++) 'line$i;'].join('\n');
      await pumpScreen(
        tester,
        _engine(),
        const Scaffold(
          body: LessonMarkdown(
            'Look at these:\n\n```cpp\nline11;\nline12;\n```',
            sketch: null,
          ),
        ),
      );
      expect(find.text('1'), findsOneWidget);
      await pumpScreen(
        tester,
        _engine(),
        Scaffold(
          body: LessonMarkdown(
            'Look at these:\n\n```cpp\nline11;\nline12;\n```',
            sketch: sketch,
          ),
        ),
      );
      expect(find.text('11'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('1'), findsNothing);
    });

    testWidgets('the hero offers the section to go on with, and a checked '
        'lesson says so', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      expect(find.text('Not started'), findsOneWidget);
      expect(find.text('Start with Learn'), findsOneWidget);
      await _done(tester);

      final shown = showReplies['uno-06']!;
      engine.answerers['learn.show'] = (a) => {
        ...shown,
        'progress': {
          'state': 'checked',
          'started': 'x',
          'simPassed': 'x',
          'exercises': {'1': 'x'},
        },
      };
      await _pumpLesson(tester, engine, 'uno-06');
      expect(find.text('Check passed'), findsOneWidget);
      expect(find.text('Not started'), findsNothing);
      expect(find.text('Carry on at Try it'), findsOneWidget);
      expect(find.textContaining('1 of 3 exercises'), findsOneWidget);
      await _tap(tester, 'lesson-resume');
      await tester.pump(const Duration(seconds: 2));
      expect(tester.widget<Text>(_key('lesson-section-here')).data, 'Try it');
      await _done(tester);
    });

    testWidgets('the bar under the page names the section on screen and '
        'jumps to any section', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      expect(tester.widget<Text>(_key('lesson-section-here')).data, 'Learn');
      await tester.tap(_key('lesson-section-next'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.widget<Text>(_key('lesson-section-here')).data, 'Wire');
      await tester.tap(_key('lesson-sections-open'));
      await tester.pumpAndSettle();
      await tester.tap(_key('lesson-pick-done'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.widget<Text>(_key('lesson-section-here')).data, 'Done');
      expect(_key('lesson-quiz'), findsOneWidget);
      await _done(tester);
    });

    testWidgets('a lesson done before still offers Next when it is opened '
        'again', (tester) async {
      final engine = _engine();
      final shown = showReplies['uno-06']!;
      expect(shown['after'], 'uno-07');
      engine.answerers['learn.show'] = (a) => {
        ...shown,
        'progress': {'state': 'done', 'started': 'x', 'done': 'x'},
      };
      await _pumpLesson(tester, engine, 'uno-06');
      expect(_key('lesson-hero-next'), findsOneWidget);
      await _reach(tester, _key('lesson-next'));
      expect(_key('lesson-next'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('lesson-next'),
          matching: find.text('Next: A button toggles the LED'),
        ),
        findsOneWidget,
      );
      await _done(tester);
    });

    testWidgets('an exercise that only changes the wiring says what changes '
        'and offers no code edit', (tester) async {
      final engine = _engine();
      engine.answerers['learn.wiring'] = (a) => a['exercise'] == null
          ? wiringReplies['${a['id']}']!
          : exerciseWiring['${a['id']} ${a['exercise']}']!;
      await _pumpLesson(tester, engine, 'foundations-04');
      await _reach(tester, _key('exercise-1-wiring'));
      expect(_key('exercise-1-wiring'), findsOneWidget);
      expect(_key('exercise-1-edit'), findsNothing);
      expect(_key('exercise-3-edit'), findsOneWidget);
      // Only the first exercise not passed carries the main Check.
      final first = tester.widget<OmniButton>(_key('exercise-1-check'));
      final third = tester.widget<OmniButton>(_key('exercise-3-check'));
      expect(first.kind, OmniButtonKind.primary);
      expect(third.kind, OmniButtonKind.ghost);
      await _done(tester);
    });
  });

  group('editing the code', () {
    Future<void> editTo(WidgetTester tester, String code) async {
      await _tap(tester, 'code-edit');
      await tester.enterText(_key('editor-text'), code);
      await tester.pump();
      await tester.tap(_key('editor-done'));
      await tester.pumpAndSettle();
    }

    testWidgets('runs the edited sketch on the interpreter and shows what '
        'it prints', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      await editTo(
        tester,
        'void setup() {\n'
        '  Serial.begin(9600);\n'
        '  Serial.println("Edited sketch running");\n'
        '  pinMode(9, OUTPUT);\n'
        '  digitalWrite(9, HIGH);\n'
        '}\n'
        'void loop() {}\n',
      );
      await _reach(tester, find.text('Your edited sketch'));
      expect(find.text('Your edited sketch'), findsOneWidget);
      await _tap(tester, 'code-run');
      // It runs while it is on screen.
      await tester.ensureVisible(find.text('Your code'));
      await tester.pump();
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
      expect(find.text('Serial: Edited sketch running'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_key('code-error'), findsNothing);
      await _done(tester);
    });

    testWidgets('an edited sketch is kept by the engine and is there when '
        'the lesson opens again', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      const mine = 'void setup() {}\nvoid loop() {}\n';
      await editTo(tester, mine);
      expect(engine.callsOf('learn.sketch').single.$2, {
        'id': 'uno-06',
        'source': mine,
      });
      await _done(tester);
      final shown = showReplies['uno-06']!;
      engine.answerers['learn.show'] = (a) => {
        ...shown,
        'progress': {
          'state': 'started',
          'started': 'x',
          'sketches': {'lesson': mine},
        },
      };
      await _pumpLesson(tester, engine, 'uno-06');
      await _reach(tester, find.text('Your edited sketch'));
      expect(find.text('Your edited sketch'), findsOneWidget);
      expect(_key('code-edited'), findsOneWidget);
      await _done(tester);
    });

    testWidgets('back from the editor with changes asks before they are '
        'lost', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      await _tap(tester, 'code-edit');
      await tester.enterText(_key('editor-text'), 'void setup() {}\n');
      await tester.pump();
      await tester.tap(_key('editor-cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      expect(engine.callsOf('learn.sketch'), isEmpty);
      await _done(tester);
    });

    testWidgets('a sketch the interpreter cannot run shows a plain error '
        'with its line and column', (tester) async {
      final engine = _engine();
      await _pumpLesson(tester, engine, 'uno-06');
      await editTo(
        tester,
        'void setup() {\n  pinMode(9, OUTPUT)\n}\nvoid loop() {}\n',
      );
      await _tap(tester, 'code-run');
      await tester.pump(const Duration(milliseconds: 50));
      expect(_key('code-error'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('code-error'),
          matching: find.textContaining(RegExp(r'^Line \d+, column \d+: ')),
        ),
        findsOneWidget,
      );
      // The error is what shows, not a board that never starts.
      expect(find.byType(SimulatorBlock), findsOneWidget);
      expect(
        find.descendant(
          of: _key('lesson-section-code'),
          matching: find.byType(SimulatorBlock),
        ),
        findsNothing,
      );
      await _done(tester);
    });
  });

  group('every shipped lesson', () {
    testWidgets('opens without an exception', (tester) async {
      final engine = _engine();
      for (final id in showReplies.keys) {
        await _pumpLesson(tester, engine, id);
        expect(tester.takeException(), isNull, reason: id);
        expect(find.byType(LessonPage), findsOneWidget, reason: id);
        final lesson = showReplies[id]!['lesson']! as Map;
        if (lesson['needs'] != null) {
          await _reach(tester, _key('lesson-sim-lacks'));
          expect(_key('lesson-sim-lacks'), findsOneWidget, reason: id);
          expect(_key('lesson-check'), findsNothing, reason: id);
        }
        // Down to Done, building every section on the way.
        await _reach(tester, _key('lesson-quiz'));
        expect(tester.takeException(), isNull, reason: id);
        await _done(tester);
      }
    });
  });
}
