// ignore_for_file: file_names
// Learn, the simulator and the workbench with a screen reader's semantics
// tree on, on the real app shell and a real engine. A check refreshes the
// track, Learn and Make pages hidden under the lesson; that used to crash
// the semantics tree the next time a page went over the lesson and came
// off it (see OmniHoldWhileHidden). Every step here walks the whole tree,
// so a crash or a broken node anywhere in these screens fails a test.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/learn/learn_page.dart';
import 'package:omniden_app/ui/learn/lesson_page.dart';
import 'package:omniden_app/ui/simulator/simulator_page.dart';
import 'package:omniden_app/ui/tools/samples_page.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_list_page.dart';

import 'C_harness.dart';

/// Builds every node of the semantics tree and reads its data, as a screen
/// reader does, and fails on any error reported since the last step.
void walk(WidgetTester tester, String step) {
  expect(tester.takeException(), isNull, reason: step);
  final owner = RendererBinding.instance.renderViews.first.owner!;
  final root = owner.semanticsOwner!.rootSemanticsNode!;
  var nodes = 0;
  bool visit(SemanticsNode n) {
    nodes++;
    n.getSemanticsData();
    n.visitChildren(visit);
    return true;
  }

  visit(root);
  expect(nodes, greaterThan(5), reason: step);
}

/// The lesson page's own list.
Finder get _page => find
    .descendant(of: find.byType(LessonPage), matching: find.byType(Scrollable))
    .first;

Future<void> _tapIn(WidgetTester tester, String key, {int rounds = 12}) =>
    tapKey(tester, key, scrollable: _page, rounds: rounds);

/// Opens the code editor from the Code section, changes the sketch and
/// takes it with Done.
Future<void> _editCode(WidgetTester tester, String line) async {
  await _tapIn(tester, 'code-edit');
  await until(tester, byKey('editor-text'));
  walk(tester, 'the editor');
  final field = tester.widget<EditableText>(
    find
        .descendant(
          of: byKey('editor-text'),
          matching: find.byType(EditableText),
        )
        .first,
  );
  await tester.enterText(
    byKey('editor-text'),
    '$line\n${field.controller.text}',
  );
  await settle(tester, rounds: 2);
  await tester.tap(byKey('editor-done'));
  await settle(tester);
  walk(tester, 'back from the editor');
}

/// The Uno track's lesson [id] from Make, then Learn, then the track.
Future<void> _fromTrack(WidgetTester tester, String id) async {
  await openTab(tester, 'Make');
  await tapKey(tester, 'make-learn');
  await until(tester, find.byType(LearnPage));
  await tapKey(tester, 'learn-track-uno');
  walk(tester, 'the track');
  await tapKey(tester, 'learn-lesson-$id');
  await until(tester, byKey('lesson-$id'));
}

/// The first exercise's Check, which moves the lesson to Started and
/// refreshes every list under it.
Future<void> _checkExercise(WidgetTester tester) async {
  await reach(tester, byKey('exercise-1'), scrollable: _page);
  await _tapIn(tester, 'exercise-1-check', rounds: 40);
  await until(tester, byKey('exercise-1-result'), rounds: 200);
  walk(tester, 'the check');
}

/// Every section of the open lesson, from the top to the end of the page,
/// walking the tree at each screenful.
Future<void> _throughSections(WidgetTester tester, String id) async {
  final pos = tester.state<ScrollableState>(_page).position;
  pos.jumpTo(0);
  await settle(tester, rounds: 2);
  for (var i = 0; i < 80 && pos.pixels < pos.maxScrollExtent - 1; i++) {
    pos.jumpTo((pos.pixels + 700).clamp(0, pos.maxScrollExtent));
    await settle(tester, rounds: 2);
    walk(tester, '$id at ${pos.pixels.round()}');
  }
  for (final s in LessonSection.values) {
    if (s == LessonSection.build) continue;
    expect(
      byKey('lesson-section-${s.name}'),
      findsOneWidget,
      reason: '$id ${s.name}',
    );
  }
}

