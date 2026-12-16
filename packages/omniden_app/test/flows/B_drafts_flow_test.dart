// ignore_for_file: file_names
// Flows of drafts on the real engine: deleting one, with Undo; a second
// Save as draft of the same rule replacing the first; and a draft whose
// saved rule was removed opening as a new rule.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'B_harness.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

const _evening = {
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
};

Future<List<Map<Object?, Object?>>> _drafts(RealHome home) async => [
  for (final d in (await home.ok('automation.draft.list'))['drafts'] as List)
    d as Map,
];

/// Opens the saved rule Evening, adds the hall light, and leaves it as a
/// draft.
Future<void> _draftOfEvening(RealHome home) async {
  await home.openTab('Automations');
  await home.tapKey('automation-evening');
  await home.tapKey('rule-add-a-step');
  await home.tapKey('add-part-then');
  await home.tapKey('quick-hall-on');
  await home.back();
  await home.tapKey('leave-save-draft');
}

void main() {
  testWidgets('a draft is deleted from its menu, and Undo brings it back', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.ok('automation.draft.save', {'spec': _evening});
    await home.pumpApp();
    await home.openTab('Automations');
    final id = (await _drafts(home)).single['id'];
    await home.tapKey('draft-$id');
    await home.tapKey('rule-menu');
    await home.tapKey('rule-delete-draft');
    expect(await _drafts(home), isEmpty);
    await home.waitFor(_key('automations-list'));
    expect(_key('draft-$id'), findsNothing);
    await home.tapUndo();
    expect([for (final d in await _drafts(home)) d['id']], [id]);
    await home.waitFor(_key('draft-$id'));
  });

  testWidgets('a second Save as draft of one rule replaces the first', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': _evening,
    });
    await home.pumpApp();
    await _draftOfEvening(home);
    await _draftOfEvening(home);
    final drafts = await _drafts(home);
    expect(drafts, hasLength(1), reason: '$drafts');
    expect(drafts.single['editing'], 'evening');
  });

  testWidgets('a draft whose rule was removed opens and saves as a new '
      'rule', (tester) async {
    final home = await RealHome.open(tester);
    await home.ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': _evening,
    });
    await home.ok('automation.draft.save', {
      'spec': {..._evening, 'name': 'Evening two'},
      'editing': 'evening',
    });
    await home.ok('automation.remove', {'id': 'evening'});
    await home.pumpApp();
    await home.openTab('Automations');
    final id = (await _drafts(home)).single['id'];
    await home.tapKey('draft-$id');
    expect(find.textContaining('saves as a new one'), findsOneWidget);
    expect(find.textContaining('No automation'), findsNothing);
    expect(_key('rule-save'), findsOneWidget);
    await home.tapKey('rule-save');
    final ids = [
      for (final a in (await home.ok('automation.list'))['automations'] as List)
        (a as Map)['id'],
    ];
    // The draft keeps the id it had, now free again.
    expect(ids, ['evening']);
    expect(await _drafts(home), isEmpty);
  });
}
