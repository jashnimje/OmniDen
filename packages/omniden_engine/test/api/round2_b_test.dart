@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/agent_mqtt.dart';
import 'package:omniden_engine/src/api/hub_phone_session.dart';
import 'package:omniden_engine/src/api/mqtt_brokers.dart';
import 'package:omniden_engine/src/api/removed_things.dart';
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
  ],
};

/// A light shaped as a Home Assistant entity: its power reads the state
/// key `state` and its brightness `brightness`.
const _entity = {
  'schemaVersion': 1,
  'id': 'test_entity',
  'name': 'Test entity',
  'category': 'lighting',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power',
      'command': {'set': 'state', 'value': '{{value}}'},
      'stateJsonPath': r'$.state',
    },
    {
      'id': 'brightness',
      'type': 'level',
      'label': 'Brightness',
      'command': {'set': 'brightness', 'value': '{{value}}'},
      'stateJsonPath': r'$.brightness',
      'params': {
        'value': {'type': 'number', 'min': 0, 'max': 255},
      },
    },
  ],
};

/// The fixes of verification round 2, area B: Recently removed brokers,
/// device.replace on state keys, alert choices after a replace, what an
/// agent may publish and run, and what a phone session may do.
void main() {
  late Directory home;
  late OmniEngine engine;
  late InMemorySecretStore secrets;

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

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_round2_b');
    secrets = InMemorySecretStore();
    engine = await OmniEngine.open(
      home: home,
      secrets: secrets,
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
    await ok('driver.register', {'manifest': _light});
    await ok('device.add', {
      'id': 'lamp',
      'name': 'Desk lamp',
      'driver': 'test_light',
    });
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  group('a removed broker', () {
    Future<void> brokerWithPassword() async {
      await ok('mqtt.broker.save', {
        'name': 'Home broker',
        'host': '127.0.0.1',
      });
      await ok('mqtt.broker.password', {
        'id': 'home_broker',
        'password': 'made-up',
      });
    }

    test('removed as the default, with no id, still has Undo', () async {
      await brokerWithPassword();
      final removed = await ok('mqtt.broker.remove');
      expect(removed['kind'], 'broker', reason: '$removed');
      final undo = removed['undo'] as Map;
      await ok('${undo['command']}', Map.from(undo['args'] as Map));
      final broker =
          ((await ok('mqtt.broker.list'))['brokers'] as List).single as Map;
      expect(broker['id'], 'home_broker');
      expect(broker['isDefault'], isTrue);
      expect(await secrets.read(mqttBrokerSecretKey('home_broker')), 'made-up');
    });

    test('past its 30 days, asked for by Restore, takes its password with '
        'it', () async {
      await brokerWithPassword();
      await ok('mqtt.broker.remove', {'id': 'home_broker'});
      final aside = MqttBrokers.removedSecretKey('home_broker');
      expect(await secrets.read(aside), 'made-up');
      // The row, aged past what is kept, with the engine closed.
      await engine.close();
      final db = OmniDatabase.file(File('${home.path}/omniden.sqlite'));
      final store = RemovedThingStore(db);
      final row = (await store.all(DateTime.now())).single;
      await store.add(
        RemovedThing(
          kind: row.kind,
          id: row.id,
          name: row.name,
          removedAt: DateTime.now().subtract(const Duration(days: 31)),
          data: row.data,
        ),
      );
      await db.close();
      engine = await OmniEngine.open(
        home: home,
        secrets: secrets,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );
      await fails('removed.restore', {
        'kind': 'broker',
        'id': 'home_broker',
      }, 'not_found');
      expect(await secrets.read(aside), isNull);
    });

    test('a backup that replaces Recently removed takes the passwords of the '
        'brokers it drops', () async {
      await brokerWithPassword();
      await ok('mqtt.broker.remove', {'id': 'home_broker'});
      final backup = (await ok('config.export'))['backup'] as Map;
      await ok('config.import', {
        'backup': {...backup, 'removed': const []},
        'mode': 'replace',
      });
      expect(
        await secrets.read(MqttBrokers.removedSecretKey('home_broker')),
        isNull,
      );
    });
  });

  group('device.replace', () {
    setUp(() async {
      await ok('driver.register', {'manifest': _entity});
      for (final (id, name) in [('porch', 'Porch'), ('porch2', 'New porch')]) {
        await ok('device.add', {
          'id': id,
          'name': name,
          'driver': 'test_entity',
        });
      }
      // As the app writes it: the state by its key.
      await ok('automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': {
          'id': 'porch_check',
          'name': 'Porch check',
          'when': [
            {'time': '22:00'},
          ],
          'onlyIf': [
            {'state': 'porch.state', 'value': 'on'},
          ],
          'then': [
            {
              'do': 'porch.brightness',
              'params': {'value': 40},
            },
          ],
        },
      });
    });

    test(
      'takes a rule that reads a state key unlike its capability id',
      () async {
        final r = await ok('device.replace', {'from': 'porch', 'to': 'porch2'});
        expect(r['cannot'], isEmpty, reason: '$r');
        expect(r['automations'], [
          {'id': 'porch_check', 'name': 'Porch check'},
        ]);
        final saved = await ok('automation.get', {'id': 'porch_check'});
        expect(jsonEncode(saved), contains('porch2.state'));
        expect(jsonEncode(saved), isNot(contains('"porch.')));
      },
    );

    test(
      'offers the device for a lost one whose rules read state keys',
      () async {
        await ok('device.remove', {'id': 'porch'});
        final offers = await ok('device.replace.offers', {'id': 'porch2'});
        expect([
          for (final o in offers['offers'] as List) (o as Map)['from'],
        ], contains('porch'));
      },
    );

    test('still says what the new device cannot do', () async {
      final r = await ok('device.replace', {
        'from': 'porch',
        'to': 'lamp',
        'dryRun': true,
      });
      expect(r['automations'], isEmpty);
      expect('${(r['cannot'] as List).single}', contains('cannot'));
    });
  });

  test('a backup that replaces the home keeps only its own alert '
      'choices', () async {
    await ok('alerts.device', {'id': 'lamp', 'offline': true});
    final backup = (await ok('config.export'))['backup'] as Map;
    await ok('device.add', {
      'id': 'hall',
      'name': 'Hall lamp',
      'driver': 'test_light',
    });
    await ok('alerts.device', {'id': 'hall', 'minutes': 30});
    await ok('alerts.device', {'id': 'lamp', 'offline': false});

    await ok('config.import', {'backup': backup, 'mode': 'replace'});
    expect((await ok('alerts.get'))['devices'], {
      'lamp': {'offline': true},
    });
    // Added again under its old id, the device starts with no choice.
    await ok('device.add', {
      'id': 'hall',
      'name': 'Hall lamp',
      'driver': 'test_light',
    });
    expect((await ok('alerts.get'))['devices'], isNot(contains('hall')));

    // A merge keeps what is here.
    await ok('alerts.device', {'id': 'hall', 'minutes': 30});
    await ok('config.import', {'backup': backup});
    expect((await ok('alerts.get'))['devices'], contains('hall'));
  });

  group('an agent that sets the home up', () {
    setUp(() async {
      await ok('agent.access.set', {'access': 'setup'});
      await ok('mqtt.broker.save', {'name': 'Broker', 'host': '127.0.0.1'});
      await ok('device.add', {
        'id': 'fan',
        'name': 'Fan',
        'driver': 'mqtt_switch',
        'host': '127.0.0.1',
        'settings': {
          'commandTopic': 'home/fan/set',
          'stateTopic': 'home/fan/state',
        },
      });
    });

    Future<Map<String, Object?>> publish(String topic) =>
        engine.handle('agent.call', {
          'command': 'mqtt.publish',
          'args': {'topic': topic, 'payload': 'ON'},
        });

    test('publishes only on a topic a device of the house uses', () async {
      final stray = await publish('garage/door/open');
      expect((stray['error'] as Map)['type'], 'needs_user', reason: '$stray');
      expect('${(stray['error'] as Map)['message']}', contains('no device'));
      // The fan's own topic passes the check, whatever the broker says.
      final own = await publish('home/fan/set');
      expect('${own['error']}', isNot(contains('no device')), reason: '$own');
    });

    test('a device of another house does not open its topics', () async {
      final house = await ok('house.add', {'name': 'Cabin'});
      final cabin = '${(house['house'] as Map?)?['id'] ?? house['id']}';
      await ok('device.add', {
        'id': 'heater',
        'name': 'Heater',
        'driver': 'mqtt_switch',
        'host': '127.0.0.1',
        'house': cabin,
        'settings': {'commandTopic': 'cabin/heater/set'},
      });
      final r = await publish('cabin/heater/set');
      expect((r['error'] as Map)['type'], 'needs_user', reason: '$r');
    });

    test('the topics of an MQTT device include its state filters', () {
      expect(agentPublishRefusal('home/fan/state', {'home/+/state'}), isNull);
      expect(agentPublishRefusal('home/fan', {'home/+/state'}), isNotNull);
    });

    test('runs no high-risk automation, by any run command', () {
      expect(agentRunCommands, containsAll(['automation.run', 'flow.run']));
    });
  });

  test('a run of an automation waiting for approval says so', () async {
    await engine.handle('agent.access.set', {'access': 'setup'});
    await ok('driver.register', {
      'manifest': {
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
      },
    });
    await ok('device.add', {
      'id': 'mac',
      'name': 'Mac',
      'driver': 'test_host',
      'host': 'local',
    });
    final saved = await ok('automation.save', {
      'form': 'rule',
      'trusted': false,
      'spec': {
        'id': 'say_hi',
        'name': 'Say hi',
        'when': [
          {'time': '09:00'},
        ],
        'then': [
          {'do': 'mac.say'},
        ],
      },
    });
    expect(saved['approved'], isFalse, reason: '$saved');
    for (final command in ['flow.run', 'automation.run']) {
      final error = await fails(command, {'id': 'say_hi'}, 'needs_user');
      expect(error['message'], contains('waits for your approval'));
    }
  });

  group('"for at least"', () {
    Future<void> set(String id, String capability, Object value) =>
        ok('device.invoke', {
          'id': id,
          'capability': capability,
          'params': {'value': value},
        });

    setUp(() async {
      await ok('driver.register', {'manifest': _entity});
      await ok('device.add', {
        'id': 'dimmer',
        'name': 'Dimmer',
        'driver': 'test_entity',
      });
      await ok('automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': {
          'id': 'bright_long',
          'name': 'Bright for a while',
          'when': ['manual'],
          'onlyIf': [
            {'state': 'dimmer.brightness', 'op': '>', 'value': 25, 'for': 1200},
          ],
          'then': [
            {
              'do': 'lamp.power',
              'params': {'value': true},
            },
          ],
        },
      });
    });

    Future<Object?> lampPower() async =>
        (((await ok('device.get', {'id': 'lamp'}))['device'] as Map)['state']
            as Map)['power'];

    test('counts back past the values it keeps, for a value that changes '
        'often', () async {
      await set('dimmer', 'brightness', 26);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      for (var v = 27; v < 27 + FlowEngine.keptChanges + 8; v++) {
        await set('dimmer', 'brightness', v);
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await ok('automation.run', {'id': 'bright_long'});
      expect(await lampPower(), isTrue);
    });

    test('a value read back at start counts on through the next change that '
        'passes', () async {
      await set('dimmer', 'brightness', 60);
      await engine.close();
      engine = await OmniEngine.open(
        home: home,
        secrets: secrets,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await set('dimmer', 'brightness', 70);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await ok('automation.run', {'id': 'bright_long'});
      expect(await lampPower(), isTrue);
    });

    test(
      'a device added again under its old id starts counting anew',
      () async {
        await set('dimmer', 'brightness', 60);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        await ok('device.remove', {'id': 'dimmer'});
        await ok('device.add', {
          'id': 'dimmer',
          'name': 'Dimmer',
          'driver': 'test_entity',
        });
        await set('dimmer', 'brightness', 60);
        await ok('automation.enable', {'id': 'bright_long', 'enabled': true});
        await ok('automation.run', {'id': 'bright_long'});
        expect(await lampPower(), isNot(isTrue));
      },
    );

    test('a span of values holds only when every value in it does', () {
      final span = ValueSpan.merge(ValueSpan.merge(26, 40), 31);
      expect(span.holds('>', 25), isTrue);
      expect(span.holds('>', 30), isFalse);
      expect(span.holds('<=', 40), isTrue);
      // 30 may have been one of the values between 26 and 40.
      expect(span.holds('!=', 30), isFalse);
      expect(span.holds('!=', 50), isTrue);
      final words = ValueSpan.merge('on', 'on');
      expect(words.holds('==', 'on'), isTrue);
      expect(ValueSpan.merge(words, 'off').holds('==', 'on'), isFalse);
      var many = ValueSpan.merge('a', 'b');
      for (final w in 'cdefghijk'.split('')) {
        many = ValueSpan.merge(many, w);
      }
      expect(many.lost, isTrue);
      expect(many.holds('!=', 'z'), isFalse);
    });
  });

  group('scene Undo', () {
    setUp(() async {
      await ok('driver.register', {
        'manifest': {
          'schemaVersion': 1,
          'id': 'test_plug',
          'name': 'Test plug',
          'category': 'power',
          'transport': {'type': 'virtual'},
          'capabilities': [
            {
              'id': 'power',
              'type': 'toggle',
              'label': 'Power',
              'command': {'set': 'power', 'value': '{{value}}'},
              'stateJsonPath': r'$.power',
            },
            // Stands in for the meter: what it sets is the reading.
            {
              'id': 'report',
              'type': 'text_command',
              'label': 'Report',
              'command': {'set': 'watts', 'value': '{{value}}'},
              'stateJsonPath': r'$.watts',
              'params': {
                'value': {'type': 'number'},
              },
            },
          ],
        },
      });
      await ok('device.add', {
        'id': 'kettle',
        'name': 'Kettle',
        'driver': 'test_plug',
      });
      await ok('device.invoke', {
        'id': 'kettle',
        'capability': 'power',
        'params': {'value': false},
      });
    });

    Future<Map<String, Object?>> kettle() async => Map.from(
      ((await ok('device.get', {'id': 'kettle'}))['device'] as Map)['state']
          as Map,
    );

    Future<void> report(int watts) => ok('device.invoke', {
      'id': 'kettle',
      'capability': 'report',
      'params': {'value': watts},
    });

    test('puts a plug back though its reading moved on since', () async {
      await ok('scene.save', {
        'id': 'tea',
        'name': 'Tea',
        'trusted': true,
        'actions': [
          {
            'do': 'kettle.power',
            'params': {'value': true},
          },
          {
            'do': 'kettle.report',
            'params': {'value': 2000},
          },
        ],
      });
      expect((await ok('scene.run', {'id': 'tea'}))['canUndo'], isTrue);
      expect((await kettle())['watts'], 2000);
      await report(1990);
      final undone = await ok('scene.undo', {'id': 'tea'});
      expect(undone['skipped'], isEmpty, reason: '$undone');
      expect((await kettle())['power'], isFalse);
    });

    test('an edited scene drops the Undo of the one before', () async {
      Future<void> save(List<Map<String, Object?>> actions) => ok(
        'scene.save',
        {'id': 'tea', 'name': 'Tea', 'trusted': true, 'actions': actions},
      );
      await save([
        {
          'do': 'kettle.power',
          'params': {'value': true},
        },
      ]);
      expect((await ok('scene.run', {'id': 'tea'}))['canUndo'], isTrue);
      await ok('device.invoke', {
        'id': 'lamp',
        'capability': 'power',
        'params': {'value': true},
      });
      await save([
        {
          'do': 'lamp.power',
          'params': {'value': true},
        },
      ]);
      expect((await ok('scene.run', {'id': 'tea'}))['canUndo'], isFalse);
      expect((await ok('scene.undo', {'id': 'tea'}))['restored'], isEmpty);
      expect((await kettle())['power'], isTrue);
    });

    test('Undo after the scene was edited puts nothing back', () async {
      for (final value in [true, false]) {
        await ok('scene.save', {
          'id': 'tea',
          'name': 'Tea',
          'trusted': true,
          'actions': [
            {
              'do': 'kettle.power',
              'params': {'value': value},
            },
          ],
        });
        if (value) await ok('scene.run', {'id': 'tea'});
      }
      await fails('scene.undo', {'id': 'tea'}, 'not_found');
      expect((await kettle())['power'], isTrue);
    });

    test('scenes run at once each keep their Undo', () async {
      final ids = [for (var i = 0; i < 6; i++) 'l$i'];
      for (final id in ids) {
        await ok('device.add', {'id': id, 'name': id, 'driver': 'test_light'});
        await ok('device.invoke', {
          'id': id,
          'capability': 'power',
          'params': {'value': false},
        });
        await ok('scene.save', {
          'id': 's_$id',
          'name': 'Scene $id',
          'trusted': true,
          'actions': [
            {
              'do': '$id.power',
              'params': {'value': true},
            },
          ],
        });
      }
      await Future.wait([
        for (final id in ids) ok('scene.run', {'id': 's_$id'}),
      ]);
      final kept = jsonDecode(
        File('${home.path}/scene_undo.json').readAsStringSync(),
      ) as Map;
      expect(kept.keys.toSet(), {for (final id in ids) 's_$id'});
    });
  });

  test('ideas after adding a sensor, and each saves as offered', () async {
    for (final (id, cap) in [('pir', 'motion'), ('front', 'contact')]) {
      await ok('driver.register', {
        'manifest': {
          'schemaVersion': 1,
          'id': 'test_$cap',
          'name': 'Test $cap',
          'category': 'sensor',
          'transport': {'type': 'virtual'},
          'capabilities': [
            {
              'id': cap,
              'type': 'sensor',
              'label': cap,
              'stateJsonPath': '\$.$cap',
            },
          ],
        },
      });
      await ok('device.add', {'id': id, 'name': id, 'driver': 'test_$cap'});
    }
    Future<List<Map<Object?, Object?>>> ideas(String id) async => [
      for (final i
          in (await ok('automation.ideas', {'device': id}))['ideas'] as List)
        i as Map,
    ];
    final seen = await ideas('pir');
    expect(
      [for (final i in seen) i['name']],
      [
        'Desk lamp on when pir sees someone',
        'Tell me when pir sees someone while everyone is out',
      ],
    );
    final opened = await ideas('front');
    expect(
      [for (final i in opened) i['name']],
      ['Tell me when front opens', 'Tell me when front stays open'],
    );
    for (final i in [...seen, ...opened]) {
      await ok('automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': Map<String, Object?>.from(i['spec'] as Map),
      });
    }
  });

  group('a phone session', () {
    late LocalServer server;

    setUp(() async {
      for (final (id, driver, settings) in [
        ('asha', 'person', const <String, Object?>{}),
        ('asha_phone', 'phone', const {'person': 'asha'}),
        ('ravi_phone', 'phone', const <String, Object?>{}),
      ]) {
        await ok('device.add', {
          'id': id,
          'driver': driver,
          'settings': settings,
        });
      }
      server = await LocalServer.start(engine, home: home);
    });

    tearDown(() => server.close());

    PhoneGate gate() => PhoneGate(
      const PhoneSession('asha_phone', person: 'asha'),
      engine.handle,
    );

    test('cannot remove another phone, and can remove the rest', () async {
      final other = await gate().admit('device.remove', {'id': 'ravi_phone'});
      expect(other.refusal, contains('another phone'));
      for (final id in ['asha_phone', 'lamp', 'gone']) {
        final r = await gate().admit('device.remove', {'id': id});
        expect(r.refusal, isNull, reason: id);
      }
    });

    /// A raw phone session on the phone socket, as attach opens it.
    Future<(Socket, Stream<String>)> session(String phone) async {
      final raw = await Socket.connect(
        InternetAddress(server.phonePath, type: InternetAddressType.unix),
        0,
      );
      raw.add(
        utf8.encode(
          '${jsonEncode({phoneSessionKey: phoneSessionValue, 'phone': phone})}\n',
        ),
      );
      final lines = raw
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .asBroadcastStream();
      return (raw, lines);
    }

    test('of a revoked phone closes at once, and only that phone\'s', () async {
      final (asha, ashaLines) = await session('asha_phone');
      final (ravi, raviLines) = await session('ravi_phone');
      for (final (s, lines, id) in [
        (asha, ashaLines, 1),
        (ravi, raviLines, 2),
      ]) {
        s.add(
          utf8.encode('${jsonEncode({'id': id, 'command': 'device.list'})}\n'),
        );
        expect(await lines.first, contains('"ok":true'));
      }
      final ashaDone = ashaLines.drain<void>();
      final dropped = await ok('hub.phone.drop', {'phone': 'asha_phone'});
      expect(dropped['dropped'], 1);
      await ashaDone.timeout(const Duration(seconds: 2));
      expect(
        [
          for (final c in (await ok('hub.clients'))['clients'] as List)
            (c as Map)['phone'],
        ],
        ['ravi_phone'],
      );
      ravi.add(
        utf8.encode('${jsonEncode({'id': 3, 'command': 'device.list'})}\n'),
      );
      expect(await raviLines.first, contains('"ok":true'));
      asha.destroy();
      ravi.destroy();
    });

    test('omni hub revoke closes the session the phone has open', () async {
      final user = await Directory.systemTemp.createTemp('omni_round2_rv');
      addTearDown(() => user.delete(recursive: true));
      final env = HubEnvironment(userHome: user.path, environment: const {});
      await Directory(env.sshDir).create(recursive: true);
      File(env.authorizedKeys).writeAsStringSync(
        'restrict,command="/usr/local/bin/omni hub attach --phone asha_phone" '
        'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGb1Zr8bRp2mN6xIu9cQe1kFzT0aUxV2Y'
        'w3r4s5t6u7v omniden-asha_phone\n',
      );
      final (asha, lines) = await session('asha_phone');
      asha.add(
        utf8.encode('${jsonEncode({'id': 1, 'command': 'device.list'})}\n'),
      );
      expect(await lines.first, contains('"ok":true'));
      final done = lines.drain<void>();
      final out = StringBuffer();
      final code = await runOmni(
        ['hub', 'revoke', 'asha_phone'],
        runner: OmniCommandRunner(
          out: out,
          input: const Stream.empty(),
          socketPath: server.path,
          hubEnvironment: env,
          engineFactory: (h, {tap}) => throw StateError('opened the engine'),
        ),
        err: StringBuffer(),
      );
      expect(code, 0, reason: '$out');
      expect(jsonDecode('$out')['sessionsClosed'], 1);
      expect(File(env.authorizedKeys).readAsStringSync().trim(), isEmpty);
      await done.timeout(const Duration(seconds: 2));
      asha.destroy();
    });

    test('hub.phone.drop is for the hub computer only', () async {
      expect(phoneCommandRefusal('hub.phone.drop'), isNotNull);
      expect(
        agentRefusal('hub.phone.drop', const {}, AgentAccess.setup),
        contains('for the user only'),
      );
    });
  });

  group('a phone key an older omni wrote', () {
    late Directory user;
    late HubEnvironment env;

    setUp(() async {
      user = await Directory.systemTemp.createTemp('omni_round2_keys');
      env = HubEnvironment(userHome: user.path, environment: const {});
    });

    tearDown(() => user.delete(recursive: true));

    const key =
        'AAAAC3NzaC1lZDI1NTE5AAAAIGb1Zr8bRp2mN6xIu9cQe1kFzT0aUxV2Yw3r4s5t6u7v';
    String old(String name, {String? homeArg}) =>
        'restrict,command="/usr/local/bin/omni${homeArg == null ? '' : ' --home $homeArg'} '
        'hub attach" ssh-ed25519 $key omniden-$name';

    test(
      'gets its phone name when the hub starts, and its phone thing',
      () async {
        await Directory(env.sshDir).create(recursive: true);
        File(env.authorizedKeys).writeAsStringSync(
          '${old('kim_phone')}\n'
          '${old('other_home', homeArg: '/elsewhere')}\n'
          'ssh-ed25519 $key someone@laptop\n',
        );
        final upgraded = await upgradeOldPhoneLines(
          env,
          InProcessConnection(engine),
        );
        expect(upgraded, ['kim_phone']);
        final lines = File(env.authorizedKeys).readAsLinesSync();
        expect(lines[0], contains('hub attach --phone kim_phone"'));
        expect(PhoneKeyLine.parse(lines[0])!.phoneSession, isTrue);
        // Another hub's line, and a line that is not a phone's, stay.
        expect(lines[1], old('other_home', homeArg: '/elsewhere'));
        expect(lines[2], 'ssh-ed25519 $key someone@laptop');
        final thing = await ok('device.get', {'id': 'kim_phone'});
        expect((thing['device'] as Map)['driver'], 'phone');
        // Nothing left to change the next time.
        expect(
          await upgradeOldPhoneLines(env, InProcessConnection(engine)),
          [],
        );
      },
    );

    test(
      'is left alone when its name is a thing that is not a phone',
      () async {
        await Directory(env.sshDir).create(recursive: true);
        File(env.authorizedKeys).writeAsStringSync('${old('lamp')}\n');
        expect(
          await upgradeOldPhoneLines(env, InProcessConnection(engine)),
          [],
        );
        expect(File(env.authorizedKeys).readAsLinesSync().single, old('lamp'));
      },
    );

    test('is refused over SSH with or without a command', () {
      expect(sshKeySession(const {'SSH_ORIGINAL_COMMAND': 'x'}), isTrue);
      expect(
        sshKeySession(const {'SSH_CONNECTION': '10.0.0.2 5 10.0.0.1 22'}),
        isTrue,
      );
      // The hub computer's user in an SSH shell of their own, and at the
      // computer itself.
      expect(
        sshKeySession(const {
          'SSH_CONNECTION': '10.0.0.2 5 10.0.0.1 22',
          'SSH_TTY': '/dev/ttys001',
        }),
        isFalse,
      );
      expect(sshKeySession(const {}), isFalse);
    });

    test('attach without --phone in a key session with no command is '
        'refused', () async {
      final err = StringBuffer();
      final code = await runOmni(
        ['hub', 'attach'],
        runner: OmniCommandRunner(
          out: StringBuffer(),
          input: const Stream.empty(),
          socketPath: '${home.path}/omni.sock',
          hubEnvironment: HubEnvironment(
            environment: const {'SSH_CONNECTION': '10.0.0.2 5 10.0.0.1 22'},
          ),
          engineFactory: (h, {tap}) => throw StateError('opened the engine'),
        ),
        err: err,
      );
      expect(code, 77);
      expect('$err', contains('older omni'));
    });
  });
}
