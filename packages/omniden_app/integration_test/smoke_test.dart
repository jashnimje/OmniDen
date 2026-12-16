import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:omniden_app/service/phone_files.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/learn/learn_page.dart';
import 'package:omniden_app/ui/learn/lesson_page.dart';
import 'package:omniden_app/ui/tools/samples_page.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';

import 'smoke_app.dart';

/// The on-device smoke suite: the app on a real engine, its hub running,
/// and a fake WiZ bulb. CI runs it on an Android emulator with the bulb on
/// the runner, which the emulator reaches at 10.0.2.2:
///
///   dart run tool/smoke_bulb.dart &
///   flutter test integration_test/smoke_test.dart -d emulator-5554 \
///     --dart-define=OMNI_SMOKE_BULB=10.0.2.2:38899
///
/// With no OMNI_SMOKE_BULB it starts the bulb in its own process on
/// loopback, which is how it runs headless (`-d flutter-tester`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String k) => find.byKey(ValueKey(k));

  // A new user, as they would go: the first run with nothing asked of the
  // phone, the home setup, then a light added by the Add form and switched
  // from its page and from its Home tile, on the one engine. On Android 17
  // that engine opened before Omni Den could use the local network, and
  // the device step asks for it part way through, as a person would allow
  // it there.
  testWidgets("a new user's first run reaches Home, and a light added by the "
      'Add form switches from its page and from its tile', (tester) async {
    final app = await SmokeApp.open(tester, firstRun: true);
    addTearDown(app.close);
    await app.launch(firstRun: true);

    // The first run: start fresh, with nothing asked of Android, then the
    // home setup with just a name.
    await app.tapKey('first-run-fresh');
    for (final choice in ['find', 'home', 'background']) {
      await app.tapKey('first-run-$choice');
    }
    await app.tapKey('first-run-start');
    await app.type('setup-name', 'Sam');
    await app.tapKey('setup-name-save');
    // Where home is and how the phone knows: skipped.
    for (var i = 0; i < 2; i++) {
      await app.tapKey('step-skip');
    }
    // The device step looks on the Wi-Fi. Without local network access it
    // says so once, with a button that asks; allowed, it looks again.
    await app.waitFor(key('setup-device'));
    if (app.localNetworkMissing) {
      await app.waitFor(key('local-network-prompt'));
      await app.grantLocalNetwork();
      await app.tapText('Allow local network access');
      await app.waitUntil(
        () => key('local-network-prompt').evaluate().isEmpty,
        what: 'the local network prompt went once allowed',
      );
    }
    expect(key('local-network-prompt'), findsNothing);
    await app.waitUntil(
      () => key('setup-looking').evaluate().isEmpty,
      what: 'the device step finished looking',
      seconds: 30,
    );
    // The first device and automation: skipped, then Done.
    for (var i = 0; i < 2; i++) {
      await app.tapKey('step-skip');
    }
    await app.tapKey('setup-finish');

    // Home with nothing added yet offers Add.
    await app.waitFor(key('add-device-empty'));
    expect(key('tab-home'), findsOneWidget);
    await app.tapKey('add-device-empty');
    expect(key('local-network-prompt'), findsNothing);

    // Add, by hand, a light, the WiZ driver, its address and name.
    await app.tapKey('add-more-ways');
    await app.tapKey('add-by-driver');
    await app.tapKey('kind-lights');
    await app.tapKey('driver-${app.driver}');
    // A light found by looking takes its address behind one tap.
    await app.waitFor(key('add-form'));
    if (key('add-host').evaluate().isEmpty) await app.tapKey('add-by-ip');
    await app.type('add-host', app.bulbHost);
    await app.type('add-name', 'Desk lamp');
    await app.tapKey('add-save');
    await app.waitFor(key('guided-steps'));
    final added = await app.ok('device.get', {'id': 'desk_lamp'});
    expect((added['device'] as Map)['host'], app.bulbHost);
    // The WiZ home key is for newer firmware only: skipped, and the steps
    // end on the light answering.
    await app.waitFor(
      find.byWidgetPredicate(
        (w) =>
            w.key == const ValueKey('setup-done') ||
            w.key == const ValueKey('step-skip'),
      ),
    );
    if (key('setup-done').evaluate().isEmpty) await app.tapKey('step-skip');
    await app.waitFor(key('setup-done'));
    // It says the light answers once the hub's first read is back: the
    // engine that started without local network access reaches it now.
    await app.waitUntil(
      () => find.textContaining('not answering').evaluate().isEmpty,
      what: 'Desk lamp said it answers',
    );
    await app.tapKey('setup-close');

    // Finish opens its page with ideas for what to do next: skipped. The
    // page switches it on at the bulb.
    await app.waitFor(key('device-page-desk_lamp'));
    if (key('added-idea-0').evaluate().isNotEmpty) {
      await app.tapText('Skip');
    }
    await app.tapKey('device-power-desk_lamp');
    await app.untilBulb('state', true);

    // Finish left Add, so Back from its page goes straight Home, where its
    // tile's icon switches it off again.
    await app.back();
    await app.waitFor(key('tab-home'));
    expect(key('add-page'), findsNothing);
    await app.openTab('home');
    await app.tapKey('tile-power-desk_lamp');
    await app.untilBulb('state', false);
  });

  testWidgets('an automation is built and test run, and a scene runs from '
      'Home and Undo puts the light back', (tester) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    await app.addBulb('desk_lamp', 'Desk lamp');
    await app.ok('device.invoke', {
      'id': 'desk_lamp',
      'capability': 'power',
      'params': {'value': true},
    });
    await app.untilBulb('state', true);
    // What the hub's poll would read: the scene's Undo puts back what the
    // engine knew of the light before it ran.
    await app.ok('device.refresh', {'id': 'desk_lamp'});
    await app.ok('scene.save', {
      'id': 'reading',
      'name': 'Reading',
      'trusted': true,
      'actions': ['desk_lamp.brightness=40'],
    });
    await app.launch();

    // A rule at a time that turns the lamp off, test run before saving:
    // it says what would happen and sends nothing.
    await app.openTab('automations');
    await app.tapKey(
      key('new-rule').evaluate().isEmpty ? 'automations-empty-new' : 'new-rule',
    );
    await app.tapKey('new-blank-rule');
    await app.tapText('Choose what starts it');
    await app.tapKey('pick-time');
    await app.tapKey('form-done');
    await app.tapText('Choose what it does');
    await app.tapKey('quick-desk_lamp-off');
    await app.tapKey('rule-test');
    await app.waitFor(find.textContaining('Nothing was sent'));
    expect((await app.pilot())['state'], isTrue);
    await app.back();
    await app.tapKey('rule-save');
    if (key('prompt-field').evaluate().isNotEmpty) {
      await tester.enterText(key('prompt-field'), 'Lamp off');
      await app.tapKey('prompt-save');
    }
    await app.waitFor(find.text('Saved Lamp off'));
    final saved = await app.ok('automation.get', {'id': 'lamp_off'});
    expect('${saved['spec']}', contains('desk_lamp'));

    // The scene from Home dims the bulb, and Undo puts it back.
    await app.openTab('home');
    await app.tapKey('scene-reading');
    await app.untilBulb('dimming', 40);
    await app.waitFor(find.text('Reading ran'));
    // Undo, once its bar has slid in.
    final undo = find.widgetWithText(SnackBarAction, 'Undo');
    await app.waitFor(undo);
    await app.settle(rounds: 30);
    await tester.tap(undo.last);
    await app.settle();
    await app.untilBulb('dimming', 100);
    expect((await app.pilot())['state'], isTrue);
  });

  testWidgets('a lesson opens and its Check passes', (tester) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    await app.addBulb('desk_lamp', 'Desk lamp');
    await app.launch();

    await app.openTab('make');
    await app.tapKey('make-learn');
    await app.waitFor(find.byType(LearnPage));
    await app.tapKey('learn-track-uno');
    await app.tapKey('learn-lesson-uno-06');
    await app.waitFor(key('lesson-uno-06'));
    await app.tapKey(
      'lesson-check',
      scrollable: find
          .descendant(
            of: find.byType(LessonPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await app.waitFor(key('check-passed'), seconds: 60);
  });

  testWidgets('a sample circuit opens on the workbench and runs', (
    tester,
  ) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    await app.addBulb('desk_lamp', 'Desk lamp');
    await app.launch();

    // The blink sample, opened on the workbench as a copy, and run there.
    await app.openTab('make');
    await app.tapKey('tools-samples');
    await app.waitFor(find.byType(SamplesPage));
    await tester.enterText(key('samples-search'), 'blink');
    await app.settle();
    await app.tapKey('sample-blink');
    await app.tapKey('sample-simulate');
    await app.tapText('Open in the workbench');
    await app.waitFor(find.byType(WorkbenchPage), seconds: 30);
    await app.waitFor(key('sim-run'), seconds: 30);
    if (tester.widget<OmniIconAction>(key('sim-run').first).label != 'Pause') {
      await app.tapKey('sim-run');
    }
    String time() => tester.widget<Text>(key('sim-time').first).data!;
    final from = time();
    await app.settle(rounds: 40);
    expect(time(), isNot(from), reason: 'the circuit runs');
    expect(tester.widget<OmniIconAction>(key('sim-run').first).label, 'Pause');
  });

  testWidgets('Settings search finds Backup and restore, and a backup is '
      'exported to the phone', (tester) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    await app.addBulb('desk_lamp', 'Desk lamp');
    await app.launch();

    await app.openTab('settings');
    if (key('settings-filter').evaluate().isEmpty) {
      await app.tapKey('settings-open-search');
    }
    await tester.enterText(key('settings-filter'), 'restore');
    await app.settle();
    await app.tapKey('settings-found-Backup and restore');
    await app.tapKey('backup-export');
    await app.waitFor(key('backup-saved'));

    // The newest backup in the Download folder holds the light.
    final folder = app.onPhone ? PluginPhoneFiles.downloads : null;
    final written = await app.real(() async {
      final dir = folder == null
          ? (await app.home.list().toList()).whereType<Directory>().firstWhere(
              (d) => d.path.contains('downloads'),
            )
          : Directory(folder);
      final files = (await dir.list().toList()).whereType<File>().toList()
        ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      return files.last;
    });
    final backup = jsonDecode(await app.real(written.readAsString)) as Map;
    expect('${backup['things']}', contains('desk_lamp'));
    if (app.onPhone) {
      // Android indexes it through the main activity's files channel.
      final scanned = await app.real(
        () => PluginPhoneFiles.filesChannel.invokeMethod<bool>('scan', {
          'path': written.path,
        }),
      );
      expect(scanned, isTrue);
      await app.real(written.delete);
    }
  });
}
