// ignore_for_file: file_names
// Flows through Learn on the real app shell and a real engine: from Make to
// a lesson and through its seven sections to the quiz and Next, editing the
// code and coming back to it, Check passing and failing, an exercise's hint,
// answer and use-the-answer, and opening a lesson on the workbench as a copy.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/learn/learn_page.dart';
import 'package:omniden_app/ui/learn/lesson_page.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';

import 'C_harness.dart';

/// Opens Make, then Learn, then the Uno track, then [lesson].
Future<void> _openLesson(WidgetTester tester, String lesson) async {
  await openTab(tester, 'Make');
  await tapKey(tester, 'make-learn');
  await until(tester, find.byType(LearnPage));
  await tapKey(tester, 'learn-track-uno');
  await tapKey(tester, 'learn-lesson-$lesson');
  await until(tester, byKey('lesson-$lesson'));
}

/// The lesson page's own list.
Finder get _page => find
    .descendant(of: find.byType(LessonPage), matching: find.byType(Scrollable))
    .first;

Future<void> _tapIn(WidgetTester tester, String key, {int rounds = 12}) =>
    tapKey(tester, key, scrollable: _page, rounds: rounds);

/// Types [text] as the whole sketch in the code editor, then Done.
Future<void> _editCode(
  WidgetTester tester,
  String Function(String) change,
) async {
  await until(tester, byKey('editor-text'));
  final field = tester.widget<EditableText>(
    find
        .descendant(
          of: byKey('editor-text'),
          matching: find.byType(EditableText),
        )
        .first,
  );
  final now = field.controller.text;
  await tester.enterText(byKey('editor-text'), change(now));
  await settle(tester, rounds: 2);
  await tester.tap(byKey('editor-done'));
  await settle(tester);
}