void main() {
  testWidgets('a check, then the code editor twice, from a track: the '
      'semantics tree holds through every step', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    await _fromTrack(tester, 'uno-06');
    await _checkExercise(tester);
    await _editCode(tester, 'int spare = 0;');
    await reach(tester, byKey('lesson-check'), scrollable: _page);
    await _editCode(tester, 'int other = 0;');
    await reach(tester, byKey('lesson-check'), scrollable: _page);
    walk(tester, 'the end');
    await app.close(tester);
    semantics.dispose();
  });

  testWidgets('a check with Make, then Learn, hidden under the lesson, '
      'then a page over the lesson and off it', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    // Straight from Make's Continue card: Make is the page under it.
    await openTab(tester, 'Make');
    await tapKey(tester, 'learn-continue');
    await until(tester, find.byType(LessonPage));
    await _checkExercise(tester);
    await _editCode(tester, 'int spare = 0;');
    await systemBack(tester);
    walk(tester, 'back on Make');
    // From Learn's Continue card: Learn is under it.
    await tapKey(tester, 'make-learn');
    await until(tester, find.byType(LearnPage));
    await settle(tester, rounds: 40);
    final onLearn = find.descendant(
      of: find.byType(LearnPage),
      matching: byKey('learn-continue'),
    );
    await reach(tester, onLearn);
    await tester.tap(onLearn);
    await settle(tester);
    await until(tester, find.byType(LessonPage));
    await _checkExercise(tester);
    await _editCode(tester, 'int other = 0;');
    await systemBack(tester);
    walk(tester, 'back on Learn');
    await app.close(tester);
    semantics.dispose();
  });

  testWidgets('every lesson, every section, top to bottom, with the '
      'semantics tree built at each screenful', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = FlowApp();
    await app.open(tester);
    final list = await app.call(tester, 'learn.list');
    await app.pump(tester);
    await openTab(tester, 'Make');
    await tapKey(tester, 'make-learn');
    await until(tester, find.byType(LearnPage));
    var lessons = 0;
    for (final t in list['tracks']! as List) {
      final track = '${(t as Map)['id']}';
      await tapKey(tester, 'learn-track-$track');
      for (final l in t['lessons'] as List) {
        final id = '${(l as Map)['id']}';
        await tapKey(tester, 'learn-lesson-$id', rounds: 20);
        await until(tester, byKey('lesson-$id'), rounds: 120);
        await _throughSections(tester, id);
        lessons++;
        await systemBack(tester);
      }
      await systemBack(tester);
    }
    expect(lessons, greaterThan(20));
    await app.close(tester);
    semantics.dispose();
  });

  testWidgets('the Wire steps, Run, the simulator\'s Check, an exercise\'s '
      'hint and answer, and the quiz, each with the tree built', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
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
    await _fromTrack(tester, 'uno-06');
    for (var i = 0; i < 3; i++) {
      await _tapIn(tester, 'lesson-wire-next');
      walk(tester, 'wire step $i');
    }
    await _tapIn(tester, 'code-run', rounds: 40);
    walk(tester, 'the code running');
    await _tapIn(tester, 'lesson-check', rounds: 60);
    walk(tester, 'the lesson check');
    await _tapIn(tester, 'exercise-1-show-hint');
    await _tapIn(tester, 'exercise-1-show-answer', rounds: 30);
    walk(tester, 'the hint and answer');
    for (final (i, a) in answers.indexed) {
      await _tapIn(tester, 'quiz-$i-$a');
    }
    await _tapIn(tester, 'quiz-submit', rounds: 30);
    walk(tester, 'the quiz done');
    // Next replaces the lesson while the track under it refreshes.
    await _tapIn(tester, 'lesson-next', rounds: 30);
    await until(tester, byKey('lesson-uno-07'));
    walk(tester, 'the next lesson');
    await systemBack(tester);
    walk(tester, 'back on the track');
    await app.close(tester);
    semantics.dispose();
  });

  testWidgets('the simulator full screen over a sample, and the workbench '
      'over its list while a circuit changes, with the tree built', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester, size: const Size(900, 1400));
    await openTab(tester, 'Make');
    await tapKey(tester, 'tools-samples');
    await until(tester, find.byType(SamplesPage));
    await tester.enterText(byKey('samples-search'), 'button');
    await settle(tester);
    await tapKey(tester, 'sample-button_debounce');
    await tapKey(tester, 'sample-simulate', rounds: 30);
    await until(tester, byKey('simulator-block'), rounds: 120);
    walk(tester, 'the simulator block');
    await tester.tap(byKey('sim-view-schematic').first);
    await settle(tester, rounds: 4);
    walk(tester, 'the schematic');
    await tapKey(tester, 'sim-full-screen', rounds: 30);
    await until(tester, find.byType(SimulatorPage), rounds: 60);
    walk(tester, 'the simulator page');
    await systemBack(tester);
    walk(tester, 'back on the sample');
    await systemBack(tester);
    await systemBack(tester);

    await tapKey(tester, 'make-workbench');
    await until(tester, find.byType(WorkbenchListPage));
    await tapKey(tester, 'workbench-new-empty', rounds: 20);
    await until(tester, find.byType(WorkbenchCanvas), rounds: 120);
    walk(tester, 'the workbench');
    // A part placed saves the circuit, which refreshes the list under it.
    await tapKey(tester, 'workbench-add');
    await tapKey(tester, 'workbench-part-led', rounds: 30);
    if (byKey('workbench-library-close').evaluate().isNotEmpty) {
      await tapKey(tester, 'workbench-library-close');
    }
    walk(tester, 'a part placed');
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-program');
    walk(tester, 'the program sheet');
    await systemBack(tester);
    await systemBack(tester);
    await until(tester, find.byType(WorkbenchListPage));
    walk(tester, 'back on the list');
    await app.close(tester);
    semantics.dispose();
  });
}
