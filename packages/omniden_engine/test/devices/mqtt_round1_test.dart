import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../support/mini_broker.dart';

/// The MQTT channel's error and reconnect paths against a broker on
/// loopback: a broker that is not there, one that drops every client, a
/// command with no topic, and the packet tap in both directions.
void main() {
  final manifest = DriverRegistry.withBuiltIns()['mqtt_switch']!;
  late InMemorySecretStore secrets;
  late PacketTap tap;
  late MqttChannel channel;
  final brokers = <MiniBroker>[];

  Device lamp(String id, int port, {String? username = 'omni'}) => Device(
    id: id,
    name: id,
    driverId: 'mqtt_switch',
    host: '127.0.0.1',
    port: port,
    settings: {
      'commandTopic': 'lamp/set',
      'stateTopic': 'lamp/state',
      'username': ?username,
    },
  );

  Future<MiniBroker> broker({bool down = false}) async {
    final b = await MiniBroker.start(
      username: 'omni',
      password: 'pw',
      down: down,
    );
    brokers.add(b);
    return b;
  }

  Future<ChannelReply> power(Device device, bool on) => channel.send(
    ChannelRequest(
      device: device,
      manifest: manifest,
      command: manifest.capability('power')!.command,
      context: TemplateContext(
        params: {'value': on ? 'ON' : 'OFF'},
        device: device.settings,
      ),
    ),
  );

  Future<int> freePort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    return port;
  }

  setUp(() async {
    secrets = InMemorySecretStore();
    await secrets.write(deviceSecretKey('lamp', 'password'), 'pw');
    tap = PacketTap();
    channel = MqttChannel(secrets, tap: tap);
  });

  tearDown(() async {
    await channel.close();
    for (final b in brokers) {
      await b.close();
    }
    brokers.clear();
  });

  test('a command to a broker that is not there fails quickly as a '
      'timeout, and the next command after it is up gets through', () async {
    final b = await broker(down: true);
    final device = lamp('lamp', b.port);
    final started = DateTime.now();
    await expectLater(
      power(device, true),
      throwsA(
        isA<TransportTimeoutException>().having(
          (e) => e.message,
          'message',
          contains('did not accept a connection'),
        ),
      ),
    );
    expect(
      DateTime.now().difference(started),
      lessThan(const Duration(seconds: 10)),
      reason: 'a refused connection is not a hang',
    );

    b.up();
    final published = b.published.first;
    await power(device, true);
    expect(await published.timeout(const Duration(seconds: 5)), (
      'lamp/set',
      'ON',
    ));
  });

  test('a user the broker does not know is refused in words, naming no '
      'password', () async {
    final b = await broker();
    final device = lamp('lamp', b.port, username: 'stranger');
    await expectLater(
      power(device, true),
      throwsA(
        isA<CommandFailedException>()
            .having((e) => e.message, 'message', contains('stranger'))
            .having((e) => e.message, 'message', isNot(contains('pw'))),
      ),
    );
  });

  test('a command that renders with no topic is refused before '
      'connecting', () async {
    final port = await freePort();
    await expectLater(
      channel.send(
        ChannelRequest(
          device: lamp('lamp', port),
          manifest: manifest,
          command: const {'payload': 'ON'},
          context: TemplateContext(),
        ),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(tap.recent, isEmpty);
  });

  test('the packet tap holds what was published and what came back', () async {
    final b = await broker();
    final device = lamp('lamp', b.port);
    await channel.watch(device, manifest);
    final state = channel.events.first;
    await power(device, true);
    b.inject('lamp/state', 'ON', retain: true);
    await state.timeout(const Duration(seconds: 5));

    final out = tap.recent.where(
      (p) => p.direction == PacketDirection.outgoing,
    );
    final into = tap.recent.where(
      (p) => p.direction == PacketDirection.incoming,
    );
    expect(out.map((p) => utf8.decode(p.bytes)), contains('ON'));
    expect(out.first.remote, contains('lamp/set'));
    expect(into.single.remote, contains('lamp/state'));
    expect(utf8.decode(into.single.bytes), 'ON');
    expect(tap.recent.every((p) => p.transport == 'mqtt'), isTrue);
  });

  test('a broker that comes back on the same port gets the watch again, '
      'so live state resumes with no command', () async {
    final b = await broker();
    final device = lamp('lamp', b.port);
    await channel.watch(device, manifest);
    final seen = <Object?>[];
    channel.events.listen((m) => seen.add(m.state['state']));
    b.inject('lamp/state', 'ON', retain: true);
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (seen.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(seen, ['ON']);

    // Stopped and started again on its port, with nothing retained.
    b
      ..down()
      ..up();
    // Retained, so it reaches the client once it reconnects on its own and
    // subscribes again.
    b.inject('lamp/state', 'OFF', retain: true);
    final until = DateTime.now().add(const Duration(seconds: 20));
    while (seen.length < 2 && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(seen, containsAllInOrder(['ON', 'OFF']));
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('resetBroker on a broker that never connected is harmless', () async {
    final b = await broker(down: true);
    final device = lamp('lamp', b.port);
    await expectLater(
      channel.watch(device, manifest),
      throwsA(isA<TransportTimeoutException>()),
    );
    await channel.resetBroker(device, manifest);
    b.up();
    final published = b.published.first;
    await power(device, false);
    expect(await published.timeout(const Duration(seconds: 5)), (
      'lamp/set',
      'OFF',
    ));
  });
}
