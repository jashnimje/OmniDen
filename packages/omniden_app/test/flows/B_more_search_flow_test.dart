// ignore_for_file: file_names
// Flows on the real engine: the Automations tab's More group, each row a
// page of its own, and Help in the header's More menu; the search bar
// running an automation that waits for approval and a step that runs a
// command on a computer.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/automations/removed_page.dart';
import 'package:omniden_app/ui/automations/review_page.dart';
import 'package:omniden_app/ui/settings/variables_page.dart';

import 'B_harness.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

/// A computer whose one step runs a harmless command here: every step on
/// it is high risk.
const _host = {
  'schemaVersion': 1,
  'id': 'test_host',
  'name': 'Host',
  'category': 'computer',
  'transport': {'type': 'exec', 'host': 'local'},
  'capabilities': [
    {
      'id': 'say',
      'type': 'action',
      'label': 'Say hello',
      'command': ['/usr/bin/true'],
    },
  ],
};

Future<void> _addHost(RealHome home) async {
  await home.ok('driver.register', {'manifest': _host});
  await home.ok('device.add', {
    'id': 'mac',
    'name': 'Mac',
    'driver': 'test_host',
    'host': 'local',
  });
}

/// Types [text] in the search bar and presses enter once it is read.
Future<void> _search(RealHome home, String text) async {
  await home.tapKey('open-search');
  await home.tester.enterText(_key('command-bar'), text);
  await home.waitFor(_key('search-do-it'));
  await home.tester.testTextInput.receiveAction(TextInputAction.done);
  await home.settle();
}

void main() {
  testWidgets('each row of More opens its own page, and back returns', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.openTab('Automations');
    final more = _key('automations-more');
    await tester.scrollUntilVisible(
      more,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    for (final (row, page) in <(String, Finder)>[
      ('automations-helpers', _key('home-helpers-page')),
      ('automations-saved-values', find.byType(VariablesPage)),
      ('automations-ideas', _key('ideas-page')),
      ('automations-removed', find.byType(RemovedPage)),
    ]) {
      // One group, each row with a forward chevron.
      expect(
        find.descendant(of: more, matching: _key(row)),
        findsOneWidget,
        reason: row,
      );
      await home.tapKey(row);
      expect(page, findsOneWidget, reason: row);
      await home.back();
      expect(page, findsNothing, reason: row);
    }
    // What each page holds: the helpers and a template to start from.
    await home.tapKey('automations-helpers');
    expect(_key('helpers-sun-lighting'), findsOneWidget);
    expect(_key('helpers-away-lighting'), findsOneWidget);
    await home.back();
    await home.tapKey('automations-ideas');
    expect(_key('ideas-templates'), findsOneWidget);
    await home.back();
  });

  testWidgets('Help is in the header\'s More menu', (tester) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.openTab('Automations');
    expect(_key('help-automations'), findsNothing);
    await home.tapKey('automations-menu');
    await home.tapKey('automations-menu-help');
    expect(_key('help-sheet-automations'), findsOneWidget);
  });

  testWidgets('search opens the review of an automation that waits for '
      'approval, and does not run it', (tester) async {
    final home = await RealHome.open(tester);
    await _addHost(home);
    final saved = await home.ok('automation.save', {
      'form': 'rule',
      'trusted': false,
      'spec': {
        'id': 'say_hi',
        'name': 'Say hi',
        'when': [
          {'time': '09:00'},
        ],
        'then': [
          {'do': 'mac.say'},
        ],
      },
    });
    expect(saved['approved'], isFalse);
    await home.pumpApp();
    await _search(home, 'run say hi');
    expect(find.byType(ReviewPage), findsOneWidget);
    expect(find.textContaining('waits for your approval'), findsWidgets);
    expect(home.client.calls, isNot(contains('flow.run')));
  });

  testWidgets('search asks before a step that runs a command on a '
      'computer', (tester) async {
    final home = await RealHome.open(tester);
    await _addHost(home);
    await home.pumpApp();
    await _search(home, 'mac say');
    expect(find.text('Run Say hello?'), findsOneWidget);
    await home.tapKey('confirm-cancel');
    expect(home.client.calls, isNot(contains('device.invoke')));

    // The Do it card runs the same line.
    await home.tapKey('search-do-it');
    await home.tapKey('confirm');
    expect(home.client.calls, contains('device.invoke'));
    expect(_key('command-summary'), findsOneWidget);
  });
}
