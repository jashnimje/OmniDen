import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/settings/security_page.dart';

import 'automations_fixtures.dart' show tapKey;
import 'fake_engine.dart';
import 'screen_harness.dart';

/// Security until sensors exist (gap 9 of docs/design/ui-system-design.md):
/// a teaching empty state with Choose sensors as its one button, then Arm
/// away as the one primary once there is something to watch.

Map<String, Object?> _status({
  List<Map<String, Object?>> sensors = const [],
  List<Map<String, Object?>> choices = const [
    {
      'ref': 'hall.occupancy',
      'thing': 'hall',
      'name': 'Hall sensor',
      'key': 'occupancy',
      'label': 'Motion',
      'kind': 'motion',
      'trips': true,
    },
  ],
}) => {
  'ok': true,
  'house': 'home',
  'state': 'disarmed',
  'words': 'Off',
  'mode': null,
  'trippedBy': null,
  'settings': {
    'sensors': sensors,
    'entryDelaySeconds': 30,
    'exitDelaySeconds': 60,
    'sirens': const <String>[],
    'notify': true,
  },
  'sensorChoices': choices,
  'sirenChoices': const <Object?>[],
};

/// The kinds of every [OmniButton] on screen, by key.
Map<String, OmniButtonKind> _buttons(WidgetTester tester) => {
  for (final b in tester.widgetList<OmniButton>(find.byType(OmniButton)))
    if (b.key case ValueKey<String>(:final value)) value: b.kind,
};

void main() {
  late FakeEngine engine;

  setUp(() => engine = FakeEngine());

  testWidgets('with no sensor the page is an empty state with one button, '
      'and no Off hero', (tester) async {
    engine.answers['security.get'] = _status();
    await pumpScreen(tester, engine, const SecurityPage());
    final empty = find.byKey(const ValueKey('security-not-set-up'));
    expect(empty, findsOneWidget);
    expect(tester.widget(empty), isA<OmniEmptyState>());
    expect(find.text('Nothing is watched yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('security-state')), findsNothing);
    expect(find.byType(OmniBanner), findsNothing);
    expect(_buttons(tester), {
      'security-choose-sensors': OmniButtonKind.primary,
    });
    expect(find.byKey(const ValueKey('security-automations')), findsNothing);

    await tapKey(tester, 'security-choose-sensors');
    expect(find.text('Hall sensor'), findsOneWidget);
  });

  testWidgets('with nothing that reports motion or a door it says to add a '
      'sensor first', (tester) async {
    engine.answers['security.get'] = _status(choices: const []);
    await pumpScreen(tester, engine, const SecurityPage());
    expect(find.textContaining('add a sensor first'), findsOneWidget);
  });

  testWidgets('once a sensor counts, Arm away is the one primary and the '
      'others are ghost', (tester) async {
    engine.answers['security.get'] = _status(
      sensors: const [
        {
          'ref': 'hall.occupancy',
          'trips': true,
          'away': true,
          'home': false,
          'instant': false,
        },
      ],
    );
    await pumpScreen(tester, engine, const SecurityPage());
    expect(find.byKey(const ValueKey('security-not-set-up')), findsNothing);
    expect(find.byKey(const ValueKey('security-state')), findsOneWidget);
    expect(_buttons(tester), {
      'security-arm-away': OmniButtonKind.primary,
      'security-arm-home': OmniButtonKind.ghost,
      'security-disarm': OmniButtonKind.ghost,
    });
  });
}
