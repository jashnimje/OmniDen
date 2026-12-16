// ignore_for_file: file_names
// Flows of the rule editor on the real engine: building, testing and
// saving a rule with each kind of WHEN, with ONLY IF checks, the step
// library saying why a kind cannot be used, saving with errors and with
// what a rule still needs, leaving an edited rule as a draft, templates
// and the ideas offered after an add.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/devices/stand_in.dart' show showAddedNext;

import 'B_harness.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

/// Opens New, then a blank rule.
Future<void> _newRule(RealHome home) async {
  await home.openTab('Automations');
  // With nothing yet, the empty state has New in place of the button.
  await home.tapKey(
    _key('new-rule').evaluate().isEmpty ? 'automations-empty-new' : 'new-rule',
  );
  await home.tapKey('new-blank-rule');
}

/// Picks the first THEN: the desk lamp on, from its quick button.
Future<void> _lampOn(RealHome home) async {
  await home.tapText('Choose what it does');
  await home.tapKey('quick-lamp-on');
}

/// Saves the rule, naming it [name] when it asks.
Future<void> _save(RealHome home, String name) async {
  await home.tapKey('rule-save');
  if (_key('prompt-field').evaluate().isNotEmpty) {
    await home.tester.enterText(_key('prompt-field'), name);
    await home.tapKey('prompt-save');
  }
}

Future<Map<String, Object?>> _spec(RealHome home, String id) async =>
    Map<String, Object?>.from(
      (await home.ok('automation.get', {'id': id}))['spec'] as Map,
    );

/// The one WHEN item of rule [id] as the engine keeps it.
Future<Map<String, Object?>> _when(RealHome home, String id) async {
  final when = (await _spec(home, id))['when'] as List;
  expect(when, hasLength(1));
  final item = when.single;
  return item is Map ? Map<String, Object?>.from(item) : {'$item': true};
}

