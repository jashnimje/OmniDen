import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/add/add_by_hand_page.dart';
import 'package:omniden_app/ui/automations/rule_editor.dart';
import 'package:omniden_app/ui/devices/devices_screen.dart';
import 'package:omniden_app/ui/devices/open_device.dart';
import 'package:omniden_app/ui/onboarding/home_setup.dart';
import 'package:omniden_app/ui/settings/appearance_page.dart';
import 'package:omniden_app/ui/settings/rooms_page.dart';
import 'package:omniden_app/ui/settings/settings_screen.dart';
import 'package:omniden_app/ui/tv/tv_page.dart';

import '../add_flow_test.dart' show drivers;
import '../fake_engine.dart';
import '../home_devices_test.dart' show household;
import '../tv_fixtures.dart';
import 'golden_harness.dart';

/// One screen per page template, in both themes, and the list and detail
/// pages at the two wider windows. Each is compared with its golden, so a
/// change to a token, a component or a template shows here as an image
/// diff before it reaches a person.

const _rule = <String, Object?>{
  'name': 'Arrive home',
  'when': [
    {
      'on': 'jade.home',
      'change': {'to': true},
    },
  ],
  'then': [
    {
      'do': 'desk_lamp.power',
      'params': {'value': true},
    },
    {'wait': 3000},
  ],
};

/// A device the app has no page of its own for, with a remote, a typed
/// command and a reading: the generic device page draws all three.
Map<String, Object?> mediaBox() => {
  'id': 'media_box',
  'name': 'Media box',
  'driver': 'media_box',
  'room': 'Lounge',
  'roomId': 'lounge',
  'online': true,
  'state': {'title': 'Evening news'},
  'capabilities': [
    {
      'id': 'remote',
      'type': 'dpad_remote',
      'label': 'Remote',
      'params': {
        'value': {
          'type': 'string',
          'values': ['up', 'down', 'left', 'right', 'ok', 'back', 'home'],
        },
      },
    },
    {
      'id': 'send_text',
      'type': 'text_command',
      'label': 'Type text',
      'params': {
        'value': {'type': 'string'},
      },
    },
    {
      'id': 'title',
      'type': 'sensor',
      'label': 'What is playing',
      'stateKey': 'title',
    },
  ],
};

FakeEngine _withMediaBox() {
  final engine = household();
  engine.devices = [
    ...(engine.answers['device.list']!['devices']! as List)
        .cast<Map<String, Object?>>(),
    mediaBox(),
  ];
  return engine;
}

typedef _Case = Future<void> Function(
  WidgetTester tester,
  Size size,
  Brightness b,
);

final _cases = <String, (_Case, {bool wide})>{
  // TabPage, list mode.
  'tab-settings': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      household(),
      const SettingsScreen(),
      size: size,
      brightness: b,
      pushed: false,
    ),
    wide: true,
  ),
  // TabPage.custom.
  'tab-devices': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      household(),
      const DevicesScreen(),
      size: size,
      brightness: b,
      pushed: false,
    ),
    wide: false,
  ),
  // ListPage.
  'list-rooms': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      household(),
      const RoomsPage(),
      size: size,
      brightness: b,
    ),
    wide: true,
  ),
  // DetailPage: a light.
  'detail-light': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      household(),
      const DeviceRoute(id: 'desk_lamp'),
      size: size,
      brightness: b,
    ),
    wide: true,
  ),
  // DetailPage: the generic page with a remote, a typed command and a
  // reading.
  'detail-generic': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      _withMediaBox(),
      const DeviceRoute(id: 'media_box'),
      size: size,
      brightness: b,
    ),
    wide: false,
  ),
  // DetailPage.custom: the TV.
  'detail-tv': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      tvEngine(),
      const TvPage(id: tvId, name: 'Lounge TV'),
      size: size,
      brightness: b,
      overrides: [
        phoneFilesProvider.overrideWithValue(FakePhoneFiles()),
        tvPollProvider.overrideWithValue(const Duration(hours: 1)),
      ],
    ),
    wide: false,
  ),
  // FormPage.instant.
  'form-appearance': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      FakeEngine(),
      const AppearancePage(),
      size: size,
      brightness: b,
    ),
    wide: false,
  ),
  // FormPage.
  'form-add': (
    (tester, size, b) {
      final engine = FakeEngine()..answers['driver.list'] = drivers;
      return pumpGoldenScreen(
        tester,
        engine,
        const AddByHandPage(driver: 'philips_hue_light'),
        size: size,
        brightness: b,
      );
    },
    wide: false,
  ),
  // EditorPage.
  'editor-rule': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      household(),
      const RuleEditorPage(initial: _rule),
      size: size,
      brightness: b,
    ),
    wide: false,
  ),
  // StepFlow.
  'flow-setup': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      household(),
      const HomeSetupPage(),
      size: size,
      brightness: b,
    ),
    wide: false,
  ),
  // showPickerSheet, over the light's page.
  'sheet-picker': (
    (tester, size, b) async {
      await pumpGoldenScreen(
        tester,
        household(),
        const DeviceRoute(id: 'desk_lamp'),
        size: size,
        brightness: b,
      );
      await openSectionKey(tester, 'device-more-desk_lamp');
      final room = find.byKey(const ValueKey('device-room-desk_lamp'));
      await tester.ensureVisible(room);
      await tester.pumpAndSettle();
      await tester.tap(room);
      await tester.pumpAndSettle();
    },
    wide: false,
  ),
};

void main() {
  setUpGoldens();

  for (final MapEntry(key: name, value: (run, wide: wide)) in _cases.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (tester) async {
        await run(tester, phone, b);
        await expectGolden('${b.name}/$name');
      });
    }
    if (wide) {
      for (final (label, size) in [('900', medium), ('1280', large)]) {
        testWidgets('$name, dark, $label dp', (tester) async {
          await run(tester, size, Brightness.dark);
          await expectGolden('wide/$name-$label');
        });
      }
    }
  }
}
