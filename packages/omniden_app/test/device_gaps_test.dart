import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/add/add_by_hand_page.dart' show driverNeeds;
import 'package:omniden_app/ui/add/reset_drawing.dart';
import 'package:omniden_app/ui/automations/automations.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/devices/stand_in.dart';
import 'package:omniden_app/ui/home/home_notices.dart';
import 'package:omniden_app/ui/home/logbook_page.dart';
import 'package:omniden_app/ui/settings/alerts_page.dart';
import 'package:omniden_app/ui/settings/rooms_page.dart';
import 'package:omniden_app/ui/theme.dart';

import 'automations_fixtures.dart' show pumpPage, tapKey;
import 'fake_engine.dart';
import 'home_devices_test.dart' show household, pump;
import 'home_redesign_test.dart' show FakeSwitches;
import 'section_helpers.dart';

/// The device, add and settings gaps of docs/design/ui-system-design.md,
/// each as the flow a person takes: what to make after an add, a new
/// device standing in for an old one, another device in a removed one's
/// place, room names in one tap, the reset step drawn, a phone that blocks
/// notifications, and the logbook by device, room and day.

Finder _key(String k) => find.byKey(ValueKey(k));

/// A page with one button that runs [open] with its navigator.
Widget _host(Future<void> Function(NavigatorState n) open) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: TextButton(
        key: const ValueKey('host-open'),
        onPressed: () => open(Navigator.of(context)),
        child: const Text('Open'),
      ),
    ),
  ),
);

