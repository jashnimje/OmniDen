// ignore_for_file: file_names
// Flows through Projects on the real app shell and a real engine: from Make
// to a new project from a lesson, a requirement with a check that passes in
// the simulator, a task, a log entry with a photo from a stand-in picker,
// sharing the project as a zip and opening it again as a new project, My
// parts with Have and Need, and "Make a project of this" on the workbench.
import 'dart:convert';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/projects/project_actions.dart';
import 'package:omniden_app/ui/projects/project_page.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';

import 'C_harness.dart';

/// A one-pixel PNG, a real photo as far as the image decoder goes.
const _png = [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, //
  84, 120, 218, 99, 252, 207, 192, 80, 15, 0, 4, 133, 1, 128, 132, 169, //
  140, 33, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130, //
];

/// The phone's photo picker, file picker and share sheet, stood in for.
class _Phone {
  final shared = <(List<int>, String)>[];
  List<int>? file;
  String fileName = 'project.zip';

  List<Override> get overrides => [
    projectPhotoPickerProvider.overrideWithValue(
      () async => (bytes: _png, name: 'bench.png'),
    ),
    projectFilePickerProvider.overrideWithValue(
      () async => file == null ? null : (bytes: file!, name: fileName),
    ),
    projectShareProvider.overrideWithValue((bytes, name, mime) async {
      shared.add((bytes, name));
    }),
  ];
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await reach(tester, byKey(key));
  await tester.enterText(byKey(key), text);
  await settle(tester, rounds: 2);
}

/// Types [text] into the open prompt sheet and saves it.
Future<void> _prompt(WidgetTester tester, String text) async {
  await until(tester, byKey('prompt-field'));
  await tester.enterText(byKey('prompt-field'), text);
  await settle(tester, rounds: 2);
  await tapKey(tester, 'prompt-save');
}

Future<void> _back(WidgetTester tester) async {
  await tester.pageBack();
  await settle(tester, rounds: 20);
}

