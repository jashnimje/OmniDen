import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/automations/automations.dart';
import 'package:omniden_app/ui/automations/rules_core_forms.dart'
    show HoldField;

import 'automations_fixtures.dart';
import 'fake_engine.dart';

/// The editor gaps of docs/design/ui-system-design.md from the walk of
/// two home apps, each as the flow a person takes: an example under every
/// kind, kinds that cannot be used yet that say why, the missing piece on
/// its step, saving a rule that still needs something, Test run with only
/// a Then, a draft on leaving, and how long a state has held.

const _base = <String, Object?>{
  'name': 'Evening',
  'when': [
    {'manual': true},
  ],
  'then': [
    {'notify': 'Hi'},
  ],
};

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late FakeEngine engine;

  setUp(() {
    engine = automationsEngine();
  });

  testWidgets('every kind in the library has an example under its name, and '
      'one this home cannot use says why when tapped', (tester) async {
    await pumpPushed(tester, engine, const RuleEditorPage(initial: _base));
    await tapAdd(tester, 'Add condition');
    // The household has a person, so presence is usable here. Between is a
    // time kind with its example.
    expect(find.text('like only between 22:00 and 6:00'), findsOneWidget);
    expect(
      find.text('like only if it is dark and someone is home'),
      findsNothing,
    );
    expect(find.text('like if it is dark and someone is home'), findsOneWidget);
  });

  testWidgets('with nobody set up, presence kinds stay listed and say why', (
    tester,
  ) async {
    engine.devices = [
      for (final d
          in (engine.answers['device.list']!['devices'] as List)
              .cast<Map<String, Object?>>())
        if (d['driver'] != 'person') d,
    ];
    await pumpPushed(tester, engine, const RuleEditorPage(initial: _base));
    await tapAdd(tester, 'Add condition');
    expect(_key('pick-presence'), findsOneWidget);
    await tapKey(tester, 'pick-presence');
    expect(find.textContaining("Nobody's phone says where they are"), findsOne);
    // Still in the library: nothing was added.
    expect(_key('pick-presence'), findsOneWidget);
  });

  testWidgets('Test run is there as soon as Then has a step, with no When', (
    tester,
  ) async {
    await pumpPushed(
      tester,
      engine,
      const RuleEditorPage(
        initial: {
          'name': 'Try',
          'when': <Object?>[],
          'then': [
            {'notify': 'Hi'},
          ],
        },
      ),
    );
    expect(buttonEnabled(tester, 'rule-test'), isTrue);
    expect(buttonEnabled(tester, 'rule-save'), isFalse);
    await tapKey(tester, 'rule-test');
    final rule = engine.callsOf('automation.dry_run').single.$2['spec'] as Map;
    expect(rule['when'], ['manual'], reason: 'tried as if run by hand');
  });

  testWidgets('a step that needs the home location says so on the step, and '
      'the rule saves off', (tester) async {
    engine.answerers['rule.words'] = (args) => {
      'ok': true,
      'parts': const <Object?>[],
      'sentence': const <Object?>[],
      'needs': [
        {
          'path': 'when[0]',
          'need': 'location',
          'words': "Needs the home's location",
        },
      ],
    };
    engine.answers['automation.save'] = {
      'ok': true,
      'id': 'sunset_lamp',
      'enabled': false,
      'needs': [
        {'path': 'when[0]', 'words': "Needs the home's location"},
      ],
    };
    await pumpPushed(
      tester,
      engine,
      const RuleEditorPage(
        initial: {
          'name': 'Sunset lamp',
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
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Needs the home's location"), findsOneWidget);
    await tapKey(tester, 'rule-save');
    expect(
      find.text("Saved Sunset lamp. It stays off: Needs the home's location"),
      findsOneWidget,
    );
  });

  testWidgets('leaving an edited automation can keep it as a draft, and the '
      'draft opens from Automations', (tester) async {
    engine.answers['automation.draft.save'] = {
      'ok': true,
      'draft': {'id': 'draft_1', 'name': 'Evening'},
    };
    await pumpPushed(
      tester,
      engine,
      const RuleEditorPage(
        initial: {
          'name': 'Evening',
          'when': [
            {'manual': true},
          ],
          'then': [
            {'wait': 3000},
            {'notify': 'Hi'},
          ],
        },
      ),
    );
    await tester.tap(find.byTooltip('Remove Wait 3 s'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_key('leave-save-draft'), findsOneWidget);
    await tapKey(tester, 'leave-save-draft');
    expect(find.byType(RuleEditorPage), findsNothing);
    final saved = engine.callsOf('automation.draft.save').single.$2;
    expect((saved['spec'] as Map)['name'], 'Evening');
    expect(engine.callsOf('automation.save'), isEmpty, reason: 'never runs');
  });

  testWidgets('drafts show on Automations and open in the editor', (
    tester,
  ) async {
    engine.answers['automation.draft.list'] = {
      'ok': true,
      'drafts': [
        {
          'id': 'draft_1',
          'name': 'Hall at night',
          'form': 'rule',
          'spec': {
            'name': 'Hall at night',
            'when': <Object?>[],
            'then': [
              {'notify': 'Hi'},
            ],
          },
        },
      ],
    };
    await pumpPage(tester, engine, const AutomationsScreen());
    expect(_key('draft-draft_1'), findsOneWidget);
    expect(find.text('Draft. It never runs until you save it'), findsOneWidget);
    await tapKey(tester, 'draft-draft_1');
    expect(find.byType(RuleEditorPage), findsOneWidget);
  });

  testWidgets('a rule saved with a missing piece reads Off and what it needs '
      'on its card', (tester) async {
    final rows = automationRows();
    rows[0] = {
      ...rows[0],
      'enabled': false,
      'needs': ["Needs the home's location"],
    };
    engine = automationsEngine(automations: rows);
    await pumpPage(tester, engine, const AutomationsScreen());
    expect(find.text("Off. Needs the home's location"), findsOneWidget);
  });

  testWidgets('a device condition can ask that its state has held a while', (
    tester,
  ) async {
    await pumpPushed(tester, engine, const RuleEditorPage(initial: _base));
    await tapAdd(tester, 'Add condition');
    await tester.enterText(find.byKey(const ValueKey('picker-search')), 'Desk');
    await tester.pumpAndSettle();
    await tapKey(tester, 'pick-thing-desk_lamp');
    await tapKey(tester, 'opt-on-state');
    expect(find.byType(HoldField), findsOneWidget);
    await tapText(tester, 'Once it stays');
    await tapKey(tester, 'form-done');
    await tapKey(tester, 'rule-save');
    expect(savedSpec(engine)['onlyIf'], [
      {'state': 'desk_lamp.state', 'op': '==', 'value': true, 'for': 300000},
    ]);
  });
}
