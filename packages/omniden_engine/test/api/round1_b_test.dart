@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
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

/// A computer that runs a command: every step on it is high risk.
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
      'label': 'Say',
      'command': {
        'argv': ['/usr/bin/true'],
      },
    },
  ],
};

/// The fixes of verification round 1, area B: the logbook's day pages,
/// A flow clock that moves only when the test moves it, so how long a state
/// has held does not depend on how fast the machine runs.
class _SteppedClock implements FlowClock {
  _SteppedClock(this._at);

  DateTime _at;

  void advance(Duration by) => _at = _at.add(by);

  @override
  DateTime now() => _at;

  @override
  Future<void> sleep(Duration duration, CancelToken token) =>
      const SystemFlowClock().sleep(duration, token);
}

/// "for at least" over changing values, scene Undo, rule needs, agent
/// limits and the clock words of ideas.
void main() {
  late Directory home;
  late OmniEngine engine;
  _SteppedClock? clock;

  Future<OmniEngine> open() => OmniEngine.open(
    home: home,
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    clock: clock ?? const SystemFlowClock(),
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

  Future<Map<String, Object?>> state(String id) async => Map.from(
    ((await ok('device.get', {'id': id}))['device'] as Map)['state'] as Map,
  );

  Future<void> set(String id, String capability, Object value) =>
      ok('device.invoke', {
        'id': id,
        'capability': capability,
        'params': {'value': value},
      });

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_round1_b');
    engine = await open();
    await ok('driver.register', {'manifest': _light});
    for (final (id, name) in [('lamp', 'Desk lamp'), ('hall', 'Hall lamp')]) {
      await ok('device.add', {'id': id, 'name': name, 'driver': 'test_light'});
    }
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
    clock = null;
  });

  group('the logbook', () {
    /// Writes [at] as brightness changes of the desk lamp, with the engine
    /// closed, as if recorded at those times.
    Future<void> seed(List<DateTime> at) async {
      await engine.close();
      final db = OmniDatabase.file(File('${home.path}/omniden.sqlite'));
      await DriftHistoryStore(db).add('lamp', [
        for (final (i, t) in at.indexed)
          HistoryEntry(t.toUtc(), 'brightness', i),
      ]);
      await db.close();
      engine = await open();
    }

    String dayOf(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';

    test('Earlier on one day goes on from the page, not from the end of the '
        'day again', () async {
      final day = DateTime(2026, 6, 10);
      await seed([
        for (var i = 0; i < 6; i++) day.add(Duration(hours: 8, minutes: i)),
      ]);
      final first = await ok('logbook.list', {
        'day': dayOf(day),
        'device': 'lamp',
        'limit': 3,
      });
      final next = first['next'] as Map;
      final second = await ok('logbook.list', {
        'day': dayOf(day),
        'device': 'lamp',
        'limit': 3,
        ...next,
      });
      List<Object?> times(Map<String, Object?> r) => [
        for (final e in r['entries'] as List) (e as Map)['at'],
      ];
      expect(times(first), hasLength(3));
      expect(times(second), hasLength(3));
      expect(times(second).toSet().intersection(times(first).toSet()), isEmpty);
    });

    test('an entry at midnight is on its own day', () async {
      final day = DateTime(2026, 6, 11);
      await seed([day, day.add(const Duration(hours: 9))]);
      final entries =
          (await ok('logbook.list', {
                'day': dayOf(day),
                'device': 'lamp',
              }))['entries']
              as List;
      expect(entries, hasLength(2));
    });
  });

  group('"for at least"', () {
    late _SteppedClock steps;

    setUp(() async {
      steps = clock = _SteppedClock(DateTime(2026, 6, 10, 12));
      await engine.close();
      engine = await open();
    });

    /// Sets the lamp's brightness and waits until the flows have stamped it.
    Future<void> brightness(int value) async {
      await set('lamp', 'brightness', value);
      while (engine.flows.stateChanges['lamp']?['brightness']?.last.$2 !=
          value) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    /// Waits until the flows have read the lamp's state back at start.
    Future<void> readBack() async {
      while (engine.flows.stateSince['lamp']?['brightness'] == null) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    void wait(int ms) => steps.advance(Duration(milliseconds: ms));
    Future<void> saveRule() => ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'bright_long',
        'name': 'Bright for a while',
        'when': ['manual'],
        'onlyIf': [
          {'state': 'lamp.brightness', 'op': '>', 'value': 25, 'for': 1200},
        ],
        'then': [
          {
            'do': 'hall.power',
            'params': {'value': true},
          },
        ],
      },
    });

    test('counts on while every value keeps the compare true', () async {
      await saveRule();
      await brightness(26);
      wait(700);
      // Still above 25: the time it has been above 25 goes on.
      await brightness(27);
      wait(700);
      await ok('automation.run', {'id': 'bright_long'});
      expect((await state('hall'))['power'], isTrue);
    });

    test('starts again when a value makes the compare false', () async {
      await saveRule();
      await brightness(26);
      wait(700);
      await brightness(10);
      await brightness(27);
      wait(700);
      await ok('automation.run', {'id': 'bright_long'});
      expect((await state('hall'))['power'], isNot(isTrue));
    });

    test('a state read back at start counts from then', () async {
      await set('lamp', 'brightness', 60);
      await saveRule();
      await engine.close();
      engine = await open();
      await readBack();
      wait(1300);
      await ok('automation.run', {'id': 'bright_long'});
      expect((await state('hall'))['power'], isTrue);
    });

    test('evaluates across the kept values', () {
      final now = DateTime(2026, 6, 10, 12);
      final ctx = EvalContext(
        now: now,
        deviceStates: {
          'lamp': {'brightness': 27},
        },
        stateSince: {
          'lamp': {'brightness': now.subtract(const Duration(minutes: 5))},
        },
        stateChanges: {
          'lamp': {
            'brightness': [
              (now.subtract(const Duration(minutes: 30)), 10),
              (now.subtract(const Duration(minutes: 11)), 26),
              (now.subtract(const Duration(minutes: 5)), 27),
            ],
          },
        },
      );
      bool holds(int minutes) => evaluateRule({
        'type': 'compare',
        'left': {'state': 'lamp.brightness'},
        'op': '>',
        'right': {'literal': 25},
        'forMs': minutes * 60000,
      }, ctx);
      expect(holds(10), isTrue);
      expect(holds(12), isFalse);
    });
  });

  group('scene Undo', () {
    Future<void> saveScene() => ok('scene.save', {
      'id': 'movie',
      'name': 'Movie time',
      'trusted': true,
      'actions': [
        {
          'do': 'lamp.power',
          'params': {'value': true},
        },
      ],
    });

    test(
      'a second run that changes nothing keeps the first run\'s Undo',
      () async {
        await set('lamp', 'power', false);
        await saveScene();
        expect((await ok('scene.run', {'id': 'movie'}))['canUndo'], isTrue);
        expect((await ok('scene.run', {'id': 'movie'}))['canUndo'], isTrue);
        final undone = await ok('scene.undo', {'id': 'movie'});
        expect(undone['message'], 'Put back Desk lamp');
        expect((await state('lamp'))['power'], isFalse);
      },
    );

    test('a run that changes nothing says there is nothing to undo', () async {
      await set('lamp', 'power', true);
      await saveScene();
      expect((await ok('scene.run', {'id': 'movie'}))['canUndo'], isFalse);
    });

    test(
      'keeps no high-risk step to put back, so Undo never runs one',
      () async {
        await ok('driver.register', {'manifest': _light, 'byAgent': true});
        await ok('driver.approve', {'id': 'test_light'});
        final agentLight = {..._light, 'id': 'agent_light', 'name': 'Agent'};
        await ok('driver.register', {'manifest': agentLight, 'byAgent': true});
        await ok('device.add', {
          'id': 'strange',
          'name': 'Strange lamp',
          'driver': 'agent_light',
        });
        await set('strange', 'power', false);
        await ok('scene.save', {
          'id': 'odd',
          'name': 'Odd',
          'trusted': true,
          'actions': [
            {
              'do': 'strange.power',
              'params': {'value': true},
            },
          ],
        });
        await ok('scene.run', {'id': 'odd'});
        final kept = jsonDecode(
          File('${home.path}/scene_undo.json').readAsStringSync(),
        ) as Map;
        final strange =
            ((kept['odd'] as Map)['devices'] as Map)['strange'] as Map;
        expect(strange['restore'], isEmpty);
      },
    );
  });

  group('a rule that needs the home\'s location', () {
    test('is saved off when the sun sits inside a not', () async {
      final saved = await ok('automation.save', {
        'form': 'rule',
        'spec': {
          'name': 'Not at night',
          'when': ['manual'],
          'onlyIf': [
            {
              'not': {
                'sun': {'after': 'sunset'},
              },
            },
          ],
          'then': [
            {
              'do': 'lamp.power',
              'params': {'value': true},
            },
          ],
        },
      });
      expect(saved['enabled'], isFalse);
      expect('${saved['needs']}', contains("home's location"));
    });

    test('is saved off when an if step checks the sun', () async {
      final saved = await ok('automation.save', {
        'form': 'rule',
        'spec': {
          'name': 'Lamp if dark',
          'when': ['manual'],
          'then': [
            {
              'if': [
                {
                  'sun': {'after': 'sunset'},
                },
              ],
              'then': [
                {
                  'do': 'lamp.power',
                  'params': {'value': true},
                },
              ],
            },
          ],
        },
      });
      expect(saved['enabled'], isFalse);
      expect((saved['needs'] as List).single, containsPair('path', 'then[0]'));
    });
  });

  group('an agent', () {
    setUp(() => ok('agent.access.set', {'access': 'setup'}));

    test(
      'cannot put back a saved value a high-risk automation reads',
      () async {
        await ok('driver.register', {'manifest': _host});
        await ok('device.add', {
          'id': 'mac',
          'name': 'Mac',
          'driver': 'test_host',
          'host': 'local',
        });
        await ok('automation.save', {
          'form': 'rule',
          'trusted': true,
          'spec': {
            'id': 'guest_say',
            'name': 'Guest hello',
            'when': ['manual'],
            'onlyIf': [
              {'var': r'$Guests', 'op': '==', 'value': true},
            ],
            'then': [
              {'do': 'mac.say'},
            ],
          },
        });
        await ok('var.set', {'name': 'Guests', 'value': true});
        await ok('var.remove', {'name': 'Guests'});
        final refused = await fails('agent.call', {
          'command': 'removed.restore',
          'args': {'kind': 'value', 'id': 'Guests'},
        }, 'needs_user');
        expect(refused['message'], contains('high-risk'));
        // The user still can.
        await ok('removed.restore', {'kind': 'value', 'id': 'Guests'});
      },
    );

    test('looks for new things on the network only', () {
      expect(
        agentArgs('thing.found', {'scan': true})['methods'],
        agentFindMethods,
      );
      expect(agentArgs('thing.found', const {})['methods'], isNull);
    });
  });

  test('ideas after an add read the time as the caller reads it', () async {
    // The app sends its clock with the commands this lists.
    expect(clockWordCommands, contains('automation.ideas'));
    await ok('driver.register', {
      'manifest': {..._light, 'id': 'test_plug', 'category': 'power'},
    });
    await ok('device.add', {
      'id': 'kettle',
      'name': 'Kettle',
      'driver': 'test_plug',
    });
    List<Object?> names(Map<String, Object?> r) => [
      for (final i in r['ideas'] as List) (i as Map)['name'],
    ];
    expect(names(await ok('automation.ideas', {'device': 'kettle'})), [
      'Kettle on at 07:00 on weekdays',
      'Kettle off at 23:00',
    ]);
    expect(
      names(await ok('automation.ideas', {'device': 'kettle', 'hour12': true})),
      ['Kettle on at 7:00 AM on weekdays', 'Kettle off at 11:00 PM'],
    );
  });

  test('device.replace keeps a rule of another house on when that house has a '
      'location', () async {
    final house = await ok('house.add', {'name': 'Cabin'});
    final cabin = '${(house['house'] as Map?)?['id'] ?? house['id']}';
    await ok('home.location.set', {
      'latitude': 51.5,
      'longitude': 0.0,
      'house': cabin,
    });
    await ok('device.add', {
      'id': 'porch',
      'name': 'Porch',
      'driver': 'test_light',
      'house': cabin,
    });
    await ok('device.add', {
      'id': 'porch2',
      'name': 'Porch two',
      'driver': 'test_light',
      'house': cabin,
    });
    await ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'house': cabin,
      'spec': {
        'id': 'porch_dusk',
        'name': 'Porch at dusk',
        'when': [
          {'sun': 'sunset'},
        ],
        'then': [
          {
            'do': 'porch.power',
            'params': {'value': true},
          },
        ],
      },
    });
    expect(
      (await ok('automation.get', {'id': 'porch_dusk'}))['enabled'],
      isTrue,
    );
    await ok('device.replace', {'from': 'porch', 'to': 'porch2'});
    expect(
      (await ok('automation.get', {'id': 'porch_dusk'}))['enabled'],
      isTrue,
    );
  });
}
