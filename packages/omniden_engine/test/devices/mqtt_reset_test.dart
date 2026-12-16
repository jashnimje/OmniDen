import 'dart:async';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../support/resetting_broker.dart';
import 'fake_mdns.dart';

/// A broker that resets the connection in the middle of CONNECT, SUBSCRIBE
/// or PUBLISH. The MQTT client raises the socket's error outside any
/// future the engine awaits, so the channel must keep it inside: the call
/// fails in plain words, nothing escapes, and the next call tries again.
void main() {
  final manifest = DriverRegistry.withBuiltIns()['mqtt_switch']!;
  late MqttChannel channel;
  late ResettingBroker broker;

  Device lamp(int port) => Device(
    id: 'lamp',
    name: 'Lamp',
    driverId: 'mqtt_switch',
    host: '127.0.0.1',
    port: port,
    settings: const {'commandTopic': 'lamp/set', 'stateTopic': 'lamp/state'},
  );

  Future<ChannelReply> power(Device device) => channel.send(
    ChannelRequest(
      device: device,
      manifest: manifest,
      command: manifest.capability('power')!.command,
      context: TemplateContext(
        params: const {'value': 'ON'},
        device: device.settings,
      ),
    ),
  );

  /// Runs [body] in a zone that keeps every error nobody handled, so a
  /// test sees what would have reached the engine's top level.
  Future<List<Object>> escaped(Future<void> Function() body) async {
    final loose = <Object>[];
    final done = Completer<void>();
    runZonedGuarded(() async {
      try {
        await body();
      } finally {
        // Errors raised a moment after the call returned count too.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        done.complete();
      }
    }, (e, _) => loose.add(e));
    await done.future;
    return loose;
  }

  group('a device on a broker', () {
    setUp(() => channel = MqttChannel(InMemorySecretStore()));

    tearDown(() async {
      await channel.close();
      await broker.close();
    });

    test('a reset during CONNECT is a plain failure, and the next call '
        'tries again', () async {
      broker = await ResettingBroker.start(ResetOn.connect);
      final device = lamp(broker.port);
      Object? failure;
      final loose = await escaped(() async {
        try {
          await power(device);
        } on Object catch (e) {
          failure = e;
        }
      });
      expect(loose, isEmpty, reason: 'nothing escapes the channel');
      expect(broker.resets, 1);
      expect(failure, isA<TransportTimeoutException>());
      expect(
        '$failure',
        allOf(
          contains('did not accept a connection: it cut the connection off'),
          isNot(contains('errno')),
          isNot(contains('SocketException')),
        ),
      );

      // A retry connects afresh rather than reusing the broken attempt.
      broker.on = ResetOn.subscribe;
      final again = await escaped(() async {
        final reply = await power(device);
        expect(reply.json, {'published': 'lamp/set'});
      });
      expect(again, isEmpty);
    });

    test('a reset during SUBSCRIBE leaves nothing loose', () async {
      broker = await ResettingBroker.start(ResetOn.subscribe);
      final device = lamp(broker.port);
      final loose = await escaped(() async {
        try {
          await channel.watch(device, manifest);
        } on TransportTimeoutException {
          // The broker went away: the watch starts once it is back.
        }
      });
      expect(loose, isEmpty);
      expect(broker.resets, greaterThanOrEqualTo(1));
    });

    test('a reset during PUBLISH leaves nothing loose', () async {
      broker = await ResettingBroker.start(ResetOn.publish);
      final device = lamp(broker.port);
      final loose = await escaped(() async {
        try {
          await power(device);
        } on TransportTimeoutException {
          // Dropped before the broker took it: the caller sees a failure.
        }
        // Publishing again on the dropped connection is refused in words.
        try {
          await power(device);
        } on TransportTimeoutException {
          // As above.
        }
      });
      expect(loose, isEmpty);
      expect(broker.resets, greaterThanOrEqualTo(1));
    });
  });

  group('the home\'s brokers', () {
    late Directory home;
    late OmniEngine engine;

    setUp(() async {
      home = await Directory.systemTemp.createTemp('omni_mqtt_reset');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );
    });

    tearDown(() async {
      await engine.close();
      await broker.close();
      await home.delete(recursive: true);
    });

    Future<Map<String, Object?>> handle(String c, Map<String, Object?> a) =>
        engine.handle(c, a);

    Future<void> save() async {
      final r = await handle('mqtt.broker.save', {
        'name': 'Home broker',
        'host': '127.0.0.1',
        'port': broker.port,
      });
      expect(r['ok'], isTrue, reason: '$r');
    }

    test(
      'a reset during CONNECT says it in words, and the next try connects',
      () async {
        broker = await ResettingBroker.start(ResetOn.connect);
        await save();
        Map<String, Object?>? reply;
        final loose = await escaped(() async {
          reply = await handle('mqtt.browse.start', {});
        });
        expect(loose, isEmpty);
        expect(broker.resets, greaterThanOrEqualTo(1));
        expect(reply?['connected'], isFalse, reason: '$reply');
        expect(
          '${reply?['problem']}',
          allOf(contains('did not answer'), isNot(contains('errno'))),
        );

        // The failed attempt is forgotten, so the next one connects afresh.
        broker.on = ResetOn.publish;
        final again = await escaped(() async {
          reply = await handle('mqtt.browse.start', {});
        });
        expect(again, isEmpty);
        expect(reply?['connected'], isTrue, reason: '$reply');
      },
    );

    test('a reset during SUBSCRIBE or PUBLISH leaves nothing loose', () async {
      broker = await ResettingBroker.start(ResetOn.subscribe);
      await save();
      final subscribing = await escaped(() async {
        await handle('mqtt.browse.start', {});
      });
      expect(subscribing, isEmpty);
      expect(broker.resets, greaterThanOrEqualTo(1));

      await handle('mqtt.browse.stop', {});
      broker.on = ResetOn.publish;
      final publishing = await escaped(() async {
        for (var i = 0; i < 2; i++) {
          await handle('mqtt.publish', {'topic': 'lamp/set', 'payload': 'ON'});
        }
      });
      expect(publishing, isEmpty);
    });
  });
}
