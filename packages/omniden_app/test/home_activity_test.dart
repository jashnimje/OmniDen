import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/history_calls.dart';
import 'package:omniden_app/api/houses_calls.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/home/home_activity.dart';
import 'package:omniden_engine/omniden_engine.dart';

import 'fake_engine.dart';
import 'section_helpers.dart';

/// A light on the virtual transport: commands are taken as sent.
const _light = {
  'schemaVersion': 1,
  'id': 'activity_lamp',
  'name': 'Activity lamp',
  'category': 'lighting',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power',
      'command': {'set': 'power', 'value': '{{value}}'},
      'stateJsonPath': r'$.power',
    },
  ],
};

/// Home's Activity lists what changed and ran today, as its words say:
/// device changes by anyone and automation runs, one line per thing, the
/// newest few, and See all for the logbook.
void main() {
  final now = DateTime.now();
  String at(Duration ago) => now.subtract(ago).toUtc().toIso8601String();

  Map<String, Object?> line(
    String kind,
    String title,
    String text,
    Duration ago, {
    int count = 1,
    String? outcome,
  }) => {
    'at': at(ago),
    'kind': kind,
    'title': title,
    'text': text,
    'count': count,
    'outcome': ?outcome,
  };

  testWidgets('four light changes today read as one line, and the '
      'summary counts them', (tester) async {
    // The real engine's reply for a light switched four times today,
    // asked with the app's own arguments.
    late Map<String, Object?> reply;
    await tester.runAsync(() async {
      final home = await Directory.systemTemp.createTemp('omni_activity');
      final engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
      );
      try {
        await engine.handle('driver.register', {'manifest': _light});
        await engine.handle('device.add', {
          'id': 'desk',
          'name': 'Desk lamp',
          'driver': 'activity_lamp',
        });
        for (final on in [true, false, true, false]) {
          await engine.handle('device.invoke', {
            'id': 'desk',
            'capability': 'power',
            'params': {'value': on},
          });
        }
        reply = await engine.handle(
          HistoryCalls.homeActivity,
          HistoryCalls.activityArgs(limit: HomeActivityNotifier.shown),
        );
      } finally {
        await engine.close();
        await home.delete(recursive: true);
      }
    });
    expect(reply['ok'], isTrue, reason: '$reply');

    final engine = FakeEngine()..answers[HistoryCalls.homeActivity] = reply;
    await pumpApp(tester, engine);
    final section = find.byKey(const ValueKey('home-activity'));
    await tester.ensureVisible(section);
    expect(
      find.descendant(of: section, matching: find.text('Nothing yet today')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: section,
        matching: find.text('4 things happened today'),
      ),
      findsOneWidget,
    );
    await openSectionKey(tester, 'home-activity');
    expect(find.byKey(const ValueKey('home-activity-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-activity-1')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-activity-0')),
        matching: find.text('Turned off by you, 4 changes today'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('home-activity-none')), findsNothing);
  });

  group('with lines from the engine', () {
    late FakeEngine engine;

    setUp(() {
      engine = FakeEngine()
        ..answers[HistoryCalls.homeActivity] = {
          'ok': true,
          'changes': 9,
          'things': 6,
          'complete': true,
          'entries': [
            line(
              'automation',
              'Good night',
              'Did not finish',
              const Duration(minutes: 1),
              outcome: 'failed',
            ),
            line(
              'device',
              'Desk lamp',
              'Turned off by Good night, 4 changes today',
              const Duration(minutes: 2),
              count: 4,
            ),
            line(
              'device',
              'Hall light',
              'Stopped answering',
              const Duration(minutes: 3),
            ),
            line(
              'device',
              'Porch light',
              'Turned on',
              const Duration(minutes: 4),
            ),
            line(
              'automation',
              'Morning',
              'Ran, 2 runs today',
              const Duration(minutes: 5),
              count: 2,
            ),
          ],
        };
    });

    testWidgets('asks for the phone\'s today and the newest few, shows each '
        'line, marks a failed run, and See all opens the logbook', (
      tester,
    ) async {
      await pumpApp(tester, engine);
      final asked = engine.callsOf(HistoryCalls.homeActivity).last.$2;
      final today =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      expect(asked['day'], today);
      expect(asked['utcOffsetMinutes'], now.timeZoneOffset.inMinutes);
      expect(asked['limit'], HomeActivityNotifier.shown);
      expect(find.text('9 things happened today'), findsOneWidget);

      await openSectionKey(tester, 'home-activity');
      for (final (i, title, text) in [
        (0, 'Good night', 'Did not finish'),
        (1, 'Desk lamp', 'Turned off by Good night, 4 changes today'),
        (2, 'Hall light', 'Stopped answering'),
        (3, 'Porch light', 'Turned on'),
        (4, 'Morning', 'Ran, 2 runs today'),
      ]) {
        final row = find.byKey(ValueKey('home-activity-$i'));
        expect(row, findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.text(title)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text(text)),
          findsOneWidget,
        );
      }
      final failed = find.byKey(const ValueKey('home-activity-0'));
      expect(tester.widget<OmniListRow>(failed).dot, StatusKind.problem);
      expect(
        tester
            .widget<OmniListRow>(find.byKey(const ValueKey('home-activity-1')))
            .dot,
        isNull,
      );
      expect(
        find.descendant(
          of: failed,
          matching: find.bySemanticsLabel(RegExp('^Good night, Did not')),
        ),
        findsOneWidget,
      );

      engine.answers[HistoryCalls.logbookList] = {'ok': true, 'entries': []};
      final all = find.byKey(const ValueKey('home-activity-logbook'));
      await tester.ensureVisible(all);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: all, matching: find.text('See all')),
        findsOneWidget,
      );
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('logbook-page')), findsOneWidget);
    });

    testWidgets('reads again once after a burst of changes', (tester) async {
      await pumpApp(tester, engine);
      final before = engine.callsOf(HistoryCalls.homeActivity).length;
      for (var i = 0; i < 5; i++) {
        engine.eventsOut.add({
          'event': 'device.stateChanged',
          'device': {'id': 'desk', 'state': <String, Object?>{}},
        });
      }
      engine.answers[HistoryCalls.homeActivity] = {
        'ok': true,
        'changes': 10,
        'complete': true,
        'entries': const [],
      };
      await tester.pump(HomeActivityNotifier.settle);
      await tester.pumpAndSettle();
      expect(engine.callsOf(HistoryCalls.homeActivity).length, before + 1);
      expect(find.text('10 things happened today'), findsOneWidget);

      // A read that fails keeps what is shown.
      engine.answers[HistoryCalls.homeActivity] = {
        'ok': false,
        'error': {'type': 'timeout', 'message': 'no answer'},
      };
      engine.eventsOut.add({'event': 'run.finished'});
      await tester.pump(HomeActivityNotifier.settle);
      await tester.pumpAndSettle();
      expect(find.text('10 things happened today'), findsOneWidget);
    });
  });

  testWidgets('a day with nothing yet says so in words', (tester) async {
    final engine = FakeEngine()
      ..answers[HistoryCalls.homeActivity] = {
        'ok': true,
        'changes': 0,
        'complete': true,
        'entries': const [],
      };
    await pumpApp(tester, engine);
    expect(find.text('Nothing yet today'), findsOneWidget);
    await openSectionKey(tester, 'home-activity');
    expect(find.byKey(const ValueKey('home-activity-none')), findsOneWidget);
    expect(
      find.text('What runs and changes today shows here.'),
      findsOneWidget,
    );
  });

  testWidgets('an engine that cannot answer says so, and keeps See all', (
    tester,
  ) async {
    final engine = FakeEngine()
      ..answers[HistoryCalls.homeActivity] = {
        'ok': false,
        'error': {'type': 'unknown_command', 'message': 'home.activity'},
      };
    await pumpApp(tester, engine);
    expect(find.text('Did not load'), findsOneWidget);
    await openSectionKey(tester, 'home-activity');
    expect(find.byKey(const ValueKey('home-activity-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-activity-logbook')), findsOneWidget);
  });

  test('the summary counts every change of the day', () {
    HomeActivityRead read(int changes, {bool complete = true}) =>
        HomeActivityRead(lines: const [], changes: changes, complete: complete);
    expect(activitySummary(null), 'Loading');
    expect(activitySummary(read(0)), 'Nothing yet today');
    expect(activitySummary(read(1)), '1 thing happened today');
    expect(activitySummary(read(4)), '4 things happened today');
    expect(
      activitySummary(read(2000, complete: false)),
      'More than 2000 things happened today',
    );
  });

  test('it is read for the house in view', () {
    expect(
      HousesCalls.withHouse(HistoryCalls.homeActivity, const {}, 'cabin'),
      {HousesCalls.houseArg: 'cabin'},
    );
  });
}
