// The app fixes of verification round 1, area B, each with the check that
// fails without it. The flows they belong to are under test/flows/B_*.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_calls.dart';
import 'package:omniden_app/api/history_calls.dart';
import 'package:omniden_app/api/houses_calls.dart';
import 'package:omniden_app/service/foreground_runtime.dart';
import 'package:omniden_app/state/device_features.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/automations/automations_screen.dart'
    show SummaryLine;
import 'package:omniden_app/ui/automations/library_sheet.dart';
import 'package:omniden_app/ui/automations/removed_page.dart';
import 'package:omniden_app/ui/devices/device_alerts.dart';
import 'package:omniden_app/ui/home/logbook_page.dart';
import 'package:omniden_app/ui/settings/alerts_page.dart'
    show AlertsSettingsRow;
import 'package:omniden_app/ui/settings/settings_screen.dart';
import 'package:omniden_app/ui/settings/shake_scene.dart' show ShakeScenePage;
import 'package:omniden_engine/omniden_engine.dart' show clockWordCommands;

import 'fake_engine.dart';
import 'screen_harness.dart';

/// Answers a logbook page that goes on from a cursor ([before]) only after
/// [slow], so a test can change what the page shows while it waits.
class _SlowEarlier extends FakeEngine {
  _SlowEarlier(this.slow);

  final Duration slow;

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    if (command == HistoryCalls.logbookList && args['before'] != null) {
      await Future<void>.delayed(slow);
    }
    return super.call(command, args);
  }
}

Map<String, Object?> _entry(String title, String text, Duration ago) => {
  'at': DateTime.now().subtract(ago).toUtc().toIso8601String(),
  'kind': 'device',
  'title': title,
  'text': text,
  'device': 'desk_lamp',
};

