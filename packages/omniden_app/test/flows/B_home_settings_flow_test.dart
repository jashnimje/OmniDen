// ignore_for_file: file_names
// Flows around the house on the real engine: modes, the logbook and its
// filters, Settings search, backup export and restore, Recently removed of
// every kind, adding and switching houses, a device's own alert choice and
// the notification permission.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/home/home_notices.dart'
    show phoneSwitchStatusProvider;
import 'package:omniden_app/ui/settings/phone_access.dart';

import 'B_harness.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _set(RealHome home, String id, String cap, Object value) =>
    home.ok('device.invoke', {
      'id': id,
      'capability': cap,
      'params': {'value': value},
    });

/// Backups land in [dir], and the file picker hands back [picked].
class _Files implements PhoneFiles {
  _Files(this.dir);

  final Directory dir;
  String? picked;

  @override
  Future<List<PickedFile>> pick({List<String>? extensions}) async => [
    if (picked case final path?) (name: path.split('/').last, path: path),
  ];

  @override
  Future<String?> downloadsDir() async => dir.path;

  @override
  Future<void> cleanup() async {}

  @override
  Future<void> announce(String path) async {}
}

/// The phone's permissions, and which the app asked for.
class _Access implements PhoneAccess {
  _Access(this.state);

  PhoneAccessState state;
  final asked = <String>[];

  @override
  Future<PhoneAccessState> read() async => state;

  @override
  Future<bool> askLocalNetwork() async {
    asked.add('localNetwork');
    return true;
  }

  @override
  Future<bool> askLocation() async {
    asked.add('location');
    return true;
  }

  @override
  Future<bool> askLocationAlways() async {
    asked.add('locationAlways');
    return true;
  }

  @override
  Future<bool> askNotifications() async {
    asked.add('notifications');
    state = PhoneAccessState(
      notifications: true,
      batteryUnrestricted: state.batteryUnrestricted,
      running: state.running,
    );
    return true;
  }

  @override
  Future<bool> fixBattery() async {
    asked.add('battery');
    return true;
  }

  @override
  Future<void> openAppSettings() async => asked.add('settings');
}

/// Opens Settings and types [query] in its search.
Future<void> _searchSettings(RealHome home, String query) async {
  await home.openTab('Settings');
  if (_key('settings-filter').evaluate().isEmpty) {
    await home.tapKey('settings-open-search');
  }
  await home.tester.enterText(_key('settings-filter'), query);
  await home.settle();
}

