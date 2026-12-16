// ignore_for_file: file_names
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/home/home_notices.dart'
    show phoneSwitchesProvider;
import 'package:omniden_app/ui/settings/alerts_page.dart';
import 'package:omniden_app/ui/theme.dart';

import 'package:omniden_app/ui/add/guided_steps_page.dart';
import 'package:omniden_app/ui/design/design.dart' show OmniIcons;

import '../fake_engine.dart' show FakeEngine;
import '../screen_harness.dart';
import '../home_redesign_test.dart' show FakeSwitches;
import 'A_harness.dart';

/// A step that needs the home's location says so with Set it, which opens
/// that setting and comes back with the note gone, and Alerts asks the
/// phone again on coming back from its notification setting.
void main() {
  testWidgets('Set it on a sunset step opens the home location and the note '
      'goes once it is set', (tester) async {
    final app = await openHome(tester);
    final saved = await app.call(tester, 'automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'dusk',
        'name': 'Dusk',
        'when': [
          {'sun': 'sunset'},
        ],
        'then': [
          {
            'do': 'desk.power',
            'params': {'value': true},
          },
        ],
      },
    });
    expect(saved['enabled'], isFalse);
    await app.pump(tester);
    await openTab(tester, 'Automations');
    await tapKey(tester, 'automation-dusk');
    await until(tester, find.text("Needs the home's location"));
    await tapKey(tester, 'note-action');
    await until(tester, find.text('Home location'));

    // Set where the home is, as the page does, then come back.
    await app.call(tester, 'home.location.set', {
      'latitude': 51.5074,
      'longitude': -0.1278,
    });
    await systemBack(tester);
    await until(tester, byKey('row-when[0]'));
    for (var i = 0; i < 40; i++) {
      if (find.text("Needs the home's location").evaluate().isEmpty) break;
      await settle(tester, rounds: 2);
    }
    expect(find.text("Needs the home's location"), findsNothing);
    expect(byKey('note-action'), findsNothing);
    await app.close(tester);
  });

  testWidgets('Alerts asks the phone again when the person comes back from '
      'its notification setting', (tester) async {
    final switches = FakeSwitches({'notifications': false});
    tester.view.physicalSize = const Size(1236, 5400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(FakeEngine()),
          phoneSwitchesProvider.overrideWithValue(switches),
        ],
        child: MaterialApp(theme: omniTheme(), home: const AlertsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(byKey('alerts-blocked'), findsOneWidget);

    // Turned on in the phone's own setting, then back to the app.
    switches.state = {'notifications': true};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(byKey('alerts-blocked'), findsNothing);
  });

  testWidgets('a device saved but not answering ends setup without a check', (
    tester,
  ) async {
    final engine = FakeEngine()
      ..devices = [
        {...FakeEngine.lamp(), 'online': false},
      ];
    engine.answers['thing.next'] = {
      'ok': true,
      'next': {'step': 'done', 'remaining': <String>[]},
    };
    await pumpScreen(
      tester,
      engine,
      const GuidedStepsPage(id: 'desk_lamp', name: 'Desk lamp'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Desk lamp is saved, but not answering'), findsOneWidget);
    final done = byKey('setup-done');
    expect(
      find.descendant(of: done, matching: find.byIcon(OmniIcons.check)),
      findsNothing,
    );
    expect(
      find.descendant(of: done, matching: find.byIcon(OmniIcons.notAnswering)),
      findsOneWidget,
    );
  });
}
