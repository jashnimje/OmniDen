import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/devices/open_device.dart';

import 'fake_engine.dart';
import 'screen_harness.dart';

/// The generic device page draws a remote, a typed command and a reading
/// on the design components, never as raw engine values
/// (docs/design/ui-system-design.md, Before batch 0).
Map<String, Object?> _remoteThing(String id, List<String> keys) => {
  'id': id,
  'name': 'Box $id',
  'driver': 'box_$id',
  'online': true,
  'state': {'title': 'Evening news', 'state': true},
  'capabilities': [
    {'id': 'power', 'type': 'toggle', 'label': 'Power', 'stateKey': 'state'},
    {
      'id': 'remote',
      'type': 'dpad_remote',
      'label': 'Remote',
      'params': {
        'value': {'type': 'enum', 'values': keys},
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

void main() {
  const lowercase = ['up', 'down', 'left', 'right', 'ok', 'back', 'home'];
  const capitalised = ['Up', 'Down', 'Left', 'Right', 'Select', 'Back', 'Home'];

  for (final (name, keys) in [
    ('the TV makes\' key names', lowercase),
    ('the media centre\'s key names', capitalised),
  ]) {
    testWidgets('no label on the page is a raw key name, with $name', (
      tester,
    ) async {
      final engine = FakeEngine()..devices = [_remoteThing('a', keys)];
      await pumpScreen(tester, engine, const DeviceRoute(id: 'a'));
      expect(find.byType(OmniDPad), findsOneWidget);
      final shown = [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if (t.data != null) t.data!,
      ];
      for (final k in keys) {
        expect(shown, isNot(contains(k)), reason: k);
      }
      expect(find.byType(OutlinedButton), findsNothing);

      // Each key still sends the engine's own name.
      await tester.tap(find.byKey(ValueKey('remote-a.remote.${keys[4]}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('remote-a.remote.${keys[5]}')));
      await tester.pumpAndSettle();
      expect(
        [
          for (final c in engine.callsOf('device.invoke'))
            (c.$2['params']! as Map)['value'],
        ],
        [keys[4], keys[5]],
      );
    });
  }

  testWidgets('the typed command is a labelled field that sends and clears', (
    tester,
  ) async {
    final engine = FakeEngine()..devices = [_remoteThing('a', lowercase)];
    await pumpScreen(tester, engine, const DeviceRoute(id: 'a'));
    expect(find.byType(OmniTextField), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('text-a.send_text')),
      'hi',
    );
    await tester.tap(find.byKey(const ValueKey('text-send-a.send_text')));
    await tester.pumpAndSettle();
    expect(engine.callsOf('device.invoke').single.$2['params'], {
      'value': 'hi',
    });
    expect(find.text('hi'), findsNothing);
  });

  testWidgets('a reading is a list row, and the hero says it', (tester) async {
    final engine = FakeEngine()..devices = [_remoteThing('a', lowercase)];
    await pumpScreen(tester, engine, const DeviceRoute(id: 'a'));
    expect(find.byType(ListTile), findsNothing);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('sensor-a.title')),
        matching: find.byType(OmniListRow),
      ),
      findsOneWidget,
    );
    final hero = tester.widget<OmniHeroCard>(find.byType(OmniHeroCard));
    expect(hero.title, 'On');
    expect(hero.subtitle, 'What is playing: Evening news');
  });
}
