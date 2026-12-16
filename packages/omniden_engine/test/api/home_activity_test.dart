@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A light on the virtual transport: commands are taken as sent.
const _light = {
  'schemaVersion': 1,
  'id': 'test_lamp',
  'name': 'Test lamp',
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
      'params': {
        'value': {
          'type': 'number',
          'integer': true,
          'min': 1,
          'max': 100,
          'unit': '%',
        },
      },
      'command': {'set': 'brightness', 'value': '{{value}}'},
      'stateJsonPath': r'$.brightness',
    },
  ],
};

/// Home's Activity: the day's device changes, by anyone, and automation
/// runs, one line per thing, the newest few.
void main() {
  late Directory home;
  late OmniEngine engine;

  Future<OmniEngine> open() => OmniEngine.open(
    home: home,
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
  );

  Future<Map<String, Object?>> ok(String c, [Map<String, Object?>? a]) async {
    final r = await engine.handle(c, a ?? const {});
    expect(r['ok'], isTrue, reason: '$c: $r');
    return r;
  }

  List<String> lines(Map<String, Object?> r) => [
    for (final e in (r['entries'] as List).cast<Map>())
      '${e['title']}: ${e['text']}',
  ];

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_home_activity');
    engine = await open();
    await ok('driver.register', {'manifest': _light});
    for (final (id, name) in const [
      ('desk', 'Desk lamp'),
      ('hall', 'Hall light'),
      ('porch', 'Porch light'),
    ]) {
      await ok('device.add', {'id': id, 'name': name, 'driver': 'test_lamp'});
    }
    await ok('device.add', {'id': 'pixel', 'name': 'Phone', 'driver': 'phone'});
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  /// Writes [entries] of each device straight into the engine's database,
  /// as if recorded at their own times, with the engine closed.
  Future<void> seed(Map<String, List<HistoryEntry>> entries) async {
    await engine.close();
    final db = OmniDatabase.file(File('${home.path}/omniden.sqlite'));
    for (final MapEntry(:key, :value) in entries.entries) {
      await DriftHistoryStore(db).add(key, value);
    }
    await db.close();
    engine = await open();
  }

  test('groups a device\'s changes of the day into one line, by whoever '
      'made them, and leaves out other days and phones', () async {
    final day = DateTime.utc(2026, 11, 20, 8);
    DateTime at(int minutes) => day.add(Duration(minutes: minutes));
    await seed({
      'desk': [
        HistoryEntry(at(0), 'power', true, by: 'user'),
        HistoryEntry(at(1), 'brightness', 60, by: 'agent'),
        // The device itself, from its own button or its own schedule.
        HistoryEntry(at(2), 'brightness', 40),
        HistoryEntry(at(3), 'power', false, by: 'user'),
      ],
      'hall': [
        HistoryEntry(at(-60 * 24), 'power', true, by: 'user'),
        HistoryEntry(at(5), 'online', false),
      ],
      'porch': [HistoryEntry(at(4), 'power', true)],
      'pixel': [
        for (var i = 0; i < 6; i++) HistoryEntry(at(10 + i), 'battery', 90 - i),
      ],
    });
    final args = {
      'day': '2026-11-20',
      'utcOffsetMinutes': 0,
      'nextUtcOffsetMinutes': 0,
    };
    final r = await ok('home.activity', args);
    expect(lines(r), [
      'Hall light: Stopped answering',
      'Porch light: Turned on',
      'Desk lamp: Turned off by you, 4 changes today',
    ]);
    expect(r['changes'], 6);
    expect(r['things'], 3);
    expect(r['complete'], isTrue);
    final desk = (r['entries'] as List).cast<Map>().last;
    expect(desk, containsPair('device', 'desk'));
    expect(desk, containsPair('count', 4));
    expect(desk, containsPair('latest', 'Turned off by you'));
    expect(desk, containsPair('at', at(3).toIso8601String()));

    // The newest few: a limit keeps the newest lines and every count.
    final two = await ok('home.activity', {...args, 'limit': 2});
    expect(lines(two), [
      'Hall light: Stopped answering',
      'Porch light: Turned on',
    ]);
    expect(two['things'], 3);
    expect(two['changes'], 6);

    final empty = await ok('home.activity', {...args, 'day': '2026-11-22'});
    expect(empty['entries'], isEmpty);
    expect(empty['changes'], 0);

    final bad = await engine.handle('home.activity', {'limit': 50});
    expect((bad['error'] as Map)['type'], 'invalid');
  });

  test('today, an automation\'s runs are one line, and the changes it made '
      'are the device\'s', () async {
    final saved = await ok('automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'name': 'Lamp on',
        'when': ['manual'],
        'then': ['desk.power=true'],
      },
    });
    await ok('automation.run', {'id': saved['id']});
    await pumpEventQueue();
    await ok('device.invoke', {
      'id': 'desk',
      'capability': 'power',
      'params': {'value': false},
    });
    await ok('automation.run', {'id': saved['id']});
    await pumpEventQueue();

    final r = await ok('home.activity');
    expect(
      lines(r),
      containsAll([
        'Lamp on: Ran, 2 runs today',
        'Desk lamp: Turned on by Lamp on, 3 changes today',
      ]),
    );
    expect(r['things'], 2);
    expect(r['changes'], 5);
    expect(agentRefusal('home.activity', const {}, AgentAccess.read), isNull);
  });
}