void main() {
  testWidgets('Make to Learn to a lesson, through all seven sections, to '
      'the quiz and Next', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    final answers = [
      for (final q
          in ((await app.call(tester, 'learn.show', {
                    'id': 'uno-06',
                    'answers': true,
                  }))['lesson']!
                  as Map)['quiz']
              as List)
        (q as Map)['answer'] as int,
    ];
    await app.pump(tester);
    // Nothing begun yet: the next lesson is started, not continued.
    await openTab(tester, 'Make');
    expect(
      find.descendant(
        of: byKey('learn-continue'),
        matching: find.text('Start'),
      ),
      findsOneWidget,
    );
    await _openLesson(tester, 'uno-06');

    // The section bar walks every section in order.
    final seen = <String>[];
    for (var i = 0; i < LessonSection.values.length; i++) {
      seen.add(tester.widget<Text>(byKey('lesson-section-here')).data!);
      if (byKey('lesson-section-next').evaluate().isEmpty) break;
      await tester.tap(byKey('lesson-section-next'));
      await settle(tester, rounds: 20);
    }
    expect(seen, [for (final s in LessonSection.values) s.title]);

    // Done: the quiz, all right, then Next goes to the next lesson.
    for (final (i, a) in answers.indexed) {
      await _tapIn(tester, 'quiz-$i-$a');
    }
    await _tapIn(tester, 'quiz-submit', rounds: 20);
    expect(find.text('3 of 3 right'), findsOneWidget);
    final progress = await app.call(tester, 'learn.show', {'id': 'uno-06'});
    expect((progress['progress']! as Map)['done'], isNotNull);
    await _tapIn(tester, 'lesson-next', rounds: 20);
    await until(tester, byKey('lesson-uno-07'));
    await app.close(tester);
  });

  testWidgets('edited code is kept when the learner leaves and comes back, '
      'and goes back to the lesson\'s code', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    await _openLesson(tester, 'uno-06');

    await _tapIn(tester, 'code-edit');
    await _editCode(
      tester,
      (code) => code.replaceFirst('pressed ? HIGH : LOW', 'HIGH'),
    );
    await until(tester, byKey('code-edited'));
    Future<String?> mine() async {
      final shown = await app.call(tester, 'learn.show', {'id': 'uno-06'});
      return ((shown['progress'] as Map?)?['sketches'] as Map?)?['lesson']
          as String?;
    }

    expect(await mine(), contains('digitalWrite(LED_PIN, HIGH)'));

    // Back to the track, and into the lesson again: the edit is there.
    await systemBack(tester);
    await tapKey(tester, 'learn-lesson-uno-06');
    await until(tester, byKey('lesson-uno-06'));
    await reach(tester, byKey('code-edited'), scrollable: _page);
    expect(byKey('code-edited'), findsOneWidget);
    expect(
      find.descendant(
        of: byKey('lesson-sketch'),
        matching: find.textContaining(
          'digitalWrite(LED_PIN, HIGH)',
          findRichText: true,
        ),
      ),
      findsWidgets,
    );

    // The lesson's code again forgets the learner's copy.
    await _tapIn(tester, 'code-edit');
    await tester.tap(byKey('editor-reset'));
    await settle(tester, rounds: 2);
    await tester.tap(byKey('editor-done'));
    await settle(tester);
    expect(byKey('code-edited'), findsNothing);
    expect(await mine(), isNull);
    await app.close(tester);
  });

  testWidgets('Check passes on the lesson, and an exercise fails on the '
      'lesson\'s code, shows its hint and answer, and passes once the answer '
      'is used', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    await _openLesson(tester, 'uno-06');

    await _tapIn(tester, 'lesson-check', rounds: 40);
    await until(tester, byKey('check-passed'), rounds: 200);
    expect(find.text('It works'), findsOneWidget);

    await reach(tester, byKey('exercise-1'), scrollable: _page);
    await _tapIn(tester, 'exercise-1-check', rounds: 40);
    await until(tester, byKey('exercise-1-result'), rounds: 200);
    expect(
      find.descendant(
        of: byKey('exercise-1-result'),
        matching: find.text('Not yet'),
      ),
      findsOneWidget,
    );

    expect(byKey('exercise-1-hint'), findsNothing);
    await _tapIn(tester, 'exercise-1-show-hint');
    expect(byKey('exercise-1-hint'), findsOneWidget);
    expect(byKey('exercise-1-answer'), findsNothing);
    await _tapIn(tester, 'exercise-1-show-answer');
    expect(byKey('exercise-1-answer'), findsOneWidget);
    await _tapIn(tester, 'exercise-1-use-answer', rounds: 20);
    await until(tester, byKey('exercise-1-mine'));
    await _tapIn(tester, 'exercise-1-check', rounds: 40);
    await until(
      tester,
      find.descendant(
        of: byKey('exercise-1-result'),
        matching: find.text('It works'),
      ),
      rounds: 200,
    );
    final shown = await app.call(tester, 'learn.show', {'id': 'uno-06'});
    expect('${(shown['progress']! as Map)['exercises']}', contains('1'));
    await app.close(tester);
  });

  testWidgets('Simulate\'s Check checks the learner\'s edited code once they '
      'have edited it, so a broken edit never shows It works', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    await _openLesson(tester, 'uno-06');

    // An edit that keeps the LED off whatever the button does.
    await _tapIn(tester, 'code-edit');
    await _editCode(
      tester,
      (code) => code.replaceFirst('pressed ? HIGH : LOW', 'LOW'),
    );
    await until(tester, byKey('code-edited'));
    await reach(tester, byKey('lesson-check'), scrollable: _page);
    expect(
      tester.widget<Text>(byKey('lesson-check-which')).data,
      startsWith('Checking your edited code'),
    );
    expect(
      find.descendant(
        of: byKey('lesson-check'),
        matching: find.text('Check my code'),
      ),
      findsOneWidget,
    );
    await _tapIn(tester, 'lesson-check', rounds: 40);
    await until(tester, byKey('check-failed'), rounds: 200);
    expect(byKey('check-passed'), findsNothing);
    final shown = await app.call(tester, 'learn.show', {'id': 'uno-06'});
    expect((shown['progress']! as Map)['simPassed'], isNull);

    // Back to the lesson's code: Check checks the lesson's own program.
    await reach(tester, byKey('code-edited'), scrollable: _page);
    await tester.tap(
      find.descendant(
        of: byKey('code-edited'),
        matching: find.text('Use the lesson\'s code'),
      ),
    );
    await settle(tester);
    await reach(tester, byKey('lesson-check'), scrollable: _page);
    expect(
      tester.widget<Text>(byKey('lesson-check-which')).data,
      'Checks the lesson\'s own code.',
    );
    expect(byKey('check-failed'), findsNothing);
    await _tapIn(tester, 'lesson-check', rounds: 40);
    await until(tester, byKey('check-passed'), rounds: 200);
    final after = await app.call(tester, 'learn.show', {'id': 'uno-06'});
    expect((after['progress']! as Map)['simPassed'], isNotNull);
    await app.close(tester);
  });

  testWidgets('an exercise\'s simulator stops when its code changes, so it '
      'never runs the old code under the new name', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    await _openLesson(tester, 'uno-06');
    await reach(tester, byKey('exercise-1'), scrollable: _page);
    await _tapIn(tester, 'exercise-1-simulate', rounds: 20);
    final block = find.descendant(
      of: byKey('exercise-1'),
      matching: find.byType(SimulatorBlock),
    );
    expect(block, findsOneWidget);
    await _tapIn(tester, 'exercise-1-show-answer');
    await _tapIn(tester, 'exercise-1-use-answer', rounds: 20);
    expect(block, findsNothing);
    await _tapIn(tester, 'exercise-1-simulate', rounds: 20);
    expect(block, findsOneWidget);
    expect(
      find.descendant(
        of: byKey('exercise-1'),
        matching: find.text('Your code'),
      ),
      findsWidgets,
    );
    await app.close(tester);
  });

  testWidgets('a lesson opens on the workbench as a copy, and editing the '
      'copy leaves the lesson as it was', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    await _openLesson(tester, 'uno-06');
    final before = await app.call(tester, 'learn.wiring', {'id': 'uno-06'});

    await _tapIn(tester, 'lesson-sim-workbench', rounds: 30);
    await until(tester, find.byType(WorkbenchPage), rounds: 120);
    final list = await app.call(tester, 'sim.list');
    final circuits = (list['circuits']! as List).cast<Map>();
    expect(circuits, hasLength(1));
    expect('${circuits.single['from']}', contains('uno-06'));

    // Change the copy, then check the lesson.
    final id = '${circuits.single['id']}';
    await app.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'at': [40, 40],
    });
    final after = await app.call(tester, 'learn.wiring', {'id': 'uno-06'});
    expect(after['connections'], before['connections']);
    await app.close(tester);
  });
}