void main() {
  group('the house in view', () {
    test('drafts and the logbook are the house in view\'s', () {
      for (final command in [
        'automation.draft.save',
        'automation.draft.list',
        'automation.draft.remove',
        HistoryCalls.logbookList,
      ]) {
        expect(HousesCalls.withHouse(command, const {}, 'cabin'), {
          'house': 'cabin',
        }, reason: command);
      }
    });
  });

  group('the logbook', () {
    test('the day after the clocks go forward reads Yesterday', () {
      // Local midnights 23 hours apart still count as one day.
      final before = DateTime(2026, 3, 29, 10);
      expect(
        logbookDay(before, now: DateTime(2026, 3, 30, 0, 30)),
        'Yesterday',
      );
      expect(logbookDay(before, now: DateTime(2026, 3, 29, 23)), 'Today');
      expect(
        logbookDay(DateTime(2026, 10, 25, 1), now: DateTime(2026, 10, 26, 9)),
        'Yesterday',
      );
    });

    testWidgets('an older page that answers after a new device is picked is '
        'dropped', (tester) async {
      final engine = _SlowEarlier(const Duration(seconds: 3));
      engine.answerers[HistoryCalls.logbookList] = (args) => {
        'ok': true,
        'entries': [
          if (args['before'] != null)
            _entry('Desk lamp', 'Turned off long ago', const Duration(days: 3))
          else
            _entry('Desk lamp', 'Turned on by you', Duration.zero),
        ],
        if (args['before'] == null && args['device'] == null)
          'next': {
            'before': DateTime.now().toUtc().toIso8601String(),
            'skip': 1,
          },
      };
      // Home keeps the devices read, as here.
      await pumpScreen(
        tester,
        engine,
        Consumer(
          builder: (context, ref, _) {
            ref.watch(devicesProvider);
            return const LogbookPage();
          },
        ),
      );
      await tester.tap(find.byKey(const ValueKey('logbook-earlier')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('logbook-thing')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('logbook-device-desk_lamp')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Turned on by you'), findsOneWidget);
      expect(find.text('Turned off long ago'), findsNothing);
    });
  });

  group('Settings search', () {
    SettingsPlace place(String title) =>
        settingsPlaces.singleWhere((p) => p.title == title);

    test('a query split as the titles are, so Wi-Fi finds Wi-Fi', () {
      const wifi = SettingsPlace(
        'Wi-Fi channels',
        Icons.wifi,
        Placeholder.new,
        section: 'Settings, Running it',
      );
      expect(wifi.matches('Wi-Fi'), isTrue);
      expect(wifi.matches('wi-fi chan'), isTrue);
    });

    test('NFC and Shake to run a scene are found under This phone, where '
        'their rows sit', () {
      expect(place('NFC tags').section, 'Settings, This phone');
      expect(place('NFC tags').matches('nfc'), isTrue);
      expect(place('Shake to run a scene').section, 'Settings, This phone');
      expect(place('Shake to run a scene').matches('shake'), isTrue);
      final inApp = {
        for (final p in settingsPlacesFor(DeviceFeatures.inApp)) p.title,
      };
      expect(inApp, isNot(contains('Shake to run a scene')));
    });

    testWidgets('search opens Shake to run a scene on a page of its own', (
      tester,
    ) async {
      await pumpScreen(tester, FakeEngine(), const ShakeScenePage());
      expect(find.text('Shake to run a scene'), findsWidgets);
      expect(find.byKey(const ValueKey('settings-shake-scene')), findsOne);
    });

    testWidgets('the Alerts row and its page carry one name', (tester) async {
      await pumpScreen(
        tester,
        FakeEngine(),
        const Scaffold(body: AlertsSettingsRow(mode: 'Home')),
      );
      expect(find.text('Alerts and modes'), findsOneWidget);
      expect(place('Alerts and modes').title, 'Alerts and modes');
    });
  });

  group('the step library', () {
    test('an example reads the time as this phone does', () {
      expect(
        exampleClock('like only between 22:00 and 6:00', hour12: true),
        'like only between 10:00 PM and 6:00 AM',
      );
      expect(
        exampleClock('like 7:00 on weekdays', hour12: false),
        'like 7:00 on weekdays',
      );
    });

    test('ideas after an add get this phone\'s clock words', () {
      expect(clockWordCommands, contains('automation.ideas'));
    });
  });

  group('a card\'s summary line', () {
    testWidgets('no line starts with the dot when a part wraps, at 200 %', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SizedBox(
                width: 240,
                child: SummaryLine([
                  ('At 7:00 AM on weekdays', const ValueKey('when')),
                  ('Next: tomorrow 7:00 AM', const ValueKey('next')),
                ]),
              ),
            ),
          ),
        ),
      );
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .toList();
      expect(texts, isNot(contains(' · ')));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('next'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const ValueKey('when'))).dy),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('parts that fit share a line with the dot between', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              child: SummaryLine([
                ('At 7:00', const ValueKey('when')),
                ('Asks first', const ValueKey('asks')),
              ]),
            ),
          ),
        ),
      );
      expect(find.text(' · '), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('asks'))).dy,
        tester.getTopLeft(find.byKey(const ValueKey('when'))).dy,
      );
    });
  });

  group('Recently removed and alerts say why they could not, once', () {
    testWidgets('a restore the engine refuses says why', (tester) async {
      final engine = FakeEngine();
      engine.answers['removed.list'] = {
        'ok': true,
        'removed': [
          {
            'kind': 'room',
            'id': 'study',
            'name': 'Study',
            'removedAt': DateTime.now().toUtc().toIso8601String(),
            'keptUntil': DateTime.now()
                .add(const Duration(days: 30))
                .toUtc()
                .toIso8601String(),
            'undo': {
              'command': 'removed.restore',
              'args': {'kind': 'room', 'id': 'study'},
            },
          },
        ],
      };
      engine.answers['removed.restore'] = {
        'ok': false,
        'error': {
          'type': 'exists',
          'message': 'A room named Study was added since',
        },
      };
      await pumpScreen(tester, engine, const RemovedPage());
      await tester.tap(find.byKey(const ValueKey('restore-study')));
      await tester.pumpAndSettle();
      expect(find.textContaining('A room named Study was added'), findsOne);
    });

    testWidgets('a device alert choice the engine refuses says why', (
      tester,
    ) async {
      final engine = FakeEngine();
      engine.devices = [
        {...FakeEngine.lamp(), 'online': false},
      ];
      engine.answers['alerts.device'] = {
        'ok': false,
        'error': {'type': 'invalid', 'message': 'minutes must be 1 to 1440'},
      };
      final lamp = DeviceView({...FakeEngine.lamp(), 'online': false});
      await pumpScreen(
        tester,
        engine,
        Scaffold(body: DeviceAlertRow(device: lamp)),
      );
      await tester.tap(find.byKey(const ValueKey('device-alerts-desk_lamp')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('alert-quiet-desk_lamp')));
      await tester.pumpAndSettle();
      // The engine's reason, in plain words.
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  group('notifications', () {
    test('starting the service does not ask for them', () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final asked = <String>[];
      const channel = MethodChannel('flutter_foreground_task/methods');
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        asked.add(call.method);
        return switch (call.method) {
          'checkNotificationPermission' => 1,
          'requestNotificationPermission' => 0,
          'isRunningService' => false,
          _ => true,
        };
      });
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      try {
        await const ForegroundServiceControl().start().timeout(
          const Duration(seconds: 3),
        );
      } on Object {
        // This computer has no service to start: only the asks count.
      }
      expect(asked, isNotEmpty, reason: 'the service was asked to start');
      expect(asked, isNot(contains('requestNotificationPermission')));
    });
  });
}
