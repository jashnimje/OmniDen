@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `sim.run` with what the workbench's Network tool and serial monitor do
/// part way through a run: a line typed into serial, a page fetched, a
/// message published and the phone over Bluetooth LE. The run says what
/// the network did, as the Network tool shows it.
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
    expect(r['ok'], isTrue, reason: '$command -> $r');
    return r;
  }

  Future<String> lesson(String id) async =>
      ((await ok('sim.new', {'lesson': id}))['circuit']! as Map)['id']!
          as String;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_sim_events');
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

  test('a page fetched part way: the board answers it and its On link '
      'lights the LED', () async {
    final id = await lesson('esp32-07');
    final r = await ok('sim.run', {
      'id': id,
      'ms': 3000,
      'events': [
        {'at': 2000, 'do': 'fetch', 'url': '/'},
        {'at': 2500, 'do': 'fetch', 'url': '/on'},
      ],
    });
    final network = r['network']! as Map;
    expect(network['joined'], isTrue);
    final pages = [for (final p in network['pages']! as List) p as Map];
    expect([for (final p in pages) p['path']], ['/', '/on']);
    expect(pages.first['status'], 200);
    expect('${pages.first['body']}', contains('The light is off.'));
    final led = (r['parts']! as Map)['led1']! as Map;
    expect(led['brightness'], greaterThan(0.05));
    expect(r.containsKey('missed'), isFalse);
  });

  test('the broker password typed into serial, then a message published '
      'to the board, which answers on its state topic', () async {
    final id = await lesson('esp32-08');
    final r = await ok('sim.run', {
      'id': id,
      'ms': 5000,
      'events': [
        {'at': 300, 'do': 'serial', 'text': 'den-broker-1'},
        {
          'at': 4000,
          'do': 'publish',
          'topic': 'den/light/set',
          'payload': 'on',
        },
      ],
    });
    final broker = (r['network']! as Map)['broker']! as Map;
    final messages = [
      for (final m in broker['messages']! as List)
        '${(m as Map)['from']} ${m['topic']} ${m['payload']}',
    ];
    expect(messages, contains('lesson den/light/set on'));
    expect(messages.last, 'board den/light/state on');
  });

  test('the phone connects and writes, and what could not happen is '
      'said', () async {
    final id = await lesson('esp32-09');
    final r = await ok('sim.run', {
      'id': id,
      'ms': 1500,
      'events': [
        {'at': 800, 'do': 'connect'},
        {
          'at': 1000,
          'do': 'write',
          'characteristic':
              '4fafc201-1fb5-459e-8fcc-c5c9c331914b/'
              'beb5483e-36e1-4688-b7f5-ea07361b26a8',
          'value': '1',
        },
        {'at': 1100, 'do': 'publish', 'topic': 'a', 'payload': 'b'},
      ],
    });
    expect('${r['serial']}', contains('LED on'));
    expect(((r['network']! as Map)['ble']! as Map)['connected'], isTrue);
    expect(r['missed'], [
      'At 1100 ms, publish did not happen: the circuit has no MQTT broker.',
    ]);
  });

  test('events are checked before the run', () async {
    final id = await lesson('esp32-07');
    for (final (events, why) in [
      ('x', 'events is a list'),
      (
        [
          {'at': 10, 'do': 'dance'},
        ],
        'each event is',
      ),
      (
        [
          {'at': 5000, 'do': 'connect'},
        ],
        'outside the run',
      ),
      (
        [
          {'at': 10, 'do': 'fetch'},
        ],
        'fetch needs url',
      ),
    ]) {
      final r = await call('sim.run', {'id': id, 'ms': 1000, 'events': events});
      expect(r['ok'], isFalse);
      expect('${r['error']}', contains(why));
    }
  });
}
