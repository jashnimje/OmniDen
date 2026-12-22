import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:omniden_app/state/appearance.dart';
import 'package:omniden_app/ui/learn/lesson_page.dart';
import 'package:path_provider/path_provider.dart';

import 'smoke_app.dart';

/// Every lesson walked on the device, section by section and scene by
/// scene, in the light or the dark theme (`--dart-define=THEME=light`),
/// with a screenshot of each in the phone's Download folder under
/// `OmniDen/lesson-shots/`. `--dart-define=ONLY=uno-06,uno-13` walks only those.
/// The deep walk (Check, an exercise and the quiz, at 200 % text and at
/// tablet width) runs on uno-06 and esp32-02.
const _theme = String.fromEnvironment('THEME', defaultValue: 'dark');
const _only = String.fromEnvironment('ONLY');

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pump();
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final bounds = Offset.zero & (view.size * view.flutterView.devicePixelRatio);
  await tester.runAsync(() async {
    final image = await layer.toImage(bounds, pixelRatio: 0.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final dir = Directory(
      Platform.isAndroid
          ? '/storage/emulated/0/Download/OmniDen/lesson-shots/$_theme'
          : '${(await getTemporaryDirectory()).path}/lesson-shots/$_theme',
    );
    await dir.create(recursive: true);
    await File('${dir.path}/$name.png').writeAsBytes(png!.buffer.asUint8List());
  });
}

Finder _key(String k) => find.byKey(ValueKey(k));

Finder get _page => find
    .descendant(of: find.byType(LessonPage), matching: find.byType(Scrollable))
    .first;

/// Scrolls the lesson until [f] is in view and still.
Future<void> _reach(SmokeApp app, WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 350, maxScrolls: 300, scrollable: _page);
  }
  await tester.ensureVisible(f.first);
  await app.settle(rounds: 40);
}

Future<void> _open(SmokeApp app, WidgetTester tester, String id) async {
  final nav = Navigator.of(tester.element(find.byType(Scaffold).first));
  // ignore: unawaited_futures
  nav.push(MaterialPageRoute<void>(builder: (_) => LessonPage(id: id)));
  await app.waitFor(_key('lesson-section-learn'), seconds: 30);
  await app.settle();
}

Future<void> _walk(
  SmokeApp app,
  WidgetTester tester,
  String id, {
  String prefix = '',
}) async {
  await _open(app, tester, id);
  await _shot(tester, '$prefix$id-00-top');
  var n = 1;
  for (final s in LessonSection.values) {
    final section = _key('lesson-section-${s.name}');
    if (s == LessonSection.build && section.evaluate().isEmpty) {
      // Build shows only where a board can be flashed.
      continue;
    }
    await _reach(app, tester, section);
    await _shot(
      tester,
      '$prefix$id-${(n++).toString().padLeft(2, '0')}-${s.name}',
    );
    // Each scene in the section, as the learner scrolls past it.
    final scenes = find.descendant(
      of: section,
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('scene-') &&
            RegExp(
              r'^scene-(?!readout|canvas|paint|control|play|sum|pending)'
              r'[a-z0-9-]+-\d+$',
            ).hasMatch((w.key! as ValueKey<String>).value),
      ),
    );
    final keys = [
      for (final e in scenes.evaluate())
        (e.widget.key! as ValueKey<String>).value,
    ];
    for (final k in keys) {
      await _reach(app, tester, _key(k).first);
      await _shot(tester, '$prefix$id-${(n++).toString().padLeft(2, '0')}-$k');
    }
  }
  expect(tester.takeException(), isNull, reason: id);
  await app.back();
}

/// Check, an exercise with its answer, and the quiz with the right answers.
Future<void> _doLesson(SmokeApp app, WidgetTester tester, String id) async {
  await _open(app, tester, id);
  await _reach(app, tester, _key('lesson-check'));
  await tester.tap(_key('lesson-check'));
  await app.waitFor(_key('check-passed'), seconds: 300);
  await _reach(app, tester, _key('check-passed'));
  await _shot(tester, '$id-check-passed');
  await _reach(app, tester, _key('exercise-1-show-answer'));
  await tester.tap(_key('exercise-1-show-answer'));
  await app.settle();
  await _reach(app, tester, _key('exercise-1-use-answer'));
  await tester.tap(_key('exercise-1-use-answer'));
  await app.settle();
  await _reach(app, tester, _key('exercise-1-check'));
  await tester.tap(_key('exercise-1-check'));
  await app.waitFor(
    find.descendant(
      of: _key('exercise-1-result'),
      matching: find.text('It works'),
    ),
    seconds: 120,
  );
  await _shot(tester, '$id-exercise-1-passed');
  final answers = await app.ok('learn.show', {'id': id, 'answers': true});
  final quiz = (answers['lesson']! as Map)['quiz']! as List;
  for (final (i, q) in quiz.indexed) {
    await _reach(app, tester, _key('quiz-$i-${(q as Map)['answer']}'));
    await tester.tap(_key('quiz-$i-${q['answer']}'));
    await app.settle(rounds: 40);
  }
  await _reach(app, tester, _key('quiz-submit'));
  await tester.tap(_key('quiz-submit'));
  await app.settle();
  await app.waitFor(find.text('3 of 3 right'), seconds: 30);
  await _shot(tester, '$id-quiz-done');
  expect(tester.takeException(), isNull, reason: id);
  await app.back();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every lesson, every section and scene, $_theme', (tester) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    await app.launch(
      firstRunDone: true,
      extra: [
        appearanceStoreProvider.overrideWithValue(
          MemoryAppearanceStore(
            Appearance(
              theme: _theme == 'light' ? ThemeChoice.light : ThemeChoice.dark,
            ),
          ),
        ),
      ],
    );
    await app.openTab('make');
    await app.tapKey('make-learn');
    await _shot(tester, 'learn-list');
    final list = await app.ok('learn.list');
    final ids = [
      for (final t in list['tracks']! as List)
        for (final l in (t as Map)['lessons'] as List) '${(l as Map)['id']}',
    ];
    expect(ids, hasLength(50));
    for (final id in ids) {
      if (_only.isNotEmpty && !_only.split(',').contains(id)) continue;
      await _walk(app, tester, id);
    }
    if (_only.isEmpty || _only.split(',').contains('uno-06')) {
      await _doLesson(app, tester, 'uno-06');
    }
    if (_only.isEmpty || _only.split(',').contains('esp32-02')) {
      await _doLesson(app, tester, 'esp32-02');
    }
    // A sample at 200 % text, then at tablet width.
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await app.settle();
    await _walk(app, tester, 'foundations-03', prefix: 'text200-');
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 2;
    await app.settle();
    await _walk(app, tester, 'esp32-08', prefix: 'tablet-');
  });
}