void main() {
  testWidgets('a rule at a time is built, test run and saved', (tester) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await _newRule(home);
    await home.tapText('Choose what starts it');
    await home.tapKey('pick-time');
    await home.tapKey('form-done');
    await _lampOn(home);

    // Test run works before the rule has a name, sends nothing and says
    // what would happen.
    await home.tapKey('rule-test');
    expect(find.textContaining('Nothing was sent'), findsOneWidget);
    expect(find.textContaining('Name'), findsNothing);
    expect((await home.state('lamp'))['power'], isNot(isTrue));
    await home.back();

    await _save(home, 'Morning lamp');
    await home.waitFor(find.text('Saved Morning lamp'));
    expect(await _when(home, 'morning_lamp'), containsPair('time', '18:00'));
    expect(_key('automation-morning_lamp'), findsOneWidget);
    // The card reads when it runs and when it runs next, each part whole.
    expect(_key('when-morning_lamp'), findsOneWidget);
    expect(_key('next-run-morning_lamp'), findsOneWidget);

    // Run by hand from the engine, it turns the lamp on for real.
    await home.ok('automation.run', {'id': 'morning_lamp'});
    expect((await home.state('lamp'))['power'], isTrue);
  });

  // Each kind of WHEN that opens filled in: its words on the card, and
  // the engine keeping it.
  const kinds = {
    'pick-interval': ('Every 10 min', 'interval'),
    'pick-manual': ('I run it', 'manual'),
    'pick-engine-start': ('Omni Den starts', 'event'),
    'pick-home': ('I get home', 'on'),
    'pick-people': ('The first person gets home', 'people'),
    'pick-house-mode': ('The mode changes', 'on'),
    'pick-timer-ends': ('A timer ends', 'on'),
  };
  for (final MapEntry(key: pick, value: (words, kind)) in kinds.entries) {
    testWidgets('a rule with the WHEN $pick saves and lists', (tester) async {
      final home = await RealHome.open(tester);
      await home.pumpApp();
      await _newRule(home);
      await home.tapText('Choose what starts it');
      await home.tapKey(pick);
      // A kind with nothing to choose is added on the tap.
      if (_key('form-done').evaluate().isNotEmpty) {
        await home.tapKey('form-done');
      }
      expect(find.textContaining(words), findsWidgets);
      await _lampOn(home);
      await _save(home, 'Rule $kind');
      final id = 'rule_$kind';
      final when = await _when(home, id);
      expect(
        when.keys.any((k) => k.startsWith(kind)),
        isTrue,
        reason: '$pick saved as $when',
      );
      expect(_key('automation-$id'), findsOneWidget);
    });
  }

  testWidgets('a sun rule is built once home has a location', (tester) async {
    final home = await RealHome.open(tester);
    await home.ok('home.location.set', {'latitude': 51.5, 'longitude': 0.0});
    await home.pumpApp();
    await _newRule(home);
    await home.tapText('Choose what starts it');
    await home.tapKey('pick-sun');
    await home.tapKey('form-done');
    await _lampOn(home);
    await _save(home, 'Lamp at dusk');
    expect((await _when(home, 'lamp_at_dusk')).keys, contains('sun'));
    final got = await home.ok('automation.get', {'id': 'lamp_at_dusk'});
    expect(got['enabled'], isTrue);
  });

  testWidgets('a rule on a device change starts from that device', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.ok('device.invoke', {
      'id': 'door',
      'capability': 'set_reading',
      'params': {'value': false},
    });
    await home.pumpApp();
    await _newRule(home);
    await home.tapText('Choose what starts it');
    await home.tapKey('pick-thing-door');
    await home.tap(
      find.byWidgetPredicate(
        (w) => '${w.key}'.contains("'opt-on-"),
        description: 'turns on',
      ),
    );
    await home.tapKey('form-done');
    await _lampOn(home);
    await _save(home, 'Door lamp');
    expect('${await _when(home, 'door_lamp')}', contains('door'));
  });

  testWidgets('ONLY IF checks are kept in order and hold on a run', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.ok('home.location.set', {'latitude': 51.5, 'longitude': 0.0});
    await home.pumpApp();
    await _newRule(home);
    await home.tapText('Choose what starts it');
    await home.tapKey('pick-manual');
    for (final pick in [
      'pick-presence',
      'pick-between',
      'pick-house-mode',
      'pick-days',
    ]) {
      await home.tapKey('rule-add-a-step');
      await home.tapKey('add-part-onlyIf');
      await home.tapKey(pick);
      if (pick == 'pick-days') await home.tapKey('days-weekends');
      await home.tapKey('form-done');
    }
    await _lampOn(home);
    await _save(home, 'Checked lamp');
    final onlyIf = (await _spec(home, 'checked_lamp'))['onlyIf'] as List;
    expect(onlyIf, hasLength(4));
    expect('${onlyIf[3]}', contains('sat'));
    expect(_key('automation-checked_lamp'), findsOneWidget);
  });

  testWidgets('a kind the home cannot use yet stays listed and says why', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await _newRule(home);
    await home.tapText('Choose what starts it');
    // No tag yet: the row says so instead of an example, and a tap keeps
    // the sheet open with the reason.
    await home.tapKey('pick-tag');
    expect(_key('pick-tag'), findsOneWidget);
    expect(
      find.text('No tags yet. Add one with Add, then come back'),
      findsOne,
    );
    // No broker yet: its form says what to set up first.
    await home.tapKey('pick-mqtt');
    expect(find.textContaining('Add a message broker first'), findsOneWidget);
  });

  testWidgets('Save waits for what is missing, and a rule that needs the '
      "home's location saves off and says so", (tester) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.openTab('Automations');
    // The ideas a light gets once added: on at sunset needs a location.
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    final shown = showAddedNext(navigator, id: 'lamp', name: 'Desk lamp');
    await home.settle();
    expect(find.text('Desk lamp on at sunset'), findsOneWidget);
    await home.tapKey('added-idea-0');
    await shown;

    // Taking the THEN out leaves Save saying what it waits for.
    await home.tap(find.byTooltip('Remove Desk lamp on').first);
    expect(find.text('Choose a THEN step to save.'), findsOneWidget);
    await home.tapKey('rule-save');
    expect(_key('prompt-field'), findsNothing);
    await _lampOn(home);

    await _save(home, 'Desk lamp on at sunset');
    expect(
      find.text(
        "Saved Desk lamp on at sunset. It stays off: Needs the home's "
        'location',
      ),
      findsOneWidget,
    );
    final got = await home.ok('automation.get', {
      'id': 'desk_lamp_on_at_sunset',
    });
    expect(got['enabled'], isFalse);
    expect(find.text("Off. Needs the home's location"), findsOneWidget);
  });

  testWidgets('leaving a new rule offers a draft that reopens and saves', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await _newRule(home);
    await home.tapText('Choose what starts it');
    await home.tapKey('pick-time');
    await home.tapKey('form-done');
    await home.back();
    expect(_key('leave-save-draft'), findsOneWidget);
    await home.tapKey('leave-save-draft');
    await home.waitFor(find.text('Kept as a draft. It does not run'));
    final drafts = (await home.ok('automation.draft.list'))['drafts'] as List;
    final id = (drafts.single as Map)['id'];
    expect(_key('draft-$id'), findsOneWidget);
    // Nothing runs while it is a draft.
    expect((await home.ok('automation.list'))['automations'], isEmpty);

    await home.tapKey('draft-$id');
    expect(find.textContaining('18:00'), findsWidgets);
    await _lampOn(home);
    await _save(home, 'Evening lamp');
    expect(await _when(home, 'evening_lamp'), containsPair('time', '18:00'));
    expect((await home.ok('automation.draft.list'))['drafts'], isEmpty);
    expect(_key('draft-$id'), findsNothing);
  });

  testWidgets('a draft of a saved rule reopens with its edits, not the saved '
      'rule', (tester) async {
    final home = await RealHome.open(tester);
    await home.ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'evening',
        'name': 'Evening',
        'when': [
          {'time': '18:00'},
        ],
        'then': [
          {
            'do': 'lamp.power',
            'params': {'value': true},
          },
        ],
      },
    });
    await home.pumpApp();
    await home.openTab('Automations');
    await home.tapKey('automation-evening');
    // Add a second THEN, then leave it as a draft.
    await home.tapKey('rule-add-a-step');
    await home.tapKey('add-part-then');
    await home.tapKey('quick-hall-on');
    await home.back();
    await home.tapKey('leave-save-draft');
    final drafts = (await home.ok('automation.draft.list'))['drafts'] as List;
    final draft = drafts.single as Map;
    expect(draft['editing'], 'evening');
    // The saved rule is as it was.
    expect((await _spec(home, 'evening'))['then'], hasLength(1));

    await home.tapKey('draft-${draft['id']}');
    expect(find.textContaining('Hall light'), findsWidgets);
    await home.tapKey('rule-save');
    expect((await _spec(home, 'evening'))['then'], hasLength(2));
    expect((await home.ok('automation.draft.list'))['drafts'], isEmpty);
  });

  testWidgets('leaving an untouched template asks nothing', (tester) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.openTab('Automations');
    await home.tapKey('automations-empty-new');
    await home.tapKey('template-arrive_home');
    if (_key('template-continue').evaluate().isNotEmpty) {
      await home.tapKey('template-continue');
    }
    await home.back();
    expect(_key('leave-save-draft'), findsNothing);
  });

  testWidgets('a template fills in with the home\'s things and saves', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.openTab('Automations');
    await home.tapKey('automations-empty-new');
    await home.tapKey('template-arrive_home');
    // Jade is the only person, so Who is filled in; the things are picked.
    await home.tapText('Desk lamp');
    await home.tapKey('template-continue');
    expect(_key('rule-save'), findsOneWidget);
    await _save(home, 'Arrive home');
    final spec = await _spec(home, 'arrive_home');
    expect('${spec['when']}', contains('jade'));
    expect(_key('automation-arrive_home'), findsOneWidget);
  });
}
