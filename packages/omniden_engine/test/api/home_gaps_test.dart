import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A light that takes power and brightness, with nothing on a wire.
const _light = {
  'schemaVersion': 1,
  'id': 'test_light',
  'name': 'Test light',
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
    {
      'id': 'brightness',
      'type': 'level',
      'label': 'Brightness',
      'command': {'set': 'brightness', 'value': '{{value}}'},
      'stateJsonPath': r'$.brightness',
      'params': {
        'value': {'type': 'number', 'min': 0, 'max': 100},
      },
    },
  ],
};

/// A lock: switching it opens a way in.
const _lock = {
  'schemaVersion': 1,
  'id': 'test_lock',
  'name': 'Test lock',
  'category': 'security',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'lock',
      'type': 'toggle',
      'label': 'Locked',
      'command': {'set': 'locked', 'value': '{{value}}'},
      'stateJsonPath': r'$.locked',
    },
  ],
};

/// A door sensor whose reading a test sets through its toggle.
const _door = {
  'schemaVersion': 1,
  'id': 'test_door',
  'name': 'Test door',
  'category': 'sensor',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'contact',
      'type': 'sensor',
      'label': 'Contact',
      'stateJsonPath': r'$.contact',
    },
    {
      'id': 'set_reading',
      'type': 'toggle',
      'label': 'Set reading',
      'command': {'set': 'contact', 'value': '{{value}}'},
      'stateJsonPath': r'$.contact',
    },
  ],
};

