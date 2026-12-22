import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:omniden_app/ui/projects/project_actions.dart';

import 'smoke_app.dart';

/// A one-pixel PNG, as the photo picker would give.
const _png = [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, //
  84, 120, 218, 99, 252, 207, 192, 80, 15, 0, 4, 133, 1, 128, 132, 169, //
  140, 33, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130, //
];

/// A project on the device, the way a maker starts one: from Make, from a
/// lesson, a requirement with a check, the tests in the simulator, a log
/// entry with a photo from a stand-in picker, and the zip shared through a
/// stand-in share sheet, then opened again as a new project.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a project from a lesson, end to end on the device', (
    tester,
  ) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    final shared = <List<int>>[];
    await app.launch(
      firstRunDone: true,
      extra: [
        projectPhotoPickerProvider.overrideWithValue(
          () async => (bytes: _png, name: 'bench.png'),
        ),
        projectFilePickerProvider.overrideWithValue(
          () async =>
              shared.isEmpty ? null : (bytes: shared.last, name: 'project.zip'),
        ),
        projectShareProvider.overrideWithValue((bytes, name, mime) async {
          shared.add(bytes);
        }),
      ],
    );
    await app.openTab('make');
    await app.tapKey('make-project-new');
    await app.tapKey('new-from-lesson');
    await app.tapKey('new-lesson');
    await app.tapKey('new-lesson-uno-02');
    await app.tapKey('new-project-start');
    await app.waitFor(find.byKey(const ValueKey('project-next')), seconds: 30);

    await app.tapKey('project-row-plan');
    await app.tapKey('plan-add');
    await app.type('req-text', 'The LED is on at 1350 ms');
    await app.tapKey('req-kind');
    await app.tapKey('check-kind-pin');
    await app.type('req-first', 'D9');
    await app.type('req-second', '1350');
    await app.type('req-prompt', 'The LED is on');
    await app.tapKey('req-save');
    await app.waitFor(find.byKey(const ValueKey('plan-req-r2')));
    await app.back();

    await app.tapKey('project-row-tests');
    await app.tapKey('tests-run');
    await app.waitFor(
      find.text('2 of 2 pass in the simulator on code version 1'),
      seconds: 120,
    );
    await app.back();

    await app.tapKey('project-row-log');
    await app.tapKey('log-add');
    await app.type('prompt-field', 'Wired it on the bench');
    await app.tapKey('prompt-save');
    final shown = await app.ok('project.show', {'id': 'p1'});
    final entry =
        (((shown['project']! as Map)['log'] as List).last as Map)['id'];
    await app.tapKey('log-more-$entry');
    await app.tapKey('log-photo');
    await app.waitFor(find.byKey(const ValueKey('log-thumb-ph1')));
    await app.back();

    await app.tapKey('project-more');
    await app.tapKey('project-more-export');
    await app.tapKey('share-licence-none');
    expect(shared, hasLength(1));
    await app.back();
    await app.tapKey('make-project-new');
    await app.tapKey('new-from-file');
    await app.tapKey('new-file');
    await app.tapKey('new-project-start');
    await app.waitFor(
      find.byKey(const ValueKey('project-untrusted')),
      seconds: 30,
    );
    await app.tapText('Trust it');
    final again = await app.ok('project.show', {'id': 'p2'});
    expect((again['project']! as Map)['trusted'], isTrue);
  });
}