void main() {
  testWidgets('the house mode is picked from Home with one tap', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.tapKey('mode-chip');
    await home.tapKey('mode-away');
    expect((await home.ok('home.mode'))['mode'], 'away');
    expect(_key('mode-away'), findsNothing, reason: 'the sheet closes');
  });

  testWidgets('the logbook lists what happened and each filter narrows it', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await _set(home, 'lamp', 'power', true);
    await _set(home, 'hall', 'power', true);
    await home.ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'hello',
        'name': 'Hello',
        'when': ['manual'],
        'then': [
          {
            'set': {'var': r'$Hi', 'value': true},
          },
        ],
      },
    });
    await home.ok('automation.run', {'id': 'hello'});
    await home.pumpApp();
    await home.tapKey('open-search');
    await tester.enterText(_key('command-bar'), 'logbook');
    await home.settle();
    await home.tapKey('search-place-Logbook');
    expect(_key('logbook-page'), findsOneWidget);
    expect(find.textContaining('Desk lamp'), findsWidgets);
    expect(find.textContaining('Hello'), findsWidgets);

    // Automations only: the lamps go.
    await home.tapKey('logbook-filter-2');
    expect(find.textContaining('Hello'), findsWidgets);
    expect(find.textContaining('Desk lamp'), findsNothing);
    // Devices only: the run goes.
    await home.tapKey('logbook-filter-1');
    expect(find.textContaining('Desk lamp'), findsWidgets);
    expect(find.textContaining('Hello'), findsNothing);
    // One device: the other lamp goes.
    await home.tapKey('logbook-filter-0');
    await home.tapKey('logbook-thing');
    await home.tap(find.text('Desk lamp').last);
    expect(find.textContaining('Desk lamp'), findsWidgets);
    expect(find.textContaining('Hall light'), findsNothing);
  });

  testWidgets('Settings search finds a page by the words people use', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await _searchSettings(home, 'theme');
    expect(_key('settings-found-Appearance'), findsOneWidget);
    await _searchSettings(home, 'restore');
    expect(_key('settings-found-Backup and restore'), findsOneWidget);
    await _searchSettings(home, 'sun');
    expect(_key('settings-found-Home location'), findsOneWidget);
    await _searchSettings(home, 'zzz');
    expect(_key('settings-filter-none'), findsOneWidget);
    // A found row opens its page.
    await _searchSettings(home, 'restore');
    await home.tapKey('settings-found-Backup and restore');
    expect(_key('backup-export'), findsOneWidget);
  });

  testWidgets('a backup exported from Settings restores what was lost', (
    tester,
  ) async {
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
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('omni_flow_backup'),
    ))!;
    addTearDown(() => tester.runAsync(() => dir.delete(recursive: true)));
    final files = _Files(dir);
    await home.pumpApp(
      overrides: [phoneFilesProvider.overrideWithValue(files)],
    );
    await home.openTab('Settings');
    await home.tapKey('settings-backup');
    await home.tapKey('backup-export');
    await home.waitFor(_key('backup-saved'));
    final written = (await tester.runAsync(() => dir.list().toList()))!
        .whereType<File>()
        .single;
    final backup =
        jsonDecode((await tester.runAsync(written.readAsString))!) as Map;
    expect('${backup['automations']}', contains('evening'));

    // Lost, then restored from the file: merge brings it back and keeps
    // what the backup does not have.
    await home.ok('automation.remove', {'id': 'evening'});
    await home.ok('room.save', {'name': 'Attic'});
    files.picked = written.path;
    await home.tapKey('backup-restore');
    expect(find.text('Restore this backup?'), findsOneWidget);
    await home.tapKey('confirm');
    await home.waitFor(find.textContaining('Restored'));
    final ids = [
      for (final a in (await home.ok('automation.list'))['automations'] as List)
        (a as Map)['id'],
    ];
    expect(ids, contains('evening'));
    final rooms = [
      for (final r in (await home.ok('room.list'))['rooms'] as List)
        (r as Map)['name'],
    ];
    expect(rooms, contains('Attic'));

    // Replace everything asks again, says what goes, and a No keeps it.
    Future<List<Object?>> roomNames() async => [
      for (final r in (await home.ok('room.list'))['rooms'] as List)
        (r as Map)['name'],
    ];
    await home.tapKey('backup-restore');
    await home.tapKey('restore-replace');
    expect(find.text('Replace everything?'), findsOneWidget);
    expect(find.textContaining('It removes 1 room'), findsOneWidget);
    await home.tapKey('confirm-cancel');
    expect(await roomNames(), contains('Attic'));

    // Yes makes the home exactly the backup: the room added since goes.
    await home.tapKey('backup-restore');
    await home.tapKey('restore-replace');
    await home.tapKey('confirm');
    await home.waitFor(find.textContaining('Restored'));
    expect(await roomNames(), isNot(contains('Attic')));
    expect([
      for (final a in (await home.ok('automation.list'))['automations'] as List)
        (a as Map)['id'],
    ], contains('evening'));
  });

  testWidgets('each kind removed comes back from Recently removed', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'evening',
        'name': 'Evening',
        'when': ['manual'],
        'then': [
          {
            'do': 'lamp.power',
            'params': {'value': true},
          },
        ],
      },
    });
    await home.ok('scene.save', {
      'id': 'movie',
      'name': 'Movie',
      'trusted': true,
      'actions': [
        {
          'do': 'lamp.brightness',
          'params': {'value': 20},
        },
      ],
    });
    await home.ok('var.set', {'name': 'guests', 'value': 3});
    // A room with nothing in it: no device change brings it back to Rooms.
    await home.ok('room.save', {'name': 'Attic'});
    await home.ok('zone.save', {
      'zone': {
        'id': 'gym',
        'name': 'Gym',
        'geo': {'latitude': 51.5, 'longitude': -0.12, 'radiusM': 150},
        'wifi': {
          'ssids': ['GymNet'],
        },
      },
    });
    for (final (command, args) in <(String, Map<String, Object?>)>[
      ('automation.remove', {'id': 'evening'}),
      ('scene.remove', {'id': 'movie'}),
      ('room.remove', {'id': 'study'}),
      ('room.remove', {'id': 'attic'}),
      ('var.remove', {'name': 'guests'}),
      ('zone.area.remove', {'id': 'gym'}),
    ]) {
      await home.ok(command, args);
    }
    await home.pumpApp();
    // Rooms reads one room now, and two once Study is back.
    await home.openTab('Settings');
    expect(find.text('1 room'), findsOneWidget);
    await home.openTab('Automations');
    await home.tapKey('automations-removed');
    // The empty room first: no device change tells Rooms, the restore does.
    await home.tapKey('restore-attic');
    await home.openTab('Settings');
    expect(find.text('2 rooms'), findsOneWidget);
    await home.openTab('Automations');
    if (_key('restore-study').evaluate().isEmpty) {
      await home.tapKey('automations-removed');
    }
    for (final id in ['evening', 'movie', 'study', 'guests', 'gym']) {
      expect(_key('removed-$id'), findsOneWidget, reason: id);
      await home.tapKey('restore-$id');
      await home.waitFor(find.textContaining('is back, as it was'));
      expect(_key('removed-$id'), findsNothing, reason: id);
    }
    expect(_key('removed-empty'), findsOneWidget);
    expect([
      for (final a in (await home.ok('automation.list'))['automations'] as List)
        (a as Map)['id'],
    ], containsAll(['evening', 'movie']));
    expect((await home.ok('var.list'))['variables'], containsPair('guests', 3));
    expect('${(await home.ok('zone.list'))['zones']}', contains('latitude'));
    // The room came back with its lamp, and Rooms reads it again.
    await home.openTab('Settings');
    expect(find.text('3 rooms'), findsOneWidget);
  });

  testWidgets('a room removed from Rooms goes at once and Undo brings it '
      'back with its devices', (tester) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.openTab('Settings');
    await home.tapKey('settings-rooms');
    await home.tapKey('room-remove-study');
    expect(_key('confirm'), findsNothing);
    expect(_key('room-study'), findsNothing);
    await home.tapUndo();
    await home.settle();
    expect(_key('room-study'), findsOneWidget);
    final lamp = (await home.ok('device.get', {'id': 'lamp'}))['device'] as Map;
    expect(lamp['roomId'], 'study');
  });

  testWidgets('a second house is added, shown and kept apart', (tester) async {
    final home = await RealHome.open(tester);
    await home.pumpApp();
    await home.openTab('Settings');
    await home.tapKey('settings-houses');
    await home.tapKey('house-add');
    await tester.enterText(_key('prompt-field'), 'Cabin');
    await home.tapKey('prompt-save');
    final houses = (await home.ok('house.list'))['houses'] as List;
    final cabin = houses.cast<Map>().singleWhere((h) => h['name'] == 'Cabin');
    // A new house offers to set where it is, and Skip leaves it for later.
    for (
      var i = 0;
      i < 8 && find.text('Set up Cabin').evaluate().isNotEmpty;
      i++
    ) {
      await home.tapText(
        find.text('Skip').evaluate().isNotEmpty ? 'Skip' : 'Done',
      );
    }
    // Switching to it from Home shows it, with none of the first house's
    // rooms.
    await home.openTab('Home');
    if (_key('house-${cabin['id']}').evaluate().isEmpty) {
      await home.tapKey('house-switcher');
    }
    await home.tapKey('house-${cabin['id']}');
    expect(find.textContaining('Cabin'), findsWidgets);
    await home.openTab('Settings');
    expect(find.text('0 rooms'), findsOneWidget);

    // A draft made here is this house's: the first house has none.
    await home.openTab('Automations');
    await home.tapKey('automations-empty-new');
    await home.tapKey('new-blank-rule');
    await home.tapText('Choose what starts it');
    await home.tapKey('pick-manual');
    await home.back();
    await home.tapKey('leave-save-draft');
    final here = await home.ok('automation.draft.list', {'house': cabin['id']});
    expect(here['drafts'], hasLength(1));
    final first = houses.cast<Map>().firstWhere((h) => h['name'] != 'Cabin');
    final there = await home.ok('automation.draft.list', {
      'house': first['id'],
    });
    expect(there['drafts'], isEmpty);
  });

  testWidgets("a device's own alert choice is kept and read back", (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    // A bulb on the network, which says whether it answers. Nothing listens
    // at its address, on this computer only.
    await home.ok('device.add', {
      'id': 'bulb',
      'name': 'Porch bulb',
      'driver': 'philips_wiz_udp',
      'host': '127.0.0.1',
    });
    await home.pumpApp();
    await home.openTab('Devices');
    await home.tapKey('device-row-bulb');
    final row = _key('device-alerts-bulb');
    if (row.evaluate().isEmpty) await home.tapText('More settings');
    await home.tap(row);
    await home.tapKey('alert-quiet-bulb');
    final alerts = await home.ok('alerts.get');
    expect(alerts['devices'], {
      'bulb': {'offline': false},
    });
    // The row reads the choice back.
    expect(
      find.descendant(of: row, matching: find.textContaining("Don't tell me")),
      findsWidgets,
    );
  });

  testWidgets('notifications are asked for from Phone setup, and Alerts says '
      'when the phone blocks them', (tester) async {
    final home = await RealHome.open(tester);
    final access = _Access(
      const PhoneAccessState(batteryUnrestricted: true, running: true),
    );
    await home.pumpApp(
      overrides: [
        phoneAccessProvider.overrideWithValue(access),
        phoneSwitchStatusProvider.overrideWith(
          (ref) async => {'notifications': false},
        ),
      ],
    );
    // Nothing is asked for at start.
    expect(access.asked, isEmpty);
    await home.openTab('Settings');
    await home.tapKey('settings-alerts');
    expect(_key('alerts-blocked'), findsOneWidget);
    await home.back();
    await home.tapKey('settings-background');
    await home.tapKey('grant-notifications');
    expect(access.asked, ['notifications']);
  });
}