void main() {
  late FakeEngine engine;

  setUp(() => engine = household());

  testWidgets('after an add, two filled-in automations open the editor to '
      'check and save', (tester) async {
    engine.answers['automation.ideas'] = {
      'ok': true,
      'ideas': [
        {
          'name': 'Desk lamp on at sunset',
          'description': 'Turns Desk lamp on when the sun sets.',
          'spec': {
            'name': 'Desk lamp on at sunset',
            'when': [
              {'sun': 'sunset'},
            ],
            'then': [
              {
                'do': 'desk_lamp.power',
                'params': {'value': true},
              },
            ],
          },
        },
        {
          'name': 'Desk lamp off at 23:00',
          'description': 'Turns Desk lamp off at 23:00 every day.',
          'spec': {'name': 'Desk lamp off at 23:00'},
        },
      ],
    };
    engine.answers['device.replace.offers'] = {'ok': true, 'offers': []};
    await pumpPage(
      tester,
      engine,
      _host((n) => showAddedNext(n, id: 'desk_lamp', name: 'Desk lamp')),
    );
    await tapKey(tester, 'host-open');
    expect(find.text('Desk lamp is added'), findsOneWidget);
    expect(find.text('Desk lamp off at 23:00'), findsOneWidget);
    await tapKey(tester, 'added-idea-0');
    expect(find.byType(RuleEditorPage), findsOneWidget);
  });

  testWidgets('a new device can take a removed one\'s place in its '
      'automations', (tester) async {
    engine.answers['automation.ideas'] = {'ok': true, 'ideas': []};
    engine.answers['device.replace.offers'] = {
      'ok': true,
      'offers': [
        {
          'from': 'old_lamp',
          'name': 'old_lamp',
          'removed': true,
          'words': 'Use Desk lamp in place of old_lamp in 2 automations',
          'automations': [
            {'id': 'evening', 'name': 'Evening'},
            {'id': 'morning', 'name': 'Morning'},
          ],
        },
      ],
    };
    engine.answers['device.replace'] = {
      'ok': true,
      'message': 'Desk lamp is in its place in 2 automations',
      'automations': [],
    };
    await pumpPage(
      tester,
      engine,
      _host((n) => showAddedNext(n, id: 'desk_lamp', name: 'Desk lamp')),
    );
    await tapKey(tester, 'host-open');
    expect(find.text('Evening, Morning'), findsOneWidget);
    await tapKey(tester, 'stand-in-old_lamp');
    expect(engine.callsOf('device.replace').single.$2, {
      'from': 'old_lamp',
      'to': 'desk_lamp',
    });
  });

  testWidgets('with nothing to offer after an add it only says Added', (
    tester,
  ) async {
    engine.answers['automation.ideas'] = {'ok': true, 'ideas': []};
    engine.answers['device.replace.offers'] = {'ok': true, 'offers': []};
    await pumpPage(
      tester,
      engine,
      _host((n) => showAddedNext(n, id: 'desk_lamp', name: 'Desk lamp')),
    );
    await tapKey(tester, 'host-open');
    expect(find.text('Added Desk lamp'), findsOneWidget);
  });

  testWidgets('removing a device can first move its automations to another '
      'of its kind', (tester) async {
    engine.answers['device.replace'] = {
      'ok': true,
      'message': 'Use Hall bulb in its place in 1 automation',
      'automations': [
        {'id': 'evening', 'name': 'Evening'},
      ],
    };
    await pump(tester, engine);
    await openDevicePage(tester, 'desk_lamp');
    await openSectionKey(tester, 'device-more-desk_lamp');
    await tapKey(tester, 'device-remove-desk_lamp');
    await tapKey(tester, 'remove-stand-in');
    await tapKey(tester, 'stand-in-pick-hall_bulb');
    expect(engine.callsOf('device.replace').first.$2, {
      'from': 'desk_lamp',
      'to': 'hall_bulb',
      'dryRun': true,
    });
    await tapKey(tester, 'confirm');
    expect(engine.callsOf('device.replace').last.$2, {
      'from': 'desk_lamp',
      'to': 'hall_bulb',
    });
    expect(engine.callsOf('device.remove').single.$2, {'id': 'desk_lamp'});
  });

  testWidgets('a new room is one tap: the usual names are chips', (
    tester,
  ) async {
    engine.answers['room.save'] = {'ok': true, 'id': 'kitchen'};
    await pumpPage(tester, engine, const RoomsPage());
    await tapKey(tester, 'rooms-add');
    expect(_key('prompt-suggestion-Living room'), findsOneWidget);
    await tapKey(tester, 'prompt-suggestion-Kitchen');
    await tapKey(tester, 'prompt-save');
    expect(engine.callsOf('room.save').single.$2['name'], 'Kitchen');
  });

  testWidgets('the reset step is drawn, and says what to do', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpPage(
      tester,
      engine,
      const Scaffold(body: ResetDrawing(bridge: false)),
    );
    expect(find.byType(OmniIconBox), findsNWidgets(6));
    expect(
      find.bySemanticsLabel(RegExp('off and on three times')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  test('a kind says what it needs before its first step, in the engine\'s '
      'words', () {
    expect(
      driverNeeds({'needs': 'Needs its bridge on this Wi-Fi'}),
      'Needs its bridge on this Wi-Fi',
    );
    expect(driverNeeds({'settings': []}), isNull);
  });

  testWidgets('Alerts says when the phone blocks notifications, with Turn on', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1236, 5400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(engine),
          phoneSwitchesProvider.overrideWithValue(
            FakeSwitches({'notifications': false}),
          ),
        ],
        child: MaterialApp(
          theme: omniTheme(),
          scaffoldMessengerKey: messengerKey,
          home: const AlertsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_key('alerts-blocked'), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
  });

  testWidgets('the logbook narrows to one room and one day', (tester) async {
    await pumpPage(tester, engine, const LogbookPage());
    await tapKey(tester, 'logbook-thing');
    await tapKey(tester, 'logbook-room-study');
    expect(engine.callsOf('logbook.list').last.$2['room'], 'study');
    await tapKey(tester, 'logbook-day');
    await tapKey(tester, 'logbook-day-1');
    final args = engine.callsOf('logbook.list').last.$2;
    expect(args['room'], 'study');
    expect(args['day'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
  });
}