void main() {
  testWidgets('a project from a lesson, tested, logged with a photo, shared '
      'and opened again', (tester) async {
    final app = FlowApp();
    final phone = _Phone();
    await app.open(tester);
    await app.pump(tester, extra: [...phone.overrides]);

    // Make leads with Projects.
    await openTab(tester, 'Make');
    expect(byKey('make-projects'), findsOneWidget);
    await tapKey(tester, 'make-project-new');
    await tapKey(tester, 'new-from-lesson');
    expect(byKey('action-bar-missing'), findsOneWidget);
    await tapKey(tester, 'new-lesson');
    await tapKey(tester, 'new-lesson-uno-02');
    await tapKey(tester, 'new-project-start', rounds: 30);
    await until(tester, find.byType(ProjectPage));
    expect(find.text('Blink and fade your own LED on pin 9'), findsWidgets);

    // A requirement with a pin check.
    await tapKey(tester, 'project-row-plan');
    await tapKey(tester, 'plan-add');
    await _type(tester, 'req-text', 'The LED is on at 1350 ms');
    await tapKey(tester, 'req-kind');
    await tapKey(tester, 'check-kind-pin');
    await _type(tester, 'req-first', 'D9');
    await _type(tester, 'req-second', '1350');
    await _type(tester, 'req-prompt', 'The LED is on');
    await tapKey(tester, 'req-save', rounds: 20);
    await until(tester, byKey('plan-req-r2'));
    expect(find.textContaining('pin D9 is high at 1350 ms'), findsOneWidget);
    await _back(tester);

    // Both checks pass in the simulator.
    await tapKey(tester, 'project-row-tests');
    await tapKey(tester, 'tests-run', rounds: 10);
    await until(tester, byKey('tests-summary'), rounds: 400);
    expect(
      find.text('2 of 2 pass in the simulator on code version 1'),
      findsOneWidget,
    );
    await _back(tester);

    // A task ticked by hand.
    await tapKey(tester, 'project-row-tasks');
    await tapKey(tester, 'task-check-t1');
    final tasks = await app.call(tester, 'project.show', {'id': 'p1'});
    final t1 = ((tasks['project'] as Map)['tasks'] as List).first as Map;
    expect(t1['done'], isNotNull);
    await _back(tester);

    // A log entry with a photo.
    await tapKey(tester, 'project-row-log');
    await tapKey(tester, 'log-add');
    await _prompt(tester, 'Wired it on the bench');
    final log = await app.call(tester, 'project.show', {'id': 'p1'});
    final entry =
        (((log['project'] as Map)['log'] as List).last as Map)['id'] as String;
    await tapKey(tester, 'log-more-$entry');
    await tapKey(tester, 'log-photo', rounds: 20);
    await until(tester, byKey('log-thumb-ph1'));
    await _back(tester);

    // Shared as a zip, then opened again from a file.
    await tapKey(tester, 'project-more');
    await tapKey(tester, 'project-more-export', rounds: 20);
    await tapKey(tester, 'share-licence-none', rounds: 30);
    expect(phone.shared.single.$2, 'blink_and_fade_your_own_led_on_pin_9.zip');
    phone.file = phone.shared.single.$1;
    await _back(tester);
    await tapKey(tester, 'make-project-new');
    await tapKey(tester, 'new-from-file');
    await tapKey(tester, 'new-file');
    await tapKey(tester, 'new-project-start', rounds: 30);
    await until(tester, byKey('project-untrusted'));
    await tester.tap(find.text('Trust it'));
    await settle(tester, rounds: 20);
    expect(byKey('project-untrusted'), findsNothing);
    final p2 = await app.call(tester, 'project.show', {'id': 'p2'});
    final photo = await app.call(tester, 'project.photo', {
      'id': 'p2',
      'photo': 'ph1',
    });
    expect(base64Decode('${photo['data']}'), _png);
    expect((p2['project'] as Map)['trusted'], isTrue);

    await app.close(tester);
  });

  testWidgets('parts follow My parts, and the order list is bought', (
    tester,
  ) async {
    final app = FlowApp();
    final phone = _Phone();
    await app.open(tester);
    await app.call(tester, 'project.new', {'lesson': 'uno-02'});
    await app.pump(tester, extra: [...phone.overrides]);
    await openTab(tester, 'Make');
    await tapKey(tester, 'project-continue');
    await tapKey(tester, 'project-row-parts');
    await until(tester, byKey('part-led'));
    expect(find.textContaining('Need 1 more'), findsWidgets);

    // My parts: one LED on hand.
    await tapKey(tester, 'parts-mine');
    await tapKey(tester, 'my-parts-add-empty');
    await tapKey(tester, 'part-kind-led');
    await tapKey(tester, 'part-save', rounds: 20);
    await until(tester, byKey('my-part-led'));
    await tapKey(tester, 'my-part-more-led');
    final stock = await app.call(tester, 'parts.list');
    expect(((stock['parts'] as List).single as Map)['count'], 2);
    await _back(tester);
    await settle(tester, rounds: 20);

    // The order list, shared and then marked bought.
    await tapKey(tester, 'parts-share-order', rounds: 20);
    expect(phone.shared.single.$2, 'order.csv');
    expect(utf8.decode(phone.shared.single.$1), contains('Quantity'));
    await tapKey(tester, 'parts-bought', rounds: 20);
    await until(tester, byKey('parts-all-here'));
    await app.close(tester);
  });

  testWidgets('make a project of a workbench circuit', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    final made = await app.call(tester, 'sim.new', {'name': 'Desk fan'});
    final id = (made['circuit'] as Map)['id'] as String;
    await app.pump(tester);
    await openTab(tester, 'Make');
    await tapKey(tester, 'make-workbench');
    await tapKey(tester, 'workbench-circuit-$id');
    await until(tester, find.byType(WorkbenchPage));
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-project', rounds: 30);
    await until(tester, find.byType(ProjectPage));
    final list = await app.call(tester, 'project.list');
    final p = (list['projects'] as List).single as Map;
    expect(p['name'], 'Desk fan');
    expect(p['circuit'], id);
    // The circuit is the project's now, not a loose one.
    final loose = await app.call(tester, 'sim.list');
    expect(loose['circuits'], isEmpty);
    await app.close(tester);
  });
}
