@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';
import 'automation_harness.dart';

const _light = {
  'schemaVersion': 1,
  'id': 'day_bulb',
  'name': 'Day bulb',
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

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

void main() {
  test('the states read back at start are stamped with the engine\'s '
      'clock', () async {
    final dir = await Directory.systemTemp.createTemp('omni_load_clock');
    final at = DateTime.utc(2031, 3, 4, 5, 6, 7);
    final harness = await AutomationHarness.open(
      dir,
      clock: InstantFlowClock(at),
    );
    try {
      expect(harness.core.flows.now(), at);
      expect(harness.core.flows.stateSince['lamp']?['state'], at);
      expect(harness.core.flows.stateChanges['lamp']?['state']?.first.$1, at);
    } finally {
      await harness.shutdown();
      await dir.delete(recursive: true);
    }
  });

  group('the logbook\'s day', () {
    late Directory home;
    late OmniEngine engine;

    setUp(() async {
      home = await Directory.systemTemp.createTemp('omni_log_day');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );
    });

    tearDown(() async {
      await engine.close();
      await home.delete(recursive: true);
    });

    Future<Map<String, Object?>> ok(
      String command, [
      Map<String, Object?> args = const {},
    ]) async {
      final r = await engine.handle(command, args);
      expect(r['ok'], isTrue, reason: '$command -> $r');
      return r;
    }

    test('is the phone\'s day, from the offset it sends', () async {
      await ok('driver.register', {'manifest': _light});
      await ok('device.add', {
        'id': 'porch',
        'name': 'Porch',
        'driver': 'day_bulb',
        'host': 'virtual',
      });
      await ok('device.invoke', {
        'id': 'porch',
        'capability': 'power',
        'params': {'value': true},
      });
      final now = DateTime.now();
      final hubDay = _date(now);
      // A phone whose date is not the hub's right now: some offset from
      // UTC between -12 and +14 hours always gives one.
      final offset = [for (var h = -12; h <= 14; h++) h * 60].firstWhere(
        (m) => _date(now.toUtc().add(Duration(minutes: m))) != hubDay,
      );
      final phoneDay = _date(now.toUtc().add(Duration(minutes: offset)));

      List<Object?> devicesOf(Map<String, Object?> r) => [
        for (final e in r['entries'] as List) (e as Map)['device'],
      ];
      final onPhone = await ok('logbook.list', {
        'day': phoneDay,
        'utcOffsetMinutes': offset,
      });
      expect(devicesOf(onPhone), contains('porch'));
      // The hub's own day, as before, with no offset.
      final onHub = await ok('logbook.list', {'day': hubDay});
      expect(devicesOf(onHub), contains('porch'));
      // The phone's day with the hub's clock is another day.
      final wrong = await ok('logbook.list', {'day': phoneDay});
      expect(devicesOf(wrong), isNot(contains('porch')));

      final bad = await engine.handle('logbook.list', {
        'day': phoneDay,
        'utcOffsetMinutes': 900,
      });
      expect((bad['error'] as Map)['type'], 'invalid');
    });

    test('a day the clocks change in ends at its own next midnight', () async {
      await ok('driver.register', {'manifest': _light});
      await ok('device.add', {
        'id': 'porch',
        'name': 'Porch',
        'driver': 'day_bulb',
        'host': 'virtual',
      });
      // A phone in Berlin: 29 March 2026 starts at UTC+1 and ends at UTC+2,
      // 25 October starts at UTC+2 and ends at UTC+1.
      final at = [
        DateTime.utc(2026, 3, 29, 21, 30), // 23:30 on the 29th
        DateTime.utc(2026, 3, 29, 22, 30), // 00:30 on the 30th
        DateTime.utc(2026, 10, 25, 22, 30), // 23:30 on the 25th
        DateTime.utc(2026, 10, 25, 23, 30), // 00:30 on the 26th
      ];
      await engine.close();
      final db = OmniDatabase.file(File('${home.path}/omniden.sqlite'));
      await DriftHistoryStore(db).add('porch', [
        for (final (i, t) in at.indexed) HistoryEntry(t, 'power', i.isEven),
      ]);
      await db.close();
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );

      Future<List<Object?>> day(String day, int offset, int next) async => [
        for (final e
            in (await ok('logbook.list', {
                  'day': day,
                  'device': 'porch',
                  'utcOffsetMinutes': offset,
                  'nextUtcOffsetMinutes': next,
                }))['entries']
                as List)
          DateTime.parse('${(e as Map)['at']}').toUtc(),
      ];
      expect(await day('2026-03-29', 60, 120), [at[0]]);
      expect(await day('2026-03-30', 120, 120), [at[1]]);
      expect(await day('2026-10-25', 120, 60), [at[2]]);
      expect(await day('2026-10-26', 60, 60), [at[3]]);
    });
  });
}
