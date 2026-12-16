// ignore_for_file: file_names
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/notices.dart';
import 'package:omniden_app/ui/home/home_data.dart';
import 'package:omniden_app/ui/home/home_notices.dart';
import 'package:omniden_app/ui/settings/phone_access.dart';

import '../fake_engine.dart';
import '../home_devices_test.dart' show FakeAccess, FakeFirstRun, household;
import '../home_redesign_test.dart' show FakeSwitches;

/// Home's one notice and its suggestion from the whole app with the test
/// engine: a device found later is one notice whose Add adds that device
/// there and then, and a suggested favourite's Add stars it so its tile
/// joins Favourites.
void main() {
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f.first);
    await tester.pumpAndSettle();
    await tester.tap(f.first);
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, FakeEngine engine) => pumpApp(
    tester,
    engine,
    overrides: <Override>[
      phoneAccessProvider.overrideWithValue(
        FakeAccess(
          const PhoneAccessState(
            localNetwork: true,
            location: true,
            notifications: true,
            batteryUnrestricted: true,
            running: true,
          ),
        ),
      ),
      firstRunStoreProvider.overrideWithValue(FakeFirstRun(true)),
      phoneSwitchesProvider.overrideWithValue(FakeSwitches(null)),
      noticeStoreProvider.overrideWithValue(
        MemoryNoticeStore({tilesGuideNotice}),
      ),
    ],
  );

  testWidgets('a device found later is one notice, and Add adds that one '
      'device without opening Add', (tester) async {
    final engine = household();
    const candidate = {
      'driver': 'philips_wiz_udp',
      'host': '192.168.1.60',
      'stableId': 'aa:bb',
      'name': 'Hallway',
    };
    engine.answers['thing.found'] = {
      'ok': true,
      'found': [
        {
          'key': 'aa:bb',
          'name': 'Hallway',
          'driver': 'philips_wiz_udp',
          'words': 'Found a light called Hallway',
          'candidate': candidate,
        },
      ],
    };
    engine.answers['thing.add'] = {
      'ok': true,
      'id': 'hallway',
      'next': {'step': 'done', 'remaining': <String>[]},
    };
    await pump(tester, engine);
    expect(find.text('Found a light called Hallway'), findsOneWidget);
    // One notice at a time, so nothing else competes with it.
    expect(find.byKey(const ValueKey('home-notice-found-aa:bb')), findsOne);
    // Once added, the next look finds nothing new.
    engine.onCall = (command, args) {
      if (command == 'thing.add') {
        engine.answers['thing.found'] = {'ok': true, 'found': <Object>[]};
      }
    };
    await tap(
      tester,
      find.descendant(
        of: key('home-notice-found-aa:bb'),
        matching: find.text('Add'),
      ),
    );
    // The find goes back to the engine as it came, with its own name.
    final add = engine.callsOf('thing.add').single.$2;
    expect(add['candidate'], candidate);
    expect(add['name'], 'Hallway');
    expect(key('add-page'), findsNothing);
    expect(find.text('Found a light called Hallway'), findsNothing);
  });

  testWidgets('a suggested favourite joins Favourites with Add', (
    tester,
  ) async {
    final engine = household();
    engine.answers['favourite.suggestion'] = {
      'ok': true,
      'suggestion': {
        'id': 'lounge_tv',
        'name': 'Lounge TV',
        'words': 'Add Lounge TV to Favourites?',
      },
    };
    engine.onCall = (command, args) {
      if (command == 'device.organize' && args['favourite'] == true) {
        engine.devices = [
          for (final d
              in (engine.answers['device.list']!['devices'] as List)
                  .cast<Map<String, Object?>>())
            d['id'] == args['id'] ? {...d, 'favourite': true} : d,
        ];
        engine.answers['favourite.suggestion'] = {'ok': true};
      }
    };
    await pump(tester, engine);
    final before = key('tile-lounge_tv').evaluate().length;
    await tap(tester, key('favourite-suggestion-add'));
    expect(engine.callsOf('device.organize').last.$2, {
      'id': 'lounge_tv',
      'favourite': true,
    });
    expect(key('tile-lounge_tv').evaluate().length, before + 1);
    expect(find.text('Add Lounge TV to Favourites?'), findsNothing);
  });
}
