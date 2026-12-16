import 'dart:async';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../support/mini_broker.dart';

/// The MQTT channel on its own, against brokers the test starts and stops.
void main() {
  final manifest = DriverRegistry.withBuiltIns()['mqtt_switch']!;
  late InMemorySecretStore secrets;
  late MqttChannel channel;
  final brokers = <MiniBroker>[];

  Device lamp(String id, int port) => Device(
    id: id,
    name: id,
    driverId: 'mqtt_switch',
    host: '127.0.0.1',
    port: port,
    settings: const {
      'commandTopic': 'lamp/set',
      'stateTopic': 'lamp/state',
      'username': 'omni',
    },
  );

  Future<MiniBroker> broker({bool down = false, String password = 'pw'}) async {
    final b = await MiniBroker.start(
      username: 'omni',
      password: password,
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

  setUp(() async {
    secrets = InMemorySecretStore();
    channel = MqttChannel(secrets);
  });

  tearDown(() async {
    await channel.close();
    for (final b in brokers) {
      await b.close();
    }
    brokers.clear();
  });

  test('a watch made while the broker is down starts once it is up', () async {
    final b = await broker(down: true);
    final device = lamp('lamp', b.port);
    await secrets.write(deviceSecretKey('lamp', 'password'), 'pw');
    await expectLater(
      channel.watch(device, manifest),
      throwsA(isA<TransportTimeoutException>()),
    );

    b.up();
    final state = channel.events.first;
    await power(device, true);
    b.inject('lamp/state', 'ON', retain: true);
    final message = await state.timeout(const Duration(seconds: 5));
    expect(message.deviceId, 'lamp');
    expect(message.state, {'state': 'ON'});
  });

  test('the same topic on two brokers reaches only its own device', () async {
    final first = await broker();
    final second = await broker();
    final a = lamp('a', first.port);
    final b = lamp('b', second.port);
    for (final id in ['a', 'b']) {
      await secrets.write(deviceSecretKey(id, 'password'), 'pw');
    }
    await channel.watch(a, manifest);
    await channel.watch(b, manifest);
    final seen = <String>[];
    channel.events.listen((m) => seen.add('${m.deviceId} ${m.state['state']}'));

    first.inject('lamp/state', 'ON', retain: true);
    second.inject('lamp/state', 'OFF', retain: true);
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (seen.length < 2 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(seen..sort(), ['a ON', 'b OFF']);
  });

  test('resetBroker reconnects with the password set since', () async {
    final b = await broker(password: 'one');
    final device = lamp('lamp', b.port);
    await secrets.write(deviceSecretKey('lamp', 'password'), 'one');
    final first = b.published.first;
    await power(device, true);
    expect(await first.timeout(const Duration(seconds: 5)), ('lamp/set', 'ON'));

    b
      ..down()
      ..up(password: 'two');
    await secrets.write(deviceSecretKey('lamp', 'password'), 'two');
    await channel.resetBroker(device, manifest);
    final second = b.published.first;
    await power(device, false);
    expect(await second.timeout(const Duration(seconds: 5)), (
      'lamp/set',
      'OFF',
    ));
  });
}
