@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/houses.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A light with no wire under it, so a command's state is its state.
const _light = {
  'schemaVersion': 1,
  'id': 'scope_bulb',
  'name': 'Scope bulb',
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

/// A motion sensor, which automation.ideas pairs with a light near it.
const _motion = {
  'schemaVersion': 1,
  'id': 'scope_motion',
  'name': 'Scope motion',
  'category': 'sensor',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'motion',
      'type': 'sensor',
      'label': 'Motion',
      'stateJsonPath': r'$.motion',
    },
  ],
};

/// What only Bangalore holds. A command run in Mumbai that answers with any
/// of these has read across houses.
const _bangalore = [
  'desk_lamp',
  'Desk lamp',
  'old_desk',
  'Old desk',
  'desk_at_seven',
  'Desk at seven',
  'desk_late',
  'desk_off',
  'Desk off',
  'guestsb',
  'Teab',
  '"study"',
  'Study',
  'draft_bdesk',
  'Bdraft rule',
  'Attic',
];

Map<String, Object?> _deskRule(String name, bool on) => {
  'name': name,
  'when': [
    {'time': '19:00'},
  ],
  'then': [
    {
      'do': 'desk_lamp.power',
      'params': {'value': on},
    },
  ],
};

void main() {
  late Directory home;
  late OmniEngine engine;

  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) => engine.handle(command, args);

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await call(command, args);
    expect(r['ok'], isTrue, reason: '$command $args -> $r');
    return r;
  }

  List<String> leaks(Map<String, Object?> r) {
    final text = jsonEncode(r);
    return [
      for (final m in _bangalore)
        if (text.contains(m)) m,
    ];
  }

  /// Mumbai (the first house) and Bangalore, each with a light in a room,
  /// automations, a scene, a value, a timer, a favourite and what was
  /// removed from it. Bangalore also has two rules that fight over its
  /// light, and a removed light its automation still names.
  Future<void> twoHouses() async {
    await ok('house.rename', {'id': 'home', 'name': 'Mumbai'});
    await ok('house.add', {'name': 'Bangalore'});
    await ok('driver.register', {'manifest': _light});
    await ok('driver.register', {'manifest': _motion});
    for (final (house, room, lamp, name) in const [
      ('bangalore', 'Study', 'desk_lamp', 'Desk lamp'),
      ('home', 'Hall', 'hall_lamp', 'Hall lamp'),
    ]) {
      await ok('room.save', {'name': room, 'house': house});
      await ok('device.add', {
        'id': lamp,
        'name': name,
        'driver': 'scope_bulb',
        'host': 'virtual',
        'room': room.toLowerCase(),
        'house': house,
      });
      await ok('device.organize', {'id': lamp, 'favourite': true});
      await ok('device.invoke', {
        'id': lamp,
        'capability': 'power',
        'params': {'value': true},
      });
    }
    await ok('device.add', {
      'id': 'old_desk',
      'name': 'Old desk',
      'driver': 'scope_bulb',
      'host': 'virtual',
      'house': 'bangalore',
    });
    await ok('automation.save', {
      'form': 'rule',
      'spec': {
        'name': 'Old desk at night',
        'when': [
          {'time': '22:00'},
        ],
        'then': [
          {
            'do': 'old_desk.power',
            'params': {'value': true},
          },
        ],
      },
      'trusted': true,
      'house': 'bangalore',
    });
    await ok('device.remove', {'id': 'old_desk'});
    await ok('device.add', {
      'id': 'hall_motion',
      'name': 'Hall motion',
      'driver': 'scope_motion',
      'host': 'virtual',
      'house': 'home',
    });
    await ok('automation.save', {
      'form': 'rule',
      'spec': _deskRule('Desk at seven', true),
      'trusted': true,
      'house': 'bangalore',
    });
    await ok('automation.save', {
      'form': 'rule',
      'spec': _deskRule('Desk late', false),
      'trusted': true,
      'house': 'bangalore',
    });
    await ok('scene.save', {
      'name': 'Desk off',
      'actions': ['desk_lamp.power=false'],
      'trusted': true,
      'house': 'bangalore',
    });
    await ok('var.set', {
      'name': 'guestsb',
      'value': true,
      'house': 'Bangalore',
    });
    await ok('timer.start', {
      'name': 'Teab',
      'ms': 600000,
      'house': 'Bangalore',
    });
    await ok('automation.draft.save', {
      'id': 'draft_bdesk',
      'spec': _deskRule('Bdraft rule', true),
      'house': 'bangalore',
    });
    await ok('room.save', {'name': 'Attic', 'house': 'bangalore'});
    await ok('room.remove', {'id': 'attic'});
  }

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_scope');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
    await twoHouses();
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  /// Every command that reads one house's data, with what it needs beyond
  /// the house. `byThing` marks a command whose house is the house of the
  /// thing it names rather than the view. `bangalore` is false where the
  /// fixture leaves Bangalore nothing to show for that command.
  final reads =
      <(String, Map<String, Object?>, {bool byThing, bool bangalore})>[
        ('device.list', {}, byThing: false, bangalore: true),
        ('room.list', {}, byThing: false, bangalore: true),
        ('automation.list', {}, byThing: false, bangalore: true),
        ('flow.list', {}, byThing: false, bangalore: true),
        ('scene.list', {}, byThing: false, bangalore: true),
        ('link.list', {}, byThing: false, bangalore: false),
        ('tag.list', {}, byThing: false, bangalore: false),
        ('zone.list', {}, byThing: false, bangalore: false),
        ('var.list', {}, byThing: false, bangalore: true),
        ('timer.list', {}, byThing: false, bangalore: true),
        ('suggest.list', {}, byThing: false, bangalore: false),
        ('home.stats', {}, byThing: false, bangalore: false),
        ('energy.summary', {}, byThing: false, bangalore: false),
        ('energy.cost', {}, byThing: false, bangalore: false),
        ('automation.removed', {}, byThing: false, bangalore: false),
        ('removed.list', {}, byThing: false, bangalore: true),
        ('favourite.tiles', {}, byThing: false, bangalore: true),
        ('favourite.suggestion', {}, byThing: false, bangalore: false),
        ('home.kinds', {}, byThing: false, bangalore: true),
        ('home.layout', {}, byThing: false, bangalore: false),
        ('automation.draft.list', {}, byThing: false, bangalore: true),
        ('logbook.list', {}, byThing: false, bangalore: true),
        ('home.activity', {}, byThing: false, bangalore: true),
        ('automation.conflicts', {}, byThing: false, bangalore: true),
        ('agent.describe', {}, byThing: false, bangalore: true),
        ('security.get', {}, byThing: false, bangalore: false),
        ('home.mode', {}, byThing: false, bangalore: false),
        ('alerts.get', {}, byThing: false, bangalore: false),
        ('home.location', {}, byThing: false, bangalore: false),
        ('energy.price', {}, byThing: false, bangalore: false),
        ('awaylight.get', {}, byThing: false, bangalore: false),
        ('sunlight.get', {}, byThing: false, bangalore: false),
        (
          'rule.parse',
          {'text': 'at 7 pm turn on desk lamp'},
          byThing: false,
          bangalore: true,
        ),
        (
          'command.interpret',
          {'text': 'turn on desk lamp'},
          byThing: false,
          bangalore: false,
        ),
        (
          'link.options',
          {'from': 'hall_lamp.power'},
          byThing: true,
          bangalore: false,
        ),
        (
          'automation.ideas',
          {'device': 'hall_motion'},
          byThing: true,
          bangalore: false,
        ),
        (
          'device.replace.offers',
          {'id': 'hall_lamp'},
          byThing: true,
          bangalore: false,
        ),
      ];

  group('every per-house read keeps to its house', () {
    for (final (command, args, :byThing, :bangalore) in reads) {
      test(command, () async {
        for (final house in ['Mumbai', 'home', 'mumbai']) {
          final r = await ok(command, {...args, 'house': house});
          expect(leaks(r), isEmpty, reason: '$command in $house: $r');
        }
        if (bangalore) {
          // The check can see a leak: the same read in Bangalore shows
          // Bangalore's records.
          final there = await ok(command, {...args, 'house': 'Bangalore'});
          expect(leaks(there), isNotEmpty, reason: '$command in Bangalore');
        }
        // The CLI and an agent pass their chosen house only to the house
        // view commands, so a read that keeps to the view must be one.
        if (!byThing) {
          expect(
            houseViewCommands.contains(command) || command == 'agent.describe',
            isTrue,
            reason: '$command is not a house view command',
          );
        }
      });
    }
  });

  group('writes in one house leave the other alone', () {
    test('home.allOff in Mumbai leaves the desk lamp on', () async {
      await ok('home.allOff', {'kind': 'lights', 'house': 'Mumbai'});
      final desk = await ok('device.get', {'id': 'desk_lamp'});
      expect(((desk['device'] as Map)['state'] as Map)['power'], isTrue);
    });

    test('a timer of Bangalore is not cancelled from Mumbai', () async {
      final r = await call('timer.cancel', {'name': 'Teab', 'house': 'Mumbai'});
      expect(r['ok'], isFalse);
      expect(leaks(await ok('timer.list', {'house': 'Bangalore'})), ['Teab']);
    });

    test('a scene captured in Mumbai cannot take a Bangalore room', () async {
      final r = await call('scene.capture', {
        'name': 'Study now',
        'room': 'study',
        'house': 'Mumbai',
      });
      expect(r['ok'], isFalse, reason: '$r');
    });

    test('a room is found by name only in the house named', () async {
      final r = await call('room.state', {'room': 'Study', 'house': 'Mumbai'});
      expect((r['error'] as Map?)?['type'], 'not_found', reason: '$r');
      await ok('room.state', {'room': 'Study', 'house': 'Bangalore'});
      // Each house may have a Living room, and each is its own.
      final there = await ok('room.save', {
        'name': 'Living',
        'house': 'bangalore',
      });
      final here = await ok('room.save', {'name': 'Living', 'house': 'home'});
      String idOf(Map<String, Object?> r) => '${(r['room'] as Map)['id']}';
      await ok('device.organize', {'id': 'desk_lamp', 'room': idOf(there)});
      await ok('device.organize', {'id': 'hall_lamp', 'room': idOf(here)});
      final mumbai = await ok('room.invoke', {
        'room': 'Living',
        'capability': 'power',
        'params': {'value': false},
        'house': 'Mumbai',
      });
      expect(leaks(mumbai), isEmpty, reason: '$mumbai');
      final desk = await ok('device.get', {'id': 'desk_lamp'});
      expect(((desk['device'] as Map)['state'] as Map)['power'], isTrue);
    });

    test('an automation\'s "each thing in a room" takes its own house\'s '
        'room of that name', () async {
      final there = await ok('room.save', {
        'name': 'Living',
        'house': 'bangalore',
      });
      final here = await ok('room.save', {'name': 'Living', 'house': 'home'});
      String idOf(Map<String, Object?> r) => '${(r['room'] as Map)['id']}';
      await ok('device.organize', {'id': 'desk_lamp', 'room': idOf(there)});
      await ok('device.organize', {'id': 'hall_lamp', 'room': idOf(here)});
      final saved = await ok('automation.save', {
        'form': 'rule',
        'trusted': true,
        'house': 'Mumbai',
        'spec': {
          'id': 'living_off',
          'name': 'Living off',
          'when': ['manual'],
          'then': [
            {
              'forEach': {
                'in': 'room:Living',
                'do': [
                  {
                    'do': '{{%item}}.power',
                    'params': {'value': false},
                  },
                ],
              },
            },
          ],
        },
      });
      await ok('automation.run', {'id': saved['id']});
      Future<Object?> power(String id) async =>
          (((await ok('device.get', {'id': id}))['device'] as Map)['state']
              as Map)['power'];
      expect(await power('hall_lamp'), isFalse);
      expect(await power('desk_lamp'), isTrue);
    });

    test('a value of Bangalore is not set or removed from Mumbai', () async {
      final set = await call('var.set', {
        'name': 'guestsb',
        'value': false,
        'house': 'Mumbai',
      });
      expect(set['ok'], isFalse, reason: '$set');
      // Set again with no house, it keeps its house.
      await ok('var.set', {'name': 'guestsb', 'value': true});
      final r = await call('var.remove', {
        'name': 'guestsb',
        'house': 'Mumbai',
      });
      expect(r['ok'], isFalse, reason: '$r');
      expect(
        ((await ok('var.list', {'house': 'Bangalore'}))['variables']
            as Map)['guestsb'],
        isTrue,
      );
    });
  });

  group('a restore into one house', () {
    // A backup with an automation that names a removed thing does not
    // restore, so these leave the old desk lamp's rule out.
    setUp(() => ok('automation.remove', {'id': 'old_desk_at_night'}));

    test(
      'never touches the lessons, circuits, parts or projects of the home',
      () async {
        await ok('learn.done', {'id': 'foundations-08'});
        await ok('sim.new', {'name': 'Before'});
        final backup =
            (await ok('config.export', {'house': 'Bangalore'}))['backup']!
                as Map;
        expect(backup['lessons'], isNotNull);
        expect(backup['circuits'], isNotEmpty);
        // Made after the backup: a replace of the whole home would drop them.
        await ok('learn.done', {'id': 'foundations-07'});
        await ok('sim.new', {'name': 'After'});

        for (final mode in ['replace', 'merge']) {
          final r = await ok('config.import', {
            'backup': backup,
            'mode': mode,
            'house': 'Bangalore',
          });
          expect(r['keptForWholeHome'], [
            'lessons',
            'circuits',
            'parts',
            'projects',
          ], reason: mode);
          final shown = await ok('learn.show', {'id': 'foundations-07'});
          expect((shown['progress'] as Map)['state'], 'done', reason: mode);
          final circuits = (await ok('sim.list'))['circuits'] as List;
          expect(
            circuits.map((c) => (c as Map)['name']),
            unorderedEquals(['Before', 'After']),
            reason: mode,
          );
        }
        // The house itself came back as the backup has it.
        expect(
          leaks(await ok('automation.list', {'house': 'Bangalore'})),
          contains('desk_at_seven'),
        );
      },
    );

    test('of the whole home still takes them', () async {
      await ok('learn.done', {'id': 'foundations-08'});
      final backup = (await ok('config.export'))['backup']! as Map;
      await ok('learn.done', {'id': 'foundations-07'});
      final r = await ok('config.import', {
        'backup': backup,
        'mode': 'replace',
      });
      expect(r.containsKey('keptForWholeHome'), isFalse);
      final shown = await ok('learn.show', {'id': 'foundations-07'});
      expect((shown['progress'] as Map?)?['state'], isNot('done'));
    });
  });
}
