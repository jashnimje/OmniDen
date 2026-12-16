@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/alerts.dart';
import 'package:omniden_engine/src/api/mode_commands.dart' show HomeFile;
import 'package:omniden_engine/src/api/mqtt_brokers.dart';
import 'package:omniden_engine/src/api/removed_things.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';
import 'automation_harness.dart';

/// A light with no wire under it.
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

const _evening = {
  'name': 'Evening lights',
  'when': [
    {'time': '18:00'},
  ],
  'then': [
    {
      'do': 'lamp.power',
      'params': {'value': true},
    },
  ],
};

void main() {
  late Directory home;
  late OmniEngine engine;
  late InMemorySecretStore secrets;

  Future<OmniEngine> open(Directory at) => OmniEngine.open(
    home: at,
    secrets: secrets,
    discoveryTargets: () async => [InternetAddress.loopbackIPv4],
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
  );

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final result = await engine.handle(command, args);
    expect(result['ok'], isTrue, reason: '$command -> $result');
    return result;
  }

  Future<Map<String, Object?>> fails(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final result = await engine.handle(command, args);
    expect(result['ok'], isFalse, reason: '$command -> $result');
    return Map<String, Object?>.from(result['error'] as Map);
  }

  /// Runs the Undo a remove's reply carries.
  Future<Map<String, Object?>> undo(Map<String, Object?> removed) {
    final u = removed['undo'] as Map;
    return ok('${u['command']}', Map<String, Object?>.from(u['args'] as Map));
  }

  Future<List<Map<String, Object?>>> removedList([String? kind]) async => [
    for (final r
        in (await ok('removed.list', {'kind': ?kind}))['removed'] as List)
      Map<String, Object?>.from(r as Map),
  ];

  Future<Map<String, Object?>> device(String id) async =>
      Map<String, Object?>.from(
        (await ok('device.get', {'id': id}))['device'] as Map,
      );

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_removed');
    secrets = InMemorySecretStore();
    engine = await open(home);
    await ok('driver.register', {'manifest': _light});
    await ok('device.add', {
      'id': 'lamp',
      'name': 'Desk lamp',
      'driver': 'test_light',
      'room': 'Study',
    });
    await ok('device.add', {
      'id': 'fan',
      'name': 'Fan',
      'driver': 'test_light',
      'room': 'Study',
    });
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  group('a room', () {
    test('comes back on Undo with the devices that were in it', () async {
      await ok('device.organize', {'id': 'fan', 'order': 3});
      final removed = await ok('room.remove', {'id': 'study'});
      expect(removed['restorable'], isTrue);
      expect(removed['kind'], 'room');
      expect(removed['undo'], {
        'command': 'removed.restore',
        'args': {'kind': 'room', 'id': 'study'},
      });
      expect((await device('lamp'))['roomId'], isNull);
      expect((await removedList()).single, containsPair('name', 'Study'));

      final back = await undo(removed);
      expect(back['devices'], unorderedEquals(['lamp', 'fan']));
      final rooms = (await ok('room.list'))['rooms'] as List;
      expect(rooms.cast<Map>().single['name'], 'Study');
      expect((await device('lamp'))['roomId'], 'study');
      expect((await device('fan'))['order'], 3);
      expect(await removedList(), isEmpty);
    });

    test('a device put in another room since stays there', () async {
      final removed = await ok('room.remove', {'id': 'study'});
      await ok('device.organize', {'id': 'fan', 'room': 'Hall'});
      await undo(removed);
      expect((await device('fan'))['room'], 'Hall');
      expect((await device('lamp'))['room'], 'Study');
    });

    test('is refused when a room of its name was added since', () async {
      final removed = await ok('room.remove', {'id': 'study'});
      await ok('room.save', {'name': 'study'});
      final u = removed['undo'] as Map;
      final error = await fails(
        '${u['command']}',
        Map<String, Object?>.from(u['args'] as Map),
      );
      expect(error['type'], 'exists');
      expect(await removedList('room'), hasLength(1), reason: 'still kept');
    });
  });

  test('a saved value comes back with its value', () async {
    await ok('var.set', {'name': 'guests', 'value': 3});
    final removed = await ok('var.remove', {'name': 'guests'});
    expect(removed['kind'], 'value');
    expect((await ok('var.list'))['variables'], isNot(contains('guests')));
    await undo(removed);
    expect((await ok('var.list'))['variables'], containsPair('guests', 3));
  });

  test('a remove that removes nothing keeps nothing', () async {
    final removed = await ok('var.remove', {'name': 'nothing_here'});
    expect(removed['restorable'], isNull);
    expect(await removedList(), isEmpty);
  });

  test('a place keeps its Wi-Fi when its area comes off, and the area comes '
      'back', () async {
    const geo = {'latitude': 51.5, 'longitude': -0.12, 'radiusM': 150};
    await ok('zone.save', {
      'zone': {
        'id': 'home',
        'name': 'Home',
        'geo': geo,
        'wifi': {
          'ssids': ['HomeNet'],
        },
      },
    });
    Future<Map> zone() async =>
        ((await ok('zone.list'))['zones'] as List).cast<Map>().single;

    final removed = await ok('zone.area.remove', {'id': 'home'});
    expect(removed['kind'], 'area');
    expect((await zone())['geo'], isNull);
    expect(((await zone())['wifi'] as Map)['ssids'], ['HomeNet']);
    expect((await removedList()).single['name'], 'The area of Home');

    await undo(removed);
    expect((await zone())['geo'], containsPair('radiusM', 150));
    expect(((await zone())['wifi'] as Map)['ssids'], ['HomeNet']);
  });

  test('a board pin comes back, and automations that use it work '
      'again', () async {
    await ok('device.add', {
      'id': 'desk',
      'name': 'Desk board',
      'driver': 'omniden_board',
      'host': '127.0.0.1',
      'port': 9,
      'provision': false,
      'settings': {
        'pins': {
          'relay': {'pin': 4, 'mode': 'out'},
          'button': {'pin': 5, 'mode': 'in_pullup'},
        },
      },
    });
    Future<Map> pins() async =>
        ((await device('desk'))['settings'] as Map)['pins'] as Map;

    final removed = await ok('board.pin.remove', {
      'id': 'desk',
      'pin': 'relay',
    });
    expect(removed['kind'], 'pin');
    expect(removed['undo'], {
      'command': 'removed.restore',
      'args': {'kind': 'pin', 'id': 'desk.relay'},
    });
    expect((await pins()).keys, ['button']);
    expect((await removedList()).single['name'], 'Relay on Desk board');

    await undo(removed);
    expect((await pins())['relay'], {'pin': 4, 'mode': 'out'});
    expect(
      (await fails('board.pin.remove', {'id': 'desk', 'pin': 'nope'}))['type'],
      'not_found',
    );
  });

  test('a moving scene and a saved template come back', () async {
    await ok('device.add', {
      'id': 'bulb',
      'name': 'Hall bulb',
      'driver': 'philips_wiz_udp',
      'host': '127.0.0.1',
    });
    await ok('lights.effect.save', {
      'name': 'Party',
      'steps': [
        {'color': '#ff8800', 'brightness': 80, 'holdMs': 500, 'fadeMs': 200},
      ],
      'lights': ['bulb'],
    });
    final effects = (await ok('lights.effect.list'))['effects'] as List;
    final id = '${(effects.single as Map)['id']}';
    final scene = await ok('lights.effect.remove', {'id': id});
    expect(scene['kind'], 'movingScene');
    expect((await ok('lights.effect.list'))['effects'], isEmpty);
    await undo(scene);
    expect(
      ((await ok('lights.effect.list'))['effects'] as List).single,
      containsPair('name', 'Party'),
    );

    await ok('automation.save', {
      'form': 'rule',
      'spec': _evening,
      'trusted': true,
    });
    final saved = await ok('automation.template.save', {
      'id': 'evening_lights',
    });
    final templateId = '${(saved['template'] as Map)['id']}';
    final template = await ok('automation.template.remove', {'id': templateId});
    expect(template['kind'], 'template');
    await undo(template);
    final templates = (await ok('automation.templates'))['templates'] as List;
    expect(templates.cast<Map>().map((t) => t['id']), contains(templateId));
  });

  test('a webhook comes back at the same address', () async {
    final made = await ok('webhook.create', {'name': 'Door bell'});
    final id = '${made['id'] ?? (made['webhook'] as Map)['id']}';
    final before = (await ok('webhook.list'))['webhooks'] as List;
    final removed = await ok('webhook.remove', {'id': id});
    expect(removed['kind'], 'webhook');
    expect((await ok('webhook.list'))['webhooks'], isEmpty);
    expect(
      '${await removedList()}',
      isNot(contains('tokenHash')),
      reason: 'the list never shows what a webhook keeps',
    );
    await undo(removed);
    expect((await ok('webhook.list'))['webhooks'], before);
  });

  test('a broker comes back with its password, and an expired one forgets '
      'it', () async {
    await ok('mqtt.broker.save', {'name': 'Home broker', 'host': '127.0.0.1'});
    await ok('mqtt.broker.password', {
      'id': 'home_broker',
      'password': 'made-up',
    });
    final removed = await ok('mqtt.broker.remove', {'id': 'home_broker'});
    expect(removed['kind'], 'broker');
    expect(await secrets.read(mqttBrokerSecretKey('home_broker')), isNull);
    await undo(removed);
    final broker =
        ((await ok('mqtt.broker.list'))['brokers'] as List).single as Map;
    expect(broker['hasPassword'], isTrue);
    expect(broker['isDefault'], isTrue);
    expect(await secrets.read(mqttBrokerSecretKey('home_broker')), 'made-up');
    expect(
      await secrets.read(MqttBrokers.removedSecretKey('home_broker')),
      isNull,
    );

    await ok('mqtt.broker.remove', {'id': 'home_broker'});
    expect(
      await secrets.read(MqttBrokers.removedSecretKey('home_broker')),
      'made-up',
    );
  });

  test('a removed thing is kept 30 days, and the store says which it '
      'drops', () async {
    final dir = await Directory.systemTemp.createTemp('omni_removed_store');
    final harness = await AutomationHarness.open(dir, addThings: false);
    try {
      final store = RemovedThingStore(harness.db);
      final now = DateTime.now();
      for (final (id, days) in [('old', 31), ('new', 29)]) {
        await store.add(
          RemovedThing(
            kind: RemovedKind.broker,
            id: id,
            name: id,
            removedAt: now.subtract(Duration(days: days)),
            data: const {},
          ),
        );
      }
      final dropped = <String>[];
      final kept = await store.all(
        now,
        expired: (r) async => dropped.add(r.id),
      );
      expect([for (final r in kept) r.id], ['new']);
      expect(dropped, ['old']);
      expect(await store.all(now), hasLength(1));
    } finally {
      await harness.shutdown();
      await dir.delete(recursive: true);
    }
  });

  test('removed.list finds a house by its name as well as its id, called '
      'on its own', () async {
    final dir = await Directory.systemTemp.createTemp('omni_removed_house');
    final harness = await AutomationHarness.open(dir, addThings: false);
    try {
      final houses = harness.core.houses;
      await houses.open();
      await houses.add({'name': 'Bangalore'});
      await RemovedThingStore(harness.db).add(
        RemovedThing(
          kind: RemovedKind.room,
          id: 'study',
          name: 'Study',
          house: 'bangalore',
          removedAt: DateTime.now(),
          data: const {},
        ),
      );
      final removed = RemovedThings(
        harness.core,
        (_, _) async => const {'ok': true},
        RemovedParts(
          zones: () async => const {},
          webhook: (_) => null,
          putBackWebhook: (_) async {},
          hasBroker: (_) => false,
          keepBroker: (_) async => null,
          putBackBroker: (_) async {},
          forgetBroker: (_) async {},
          template: (_) => null,
          putBackTemplate: (_) async {},
        ),
      );
      List<Object?> ids(Map<String, Object?> r) => [
        for (final e in r['removed'] as List) (e as Map)['id'],
      ];
      expect(ids(await removed.list({'house': 'bangalore'})), ['study']);
      expect(ids(await removed.list({'house': 'Bangalore'})), ['study']);
      expect(ids(await removed.list({'house': 'home'})), isEmpty);
      await expectLater(
        removed.list({'house': 'Nowhere'}),
        throwsA(isA<ApiError>().having((e) => e.type, 'type', 'not_found')),
      );
      await houses.close();
    } finally {
      await harness.shutdown();
      await dir.delete(recursive: true);
    }
  });

  test('a device set not to alert is never told, and one set to alert is '
      'told after its own minutes while the house is off', () async {
    final dir = await Directory.systemTemp.createTemp('omni_device_alerts');
    final harness = await AutomationHarness.open(dir, addThings: false);
    final seen = <Map<String, Object?>>[];
    final s = harness.core.events.listen(seen.add);
    try {
      final now = DateTime.now();
      for (final (id, name) in [('lamp', 'Wall lamp'), ('bulb', 'Hall bulb')]) {
        await DriftDeviceStore(harness.db).put(
          Device(
            id: id,
            name: name,
            driverId: 'philips_wiz_udp',
            host: '127.0.0.1',
            lastSeen: now.subtract(const Duration(minutes: 5)),
          ),
        );
      }
      final alerts = HouseAlerts(harness.core, HomeFile(dir));
      await alerts.set({'offline': true});
      await alerts.device({'id': 'lamp', 'offline': false});
      await alerts.check(at: now.subtract(const Duration(minutes: 5)));
      await alerts.check(at: now.add(const Duration(minutes: 20)));
      await Future<void>.delayed(Duration.zero);
      List<Object?> titles() => [
        for (final e in seen)
          if (e['event'] == 'flow.announce') e['title'],
      ];
      expect(titles(), ['Hall bulb is not answering']);

      seen.clear();
      final quiet = HouseAlerts(harness.core, HomeFile(dir));
      await quiet.set({'offline': false});
      await quiet.device({'id': 'lamp', 'offline': true, 'minutes': 30});
      await quiet.check(at: now.subtract(const Duration(minutes: 5)));
      await quiet.check(at: now.add(const Duration(minutes: 20)));
      await Future<void>.delayed(Duration.zero);
      expect(titles(), isEmpty, reason: 'it waits its own 30 minutes');
      await quiet.check(at: now.add(const Duration(minutes: 31)));
      await Future<void>.delayed(Duration.zero);
      expect(titles(), ['Wall lamp is not answering']);
    } finally {
      await s.cancel();
      await harness.shutdown();
      await dir.delete(recursive: true);
    }
  });

  test('Recently removed lists every kind, newest first, automations '
      'too', () async {
    await ok('automation.save', {
      'form': 'rule',
      'spec': _evening,
      'trusted': true,
    });
    final rule = await ok('automation.remove', {'id': 'evening_lights'});
    expect(rule['kind'], 'automation');
    expect(rule['undo'], {
      'command': 'automation.unremove',
      'args': {'id': 'evening_lights'},
    });
    await ok('var.set', {'name': 'guests', 'value': 3});
    await ok('var.remove', {'name': 'guests'});
    await ok('room.remove', {'id': 'study'});
    final all = await removedList();
    expect([for (final r in all) r['kind']], ['room', 'value', 'automation']);
    expect(await removedList('value'), hasLength(1));

    await ok('removed.restore', {'kind': 'automation', 'id': 'evening_lights'});
    expect(
      ((await ok('automation.list'))['automations'] as List).cast<Map>().map(
        (a) => a['id'],
      ),
      contains('evening_lights'),
    );
    expect(
      (await fails('removed.restore', {'kind': 'room', 'id': 'nope'}))['type'],
      'not_found',
    );
    expect(
      (await fails('removed.restore', {'kind': 'chair', 'id': 'x'}))['type'],
      'invalid',
    );
  });

  test('a link is kept like any automation', () async {
    await ok('device.add', {'id': 'hall', 'driver': 'test_light'});
    final link = await ok('link.create', {
      'from': 'lamp.power',
      'to': 'hall.power',
      'mode': 'follow',
    });
    final id = '${link['id']}';
    final removed = await ok('link.remove', {'id': id});
    expect(removed['kind'], 'link');
    expect((await removedList()).single['kind'], 'link');
    await undo(removed);
    expect(
      ((await ok('link.list'))['links'] as List).cast<Map>().map(
        (l) => l['id'],
      ),
      contains(id),
    );
  });

  test('a backup carries Recently removed, and a restore that replaces the '
      'home brings it back', () async {
    await ok('room.remove', {'id': 'study'});
    final backup = (await ok('config.export'))['backup'] as Map;
    expect((backup['removed'] as List).single, containsPair('kind', 'room'));

    final other = await Directory.systemTemp.createTemp('omni_removed_to');
    await engine.close();
    engine = await open(other);
    try {
      await ok('var.set', {'name': 'old', 'value': 1});
      await ok('var.remove', {'name': 'old'});
      await ok('config.import', {
        'backup': backup,
        'mode': 'replace',
        'trusted': true,
      });
      final kept = await removedList();
      expect([for (final r in kept) r['kind']], ['room']);
      await ok('removed.restore', {'kind': 'room', 'id': 'study'});
      expect((await device('lamp'))['room'], 'Study');
    } finally {
      await engine.close();
      await other.delete(recursive: true);
      engine = await open(home);
    }
  });

  group('a device\'s own alert choice', () {
    test('is kept, carried in the device list and goes back to the '
        'house', () async {
      final set = await ok('alerts.device', {'id': 'lamp', 'offline': false});
      expect(set['offline'], isFalse);
      expect(set['minutes'], 10);
      expect((await device('lamp'))['alerts'], {'offline': false});
      await ok('alerts.device', {'id': 'lamp', 'minutes': 30});
      expect((await device('lamp'))['alerts'], {
        'offline': false,
        'minutes': 30,
      });
      expect(
        ((await ok('alerts.get'))['devices'] as Map)['lamp'],
        containsPair('minutes', 30),
      );

      await engine.close();
      engine = await open(home);
      expect((await device('lamp'))['alerts'], {
        'offline': false,
        'minutes': 30,
      });

      await ok('alerts.device', {
        'id': 'lamp',
        'offline': null,
        'minutes': null,
      });
      expect((await device('lamp'))['alerts'], isNull);
      expect(
        (await fails('alerts.device', {'id': 'lamp', 'minutes': 0}))['type'],
        'invalid',
      );
      expect(
        (await fails('alerts.device', {'id': 'nope', 'offline': true}))['type'],
        'not_found',
      );
    });

    test('a backup keeps it', () async {
      await ok('alerts.device', {'id': 'lamp', 'offline': true, 'minutes': 5});
      final backup = (await ok('config.export'))['backup'] as Map;
      expect(
        ((backup['home'] as Map)['alerts'] as Map)['devices'],
        containsPair('lamp', {'offline': true, 'minutes': 5}),
      );
    });
  });
}
