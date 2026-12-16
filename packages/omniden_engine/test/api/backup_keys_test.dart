@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A light with no wire under it, on a driver the user registered.
const _light = {
  'schemaVersion': 1,
  'id': 'test_light',
  'name': 'Test light',
  'category': 'light',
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

const _sections = ['activity', 'energy', 'rooms', 'scenes', 'favourites'];

Future<OmniEngine> _open(Directory home) => OmniEngine.open(
  home: home,
  secrets: InMemorySecretStore(),
  mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
);

/// Each key a backup carries besides the things, rooms and automations,
/// taken back by a fresh engine, merged over a home that has its own, and
/// replacing one.
void main() {
  late Directory homeA;
  late Directory homeB;
  late OmniEngine a;
  late OmniEngine b;

  Future<Map<String, Object?>> ok(
    OmniEngine engine,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  Future<Map<String, Object?>> exported(OmniEngine e, [String? house]) async =>
      (await ok(e, 'config.export', {'house': ?house}))['backup']
          as Map<String, Object?>;

  Future<Map<String, Object?>> imported(
    OmniEngine e,
    Map<String, Object?> backup, {
    String mode = 'merge',
    bool dryRun = false,
    String? house,
  }) => ok(e, 'config.import', {
    'backup': backup,
    'mode': mode,
    'dryRun': dryRun,
    'house': ?house,
  });

  Future<List<(Object?, Object?)>> removed(OmniEngine e) async => [
    for (final r in (await ok(e, 'removed.list'))['removed'] as List)
      ((r as Map)['kind'], r['id']),
  ];

  Future<List<Object?>> drafts(OmniEngine e, [String? house]) async => [
    for (final d
        in (await ok(e, 'automation.draft.list', {'house': ?house}))['drafts']
            as List)
      (d as Map)['name'],
  ];

  Future<Object?> sections(OmniEngine e, [String? house]) async =>
      (await ok(e, 'home.layout', {'house': ?house}))['sections'];

  Future<List<Object?>> brokers(OmniEngine e) async => [
    for (final b in (await ok(e, 'mqtt.broker.list'))['brokers'] as List)
      (b as Map)['id'],
  ];

  setUp(() async {
    homeA = await Directory.systemTemp.createTemp('omni_keys_a');
    homeB = await Directory.systemTemp.createTemp('omni_keys_b');
    a = await _open(homeA);
    b = await _open(homeB);
    for (final e in [a, b]) {
      await ok(e, 'driver.register', {'manifest': _light});
    }
  });

  tearDown(() async {
    await a.close();
    await b.close();
    await homeA.delete(recursive: true);
    await homeB.delete(recursive: true);
  });

  group('Recently removed', () {
    setUp(() async {
      await ok(a, 'room.save', {'name': 'Study'});
      await ok(a, 'room.remove', {'id': 'study'});
      await ok(b, 'var.set', {'name': 'Old', 'value': 1});
      await ok(b, 'var.remove', {'name': 'Old'});
    });

    test('comes back into a fresh engine and can be put back', () async {
      final fresh = await Directory.systemTemp.createTemp('omni_keys_c');
      final c = await _open(fresh);
      addTearDown(() async {
        await c.close();
        await fresh.delete(recursive: true);
      });
      await imported(c, await exported(a));
      expect(await removed(c), [('room', 'study')]);
      await ok(c, 'removed.restore', {'kind': 'room', 'id': 'study'});
      expect(await removed(c), isEmpty);
    });

    test('merge keeps what was removed here, replace keeps only the '
        'backup\'s', () async {
      final backup = await exported(a);
      await imported(b, backup);
      expect(
        await removed(b),
        unorderedEquals([('room', 'study'), ('value', 'Old')]),
      );
      await imported(b, backup);
      expect(
        await removed(b),
        hasLength(2),
        reason: 'a second merge adds none',
      );
      await imported(b, backup, mode: 'replace');
      expect(await removed(b), [('room', 'study')]);
    });

    test('a dry run on a fresh engine leaves removing and putting back '
        'working', () async {
      final fresh = await Directory.systemTemp.createTemp('omni_keys_c');
      final c = await _open(fresh);
      addTearDown(() async {
        await c.close();
        await fresh.delete(recursive: true);
      });
      await imported(c, await exported(a), dryRun: true);
      expect(await removed(c), isEmpty);
      await ok(c, 'room.save', {'name': 'Den'});
      await ok(c, 'room.remove', {'id': 'den'});
      expect(await removed(c), [('room', 'den')]);
    });

    test(
      'a replace of one house keeps what the other houses removed',
      () async {
        await ok(b, 'house.add', {'id': 'work', 'name': 'Work'});
        await ok(b, 'room.save', {'name': 'Office', 'house': 'work'});
        await ok(b, 'room.remove', {'id': 'office'});
        final backup = await exported(a, 'home');
        await imported(b, backup, mode: 'replace', house: 'home');
        expect(
          await removed(b),
          unorderedEquals([('room', 'study'), ('room', 'office')]),
        );
      },
    );
  });

  group('drafts and the Home layout', () {
    setUp(() async {
      await ok(a, 'home.layout.set', {'sections': _sections});
      await ok(a, 'automation.draft.save', {
        'spec': {'name': 'Half done'},
      });
    });

    test('come back into a fresh engine', () async {
      await imported(b, await exported(a));
      expect(await sections(b), _sections);
      expect(await drafts(b), ['Half done']);
    });

    test('merge keeps a draft the backup lacks, replace leaves the '
        'backup\'s', () async {
      await ok(b, 'automation.draft.save', {
        'spec': {'name': 'Mine'},
      });
      final backup = await exported(a);
      await imported(b, backup);
      expect(await drafts(b), ['Half done']);
      await imported(b, backup, mode: 'replace');
      expect(await drafts(b), ['Half done']);
      expect(await sections(b), _sections);
    });

    test('a dry run changes neither', () async {
      final before = await sections(b);
      await imported(b, await exported(a), dryRun: true);
      expect(await sections(b), before);
      expect(await drafts(b), isEmpty);
    });

    test('an import refused for an automation that does not fit changes '
        'neither', () async {
      await ok(a, 'device.add', {
        'id': 'lamp',
        'name': 'Lamp',
        'driver': 'test_light',
        'host': 'virtual',
      });
      await ok(a, 'automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': {
          'name': 'Lamp at six',
          'when': [
            {'time': '18:00'},
          ],
          'then': ['lamp.power=true'],
        },
      });
      // Without its lamp, the automation does not fit the home.
      final backup = {...await exported(a), 'things': const <Object?>[]};
      final r = await b.handle('config.import', {'backup': backup});
      expect(r['ok'], isFalse, reason: '$r');
      expect('$r', contains('do not fit'));
      expect(await sections(b), isNot(_sections));
      expect(await drafts(b), isEmpty);
    });

    test('a backup of one house restored into another goes to that house '
        'and leaves the rest', () async {
      await ok(b, 'house.add', {'id': 'work', 'name': 'Work'});
      final homeBefore = await sections(b, 'home');
      await imported(b, await exported(a, 'home'), house: 'work');
      expect(await sections(b, 'work'), _sections);
      expect(await drafts(b, 'work'), ['Half done']);
      expect(await sections(b, 'home'), homeBefore);
      expect(await drafts(b, 'home'), isEmpty);
    });
  });

  group('MQTT brokers', () {
    setUp(() async {
      // Nothing listens there, so a rule's connect is refused at once.
      await ok(a, 'mqtt.broker.save', {
        'name': 'Home broker',
        'host': '127.0.0.1',
        'port': 9,
      });
    });

    test(
      'come back into a fresh engine, and merge keeps the broker here',
      () async {
        await ok(b, 'mqtt.broker.save', {
          'name': 'Mine',
          'host': '127.0.0.1',
          'port': 9,
        });
        await imported(b, await exported(a));
        expect(await brokers(b), unorderedEquals(['home_broker', 'mine']));
      },
    );

    test('a dry run adds none, and still takes an automation that names '
        'one', () async {
      await ok(a, 'automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': {
          'name': 'Relay',
          'when': [
            {'mqtt': 'in/topic'},
          ],
          'then': [
            {
              'publish': {
                'topic': 'out/topic',
                'payload': 'seen',
                'broker': 'home_broker',
              },
            },
          ],
        },
      });
      final backup = await exported(a);
      final dry = await imported(b, backup, dryRun: true);
      expect((dry['add'] as Map)['automations'], hasLength(1));
      expect(await brokers(b), isEmpty);
      await imported(b, backup);
      expect(await brokers(b), ['home_broker']);
    });
  });

  group('settings the engine records on a thing', () {
    test('a board\'s learned buttons come back, with the automation that '
        'presses one', () async {
      await ok(a, 'device.add', {
        'id': 'tv_board',
        'name': 'TV board',
        'driver': 'omniden_board',
        'host': '10.0.0.9',
      });
      await ok(a, 'board.button', {
        'id': 'tv_board',
        'name': 'tv_mute',
        'code': {'kind': 'ir', 'protocol': 'SONY', 'code': 20, 'bits': 12},
      });
      await ok(a, 'automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': {
          'name': 'Quiet at ten',
          'when': [
            {'time': '22:00'},
          ],
          'then': ['tv_board.tv_mute'],
        },
      });
      await imported(b, await exported(a));
      final listed = await ok(b, 'board.button', {'id': 'tv_board'});
      expect((listed['buttons'] as Map).keys, ['tv_mute']);
    });

    test('a dismissed favourite suggestion stays dismissed, on a built-in or '
        'a user driver', () async {
      await ok(a, 'device.add', {
        'id': 'lamp',
        'name': 'Lamp',
        'driver': 'test_light',
        'host': 'virtual',
      });
      await ok(a, 'device.add', {
        'id': 'tv_board',
        'name': 'TV board',
        'driver': 'omniden_board',
        'host': '10.0.0.9',
      });
      for (final id in ['lamp', 'tv_board']) {
        await ok(a, 'favourite.suggestion.dismiss', {'id': id});
      }
      await imported(b, await exported(a));
      for (final id in ['lamp', 'tv_board']) {
        final d = (await ok(b, 'device.get', {'id': id}))['device'] as Map;
        expect(
          (d['settings'] as Map)['favouriteSuggestion'],
          'dismissed',
          reason: id,
        );
      }
    });

    test('the favourites keep their order', () async {
      for (final id in ['lamp', 'fan', 'heater']) {
        await ok(a, 'device.add', {
          'id': id,
          'name': id,
          'driver': 'test_light',
          'host': 'virtual',
        });
        await ok(a, 'device.organize', {'id': id, 'favourite': true});
      }
      await ok(a, 'favourite.order', {
        'ids': ['heater', 'lamp', 'fan'],
      });
      await imported(b, await exported(a));
      final tiles = await ok(b, 'favourite.tiles');
      expect(
        [for (final t in tiles['tiles'] as List) (t as Map)['id']],
        ['heater', 'lamp', 'fan'],
      );
    });
  });

  group('alerts', () {
    setUp(() async {
      await ok(a, 'device.add', {
        'id': 'lamp',
        'name': 'Lamp',
        'driver': 'test_light',
        'host': 'virtual',
      });
      await ok(a, 'alerts.set', {'offline': true, 'battery': false});
      await ok(a, 'alerts.device', {
        'id': 'lamp',
        'offline': false,
        'minutes': 30,
      });
    });

    test('the house switches and a device\'s own choice come back', () async {
      await imported(b, await exported(a));
      final got = await ok(b, 'alerts.get');
      expect((got['offline'], got['battery']), (true, false));
      expect(got['devices'], {
        'lamp': {'offline': false, 'minutes': 30},
      });
    });

    test('merge and replace both take the backup\'s switches', () async {
      await ok(b, 'alerts.set', {'offline': false, 'battery': true});
      final backup = await exported(a);
      await imported(b, backup);
      var got = await ok(b, 'alerts.get');
      expect((got['offline'], got['battery']), (true, false));
      await ok(b, 'alerts.set', {'offline': false});
      await imported(b, backup, mode: 'replace');
      got = await ok(b, 'alerts.get');
      expect((got['offline'], got['battery']), (true, false));
    });
  });

  group('lessons and circuits', () {
    test('come back into a fresh engine', () async {
      await ok(a, 'learn.done', {'id': 'uno-01'});
      final made = await ok(a, 'sim.new', {'name': 'Blink'});
      await imported(b, await exported(a));
      final shown = await ok(b, 'learn.show', {'id': 'uno-01'});
      expect((shown['progress'] as Map)['state'], 'done');
      final list = (await ok(b, 'sim.list'))['circuits'] as List;
      expect([for (final c in list) (c as Map)['name']], ['Blink']);
      expect(
        (list.single as Map)['id'],
        (made['circuit'] as Map?)?['id'] ?? made['id'],
      );
    });
  });
}