void main() {
  late Directory home;
  late OmniEngine engine;

  Future<OmniEngine> open() => OmniEngine.open(
    home: home,
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
  );

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  Future<Map<String, Object?>> fails(
    String command,
    Map<String, Object?> args,
    String type,
  ) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isFalse, reason: '$command: $r');
    expect((r['error'] as Map)['type'], type, reason: '$r');
    return Map<String, Object?>.from(r['error'] as Map);
  }

  Future<void> add(String id, String name, String driver) =>
      ok('device.add', {'id': id, 'name': name, 'driver': driver});

  Future<Map<String, Object?>> state(String id) async => Map.from(
    ((await ok('device.get', {'id': id}))['device'] as Map)['state'] as Map,
  );

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_home_gaps');
    engine = await open();
    for (final m in [_light, _lock, _door]) {
      await ok('driver.register', {'manifest': m});
    }
    await add('lamp', 'Desk lamp', 'test_light');
    await add('hall', 'Hall lamp', 'test_light');
    await add('front', 'Front door', 'test_lock');
    await add('door', 'Back door', 'test_door');
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  group('favourites for widgets', () {
    test('tiles follow Home\'s order with their state in words', () async {
      await ok('device.invoke', {
        'id': 'lamp',
        'capability': 'brightness',
        'params': {'value': 60},
      });
      await ok('device.invoke', {
        'id': 'lamp',
        'capability': 'power',
        'params': {'value': true},
      });
      await ok('favourite.toggle', {'id': 'hall', 'on': false});
      await ok('favourite.order', {
        'ids': ['hall', 'lamp'],
      });
      final tiles = (await ok('favourite.tiles'))['tiles'] as List;
      expect([for (final t in tiles) (t as Map)['id']].take(2), [
        'hall',
        'lamp',
      ]);
      expect(tiles, hasLength(4));
      final lamp = tiles[1] as Map;
      expect(lamp['words'], 'On, 60%');
      expect(lamp['on'], isTrue);
      expect(lamp['kind'], 'light');
      expect((tiles[0] as Map)['words'], 'Off');
      final front = tiles.firstWhere((t) => (t as Map)['id'] == 'front') as Map;
      expect(front['needsUnlock'], isTrue);
      expect(front['kind'], 'lock');
      expect((tiles[0] as Map)['needsUnlock'], isFalse);
    });

    test(
      'a widget with its own list gets those devices in its order',
      () async {
        final r = await ok('favourite.tiles', {
          'ids': ['door', 'lamp', 'gone'],
        });
        expect(r['source'], 'chosen');
        expect(
          [for (final t in r['tiles'] as List) (t as Map)['id']],
          ['door', 'lamp'],
        );
      },
    );

    test(
      'toggle switches in place, and a lock needs the phone unlocked',
      () async {
        final on = await ok('favourite.toggle', {'id': 'hall'});
        expect((on['tile'] as Map)['words'], 'On');
        expect((await state('hall'))['power'], isTrue);
        await fails('favourite.toggle', {'id': 'front'}, 'needs_unlock');
        expect((await state('front'))['locked'], isNot(isTrue));
        await ok('favourite.toggle', {'id': 'front', 'unlocked': true});
        expect((await state('front'))['locked'], isTrue);
      },
    );
  });

  test(
    'the kinds row counts lights on and doors open, and All off works',
    () async {
      var kinds = (await ok('home.kinds'))['kinds'] as List;
      expect([for (final k in kinds) (k as Map)['label']], ['Lights, all off']);
      await ok('device.invoke', {
        'id': 'door',
        'capability': 'set_reading',
        'params': {'value': true},
      });
      await ok('favourite.toggle', {'id': 'lamp', 'on': true});
      kinds = (await ok('home.kinds'))['kinds'] as List;
      expect(
        [for (final k in kinds) (k as Map)['label']],
        ['Lights, 1 on', '1 door open'],
      );
      final off = await ok('home.allOff', {'kind': 'lights'});
      expect(off['off'], 1);
      expect((await state('lamp'))['power'], isFalse);
    },
  );

  test('a layout keeps its order and wide tiles through a backup', () async {
    final before = await ok('home.layout');
    expect(before['sections'], [
      'favourites',
      'scenes',
      'rooms',
      'energy',
      'activity',
    ]);
    await fails('home.layout.set', {
      'sections': ['rooms'],
    }, 'invalid');
    await ok('home.layout.set', {
      'sections': ['rooms', 'favourites', 'scenes', 'energy', 'activity'],
      'wide': ['lamp'],
    });
    final backup = (await ok('config.export'))['backup'] as Map;
    await ok('home.layout.set', {
      'sections': ['favourites', 'scenes', 'rooms', 'energy', 'activity'],
      'wide': <String>[],
    });
    await ok('config.import', {'backup': backup});
    final after = await ok('home.layout');
    expect((after['sections'] as List).first, 'rooms');
    expect(after['wide'], ['lamp']);
  });

  test('a draft never runs, survives a backup, and is removed', () async {
    final saved = await ok('automation.draft.save', {
      'spec': {
        'name': 'Hall at night',
        'when': <Object?>[],
        'then': [
          {
            'do': 'hall.power',
            'params': {'value': true},
          },
        ],
      },
    });
    final id = (saved['draft'] as Map)['id'] as String;
    final listed = (await ok('automation.draft.list'))['drafts'] as List;
    expect([for (final d in listed) (d as Map)['name']], ['Hall at night']);
    final automations = (await ok('automation.list'))['automations'] as List;
    expect(automations, isEmpty, reason: 'a draft is no automation');
    final backup = (await ok('config.export'))['backup'] as Map;
    await ok('automation.draft.remove', {'id': id});
    expect((await ok('automation.draft.list'))['drafts'], isEmpty);
    await ok('config.import', {'backup': backup});
    expect((await ok('automation.draft.list'))['drafts'], hasLength(1));
  });

  test('a scene run can be undone from its snapshot, skipping what changed '
      'since', () async {
    await ok('favourite.toggle', {'id': 'lamp', 'on': false});
    await ok('favourite.toggle', {'id': 'hall', 'on': false});
    await ok('scene.save', {
      'id': 'movie',
      'name': 'Movie time',
      'trusted': true,
      'actions': [
        {
          'do': 'lamp.power',
          'params': {'value': true},
        },
        {
          'do': 'hall.power',
          'params': {'value': true},
        },
      ],
    });
    final ran = await ok('scene.run', {'id': 'movie'});
    expect(ran['canUndo'], isTrue);
    expect((await state('lamp'))['power'], isTrue);
    // Someone turns the hall lamp off again by hand: Undo leaves it.
    await ok('favourite.toggle', {'id': 'hall', 'on': false});
    await ok('favourite.toggle', {'id': 'hall', 'on': true});
    await ok('device.invoke', {
      'id': 'hall',
      'capability': 'brightness',
      'params': {'value': 20},
    });
    final undone = await ok('scene.undo', {'id': 'movie'});
    expect(
      [for (final r in undone['restored'] as List) (r as Map)['id']],
      ['lamp'],
    );
    expect(
      [for (final r in undone['skipped'] as List) (r as Map)['id']],
      ['hall'],
    );
    // The words name what was left too, as they are all a person sees.
    expect(
      undone['message'],
      'Put back Desk lamp. Hall lamp changed again after the scene, so it '
      'was left as it is',
    );
    expect((await state('lamp'))['power'], isFalse);
    await fails('scene.undo', {'id': 'movie'}, 'not_found');
  });

  test(
    'scene Undo works from another engine, as the CLI or a widget would',
    () async {
      await ok('favourite.toggle', {'id': 'lamp', 'on': false});
      await ok('scene.save', {
        'id': 'bright',
        'name': 'Bright',
        'trusted': true,
        'actions': [
          {
            'do': 'lamp.power',
            'params': {'value': true},
          },
        ],
      });
      await ok('scene.run', {'id': 'bright'});
      await engine.close();
      engine = await open();
      await ok('scene.undo', {'id': 'bright'});
      expect((await state('lamp'))['power'], isFalse);
    },
  );

  test('device.replace moves every automation to the new device', () async {
    await ok('automation.save', {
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
    final dry = await ok('device.replace', {
      'from': 'lamp',
      'to': 'hall',
      'dryRun': true,
    });
    expect(
      [for (final a in dry['automations'] as List) (a as Map)['id']],
      ['evening'],
    );
    expect(dry['message'], 'Use Hall lamp in its place in 1 automation');
    final got = await ok('automation.get', {'id': 'evening'});
    expect('${got['spec']}', contains('lamp.power'));
    await ok('device.replace', {'from': 'lamp', 'to': 'hall'});
    final moved = await ok('automation.get', {'id': 'evening'});
    expect('${moved['spec']}', contains('hall.power'));
    expect('${moved['spec']}', isNot(contains('lamp.power')));
    // A lock cannot do what a light does, so it cannot stand in.
    final cannot = await ok('device.replace', {
      'from': 'hall',
      'to': 'front',
      'dryRun': true,
    });
    expect(cannot['automations'], isEmpty);
    expect(cannot['cannot'], hasLength(1));
  });

  test('a removed lamp\'s automations are offered to a new one', () async {
    await ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'morning',
        'name': 'Morning',
        'when': [
          {'time': '07:00'},
        ],
        'then': [
          {
            'do': 'lamp.power',
            'params': {'value': true},
          },
        ],
      },
    });
    await ok('device.remove', {'id': 'lamp'});
    await add('newlamp', 'New lamp', 'test_light');
    final offers =
        (await ok('device.replace.offers', {'id': 'newlamp'}))['offers']
            as List;
    expect(offers, hasLength(1));
    expect((offers.single as Map)['from'], 'lamp');
    expect(
      (offers.single as Map)['words'],
      'Use New lamp in place of lamp in 1 automation',
    );
  });

  test('two automations are offered after adding a light or a door', () async {
    final lamp =
        (await ok('automation.ideas', {'device': 'lamp'}))['ideas'] as List;
    expect(
      [for (final i in lamp) (i as Map)['name']],
      ['Desk lamp on at sunset', 'Desk lamp off at 23:00'],
    );
    final door =
        (await ok('automation.ideas', {'device': 'door'}))['ideas'] as List;
    expect(
      [for (final i in door) (i as Map)['name']],
      ['Tell me when Back door opens', 'Tell me when Back door stays open'],
    );
    // Each one saves as it is.
    for (final i in door) {
      await ok('automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': (i as Map)['spec'],
      });
    }
  });

  test(
    'a sunset rule with no home location is saved off and says why',
    () async {
      final rule = {
        'id': 'sunset_lamp',
        'name': 'Sunset lamp',
        'when': [
          {'sun': 'sunset'},
        ],
        'then': [
          {
            'do': 'lamp.power',
            'params': {'value': true},
          },
        ],
      };
      final words = await ok('rule.words', {'rule': rule});
      expect((words['needs'] as List).single, containsPair('path', 'when[0]'));
      final saved = await ok('automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': rule,
      });
      expect(saved['enabled'], isFalse);
      final listed = (await ok('automation.list'))['automations'] as List;
      final item = listed.single as Map;
      expect(item['enabled'], isFalse);
      expect(item['needs'], ["Needs the home's location"]);
      final refused = await fails('automation.enable', {
        'id': 'sunset_lamp',
        'enabled': true,
      }, 'needs');
      expect(refused['message'], contains("home's location"));
      await ok('home.location.set', {'latitude': 12.97, 'longitude': 77.59});
      await ok('automation.enable', {'id': 'sunset_lamp', 'enabled': true});
    },
  );

  test('a condition can ask for a state held for a while', () async {
    final words = await ok('rule.words', {
      'rule': {
        'name': 'Open too long',
        'when': [
          {'time': '22:00'},
        ],
        'onlyIf': [
          {'state': 'door.contact', 'op': '==', 'value': true, 'for': 600000},
        ],
        'then': [
          {'notify': 'The back door is open'},
        ],
      },
    });
    expect('${words['sentence']}', contains('for at least 10 min'));
    await ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'open_long',
        'name': 'Open too long',
        'when': [
          {'manual': true},
        ],
        'onlyIf': [
          {'state': 'door.contact', 'op': '==', 'value': true, 'for': 600000},
        ],
        'then': [
          {
            'do': 'hall.power',
            'params': {'value': true},
          },
        ],
      },
    });
    await ok('device.invoke', {
      'id': 'door',
      'capability': 'set_reading',
      'params': {'value': true},
    });
    await ok('automation.run', {'id': 'open_long'});
    // Open just now, not for ten minutes, so nothing turned on.
    expect((await state('hall'))['power'], isNot(isTrue));
  });

  test('the mode sheet says how long a mode picked by hand lasts', () async {
    expect((await ok('home.mode'))['manualLasts'], isNull);
    await ok('home.mode.set', {'followPresence': true});
    expect(
      (await ok('home.mode'))['manualLasts'],
      'Until someone leaves or comes home',
    );
  });

  test('the logbook filters by room and by day', () async {
    await ok('room.save', {'id': 'study', 'name': 'Study'});
    await ok('device.organize', {'id': 'lamp', 'room': 'study'});
    await ok('favourite.toggle', {'id': 'lamp', 'on': true});
    await ok('favourite.toggle', {'id': 'hall', 'on': true});
    final room =
        (await ok('logbook.list', {'room': 'study'}))['entries'] as List;
    expect(room, isNotEmpty);
    expect('$room', isNot(contains('Hall lamp')));
    final today = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final day = '${today.year}-${two(today.month)}-${two(today.day)}';
    expect((await ok('logbook.list', {'day': day}))['entries'], isNotEmpty);
    expect(
      (await ok('logbook.list', {'day': '2001-01-01'}))['entries'],
      isEmpty,
    );
    await fails('logbook.list', {'day': 'yesterday'}, 'invalid');
  });

  test('find all asks every lost device and says none were lost', () async {
    final r = await ok('device.findAll');
    expect(r['tried'], 0);
    expect(r['message'], 'Every device is answering');
  });

  test('a favourite is suggested only after use on most days, and Not now '
      'keeps it away', () async {
    expect((await ok('favourite.suggestion'))['suggestion'], isNull);
    await ok('device.organize', {'id': 'door', 'favourite': false});
    await ok('favourite.suggestion.dismiss', {'id': 'door'});
    expect((await ok('favourite.suggestion'))['suggestion'], isNull);
  });

  test('found-later reads the last look on the network, and looks again '
      'only when asked', () async {
    expect((await ok('thing.found'))['found'], isEmpty);
    final looked = await ok('thing.found', {'scan': true});
    expect(looked['found'], isA<List<Object?>>());
  });

  test('driver.list says what a kind needs before its first step', () async {
    final drivers = {
      for (final d in (await ok('driver.list'))['drivers'] as List)
        (d as Map)['id']: d['needs'],
    };
    expect(drivers['philips_hue_light'], 'Needs its bridge on this Wi-Fi');
    expect(drivers['tuya_plug'], 'Needs its key. The steps help you find it');
    expect(drivers['mqtt_switch'], isNull, reason: 'its password is optional');
    expect(drivers['test_light'], isNull);
  });
}
