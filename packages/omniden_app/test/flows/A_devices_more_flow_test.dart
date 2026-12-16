// ignore_for_file: file_names
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_engine.dart';
import '../section_helpers.dart';

/// Devices from the whole app with the test engine: Find it on the
/// network offers only this device's finds, never another device already
/// in the home, and on a wide screen removing the device in the detail
/// pane leaves the pane.
void main() {
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> tap(WidgetTester tester, String k) async {
    await tester.ensureVisible(key(k).first);
    await tester.pumpAndSettle();
    await tester.tap(key(k).first);
    await tester.pumpAndSettle();
  }

  Map<String, Object?> bulb(String id, String name, {bool online = true}) => {
    ...FakeEngine.lamp(),
    'id': id,
    'name': name,
    if (!online) ...{'online': false, 'lastSeen': '2026-12-01T10:00:00Z'},
  };

  testWidgets('Find it on the network lists only finds that could be it', (
    tester,
  ) async {
    final engine = FakeEngine()
      ..devices = [
        bulb('desk_lamp', 'Desk lamp', online: false),
        bulb('hall_bulb', 'Hall bulb'),
      ];
    engine.answers['device.discover'] = {
      'ok': true,
      'found': [
        {'host': '192.168.1.41', 'name': 'Bulb', 'knownAs': 'hall_bulb'},
        {'host': '192.168.1.77', 'name': 'Bulb'},
        {'host': '192.168.1.40', 'name': 'Bulb', 'knownAs': 'desk_lamp'},
      ],
    };
    await pumpApp(tester, engine);
    await openDevicePage(tester, 'desk_lamp');
    await tap(tester, 'device-find');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(key('find-again-192.168.1.77'), findsOneWidget);
    expect(key('find-again-192.168.1.40'), findsOneWidget);
    // That one is the hall bulb, answering at its own address.
    expect(key('find-again-192.168.1.41'), findsNothing);
  });

  testWidgets('removing the device shown in the wide detail pane leaves the '
      'pane', (tester) async {
    final engine = FakeEngine()
      ..devices = [bulb('desk_lamp', 'Desk lamp'), bulb('hall_bulb', 'Hall')];
    engine.onCall = (command, args) {
      if (command == 'device.remove') {
        engine.devices = [bulb('hall_bulb', 'Hall')];
      }
    };
    await pumpApp(tester, engine);
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devices').last);
    await tester.pumpAndSettle();
    await tester.tap(key('device-row-desk_lamp'));
    await tester.pumpAndSettle();
    expect(key('device-page-desk_lamp'), findsOneWidget);
    await openSectionKey(tester, 'device-more-desk_lamp');
    await tap(tester, 'device-remove-desk_lamp');
    await tap(tester, 'confirm');
    expect(engine.callsOf('device.remove'), hasLength(1));
    expect(key('device-page-desk_lamp'), findsNothing);
    expect(find.text('This device is not here any more'), findsNothing);
    expect(find.text('Choose a device'), findsOneWidget);
  });

  testWidgets('the Lights page says each bulb is on or off by its own '
      'switch, and a row opens the bulb', (tester) async {
    final engine = FakeEngine()
      ..devices = [
        FakeEngine.lamp(state: const {'state': true, 'dimming': 30}),
      ];
    engine.answers['home.kinds'] = {
      'ok': true,
      'kinds': [
        {
          'kind': 'lights',
          'label': 'Lights, 1 on',
          'ids': ['desk_lamp'],
          'on': ['desk_lamp'],
        },
      ],
    };
    await pumpApp(tester, engine);
    await tap(tester, 'chip-kind-lights');
    // A bulb keeps its power under `state`, which the page reads.
    expect(
      find.descendant(of: key('kind-row-desk_lamp'), matching: find.text('On')),
      findsOneWidget,
    );
    expect(find.text('Not read yet'), findsNothing);
    await tap(tester, 'kind-row-desk_lamp');
    expect(key('device-page-desk_lamp'), findsOneWidget);
  });
}
