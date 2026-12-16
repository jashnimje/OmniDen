import 'dart:async';
import 'dart:convert';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../../support/mini_broker.dart';
import 'driver_samples.dart';

/// Every built-in MQTT driver through the real [MqttChannel] and a broker on
/// loopback, wired to [DeviceService.applyPush] the way the engine wires
/// it: each command is published on the topic its settings name, each
/// state topic the driver watches turns into state, the refresh is asked
/// for on watch, and a payload that is not the device's state is dropped.
/// The broker's own failures (not there, refusing the user, dropping
/// clients) are in mqtt_round1_test.dart and mqtt_test.dart.
void main() {
  final registry = DriverRegistry.withBuiltIns();
  final mqtt = [
    for (final d in registry.all)
      if (d.transport.type == TransportType.mqtt) d,
  ];
  const renderer = TemplateRenderer();
  late MiniBroker broker;
  late InMemorySecretStore secrets;
  late InMemoryDeviceStore store;
  late MqttChannel channel;
  late DeviceService service;
  late List<(String, String)> published;
  late StreamSubscription<void> pushes;
  late List<MqttStateMessage> events;

  setUp(() async {
    broker = await MiniBroker.start(username: 'omni', password: 'broker-pw');
    published = [];
    broker.published.listen(published.add);
    secrets = InMemorySecretStore();
    store = InMemoryDeviceStore();
    channel = MqttChannel(secrets);
    service = DeviceService(
      registry: registry,
      store: store,
      channels: {TransportType.mqtt: channel},
    );
    events = [];
    channel.events.listen(events.add);
    pushes = channel.events.listen(
      (e) => service.applyPush(e.deviceId, e.state),
    );
  });

  tearDown(() async {
    await pushes.cancel();
    await channel.close();
    await service.close();
    await broker.close();
  });

  Future<void> until(FutureOr<bool> Function() done, String what) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!await done()) {
      if (DateTime.now().isAfter(deadline)) fail('timed out waiting for $what');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('there are 4 MQTT drivers', () {
    expect(mqtt.map((d) => d.id), hasLength(4));
  });

  for (final driver in mqtt) {
    group(driver.id, () {
      late Device device;
      final push = driver.statePush!;
      final topics = [
        for (final t in push['topics'] as List) Map<String, Object?>.from(t),
      ];
      final refresh = push['refresh'] as Map?;

      setUp(() async {
        await secrets.write(deviceSecretKey('it', 'password'), 'broker-pw');
        device = Device(
          id: 'it',
          name: 'It',
          driverId: driver.id,
          host: '127.0.0.1',
          port: broker.port,
          settings: {...sampleSettings(driver), 'username': 'omni'},
        );
        await store.put(device);
      });

      String topicOf(Map<String, Object?> t) => renderer.renderText(
        t['topic'] as String,
        TemplateContext(device: device.settings),
      );

      // Watches the device and waits until its broker delivers to it, so
      // nothing the test publishes next is lost to the SUBSCRIBE race.
      Future<void> watched() async {
        await channel.watch(device, driver);
        final first = topics.first;
        final primer = first['key'] == null
            ? jsonEncode({'primer': 1})
            : 'primer';
        var tick = 0;
        await until(() {
          if (events.any((e) => e.deviceId == 'it')) return true;
          if (tick++ % 10 == 0) broker.inject(topicOf(first), primer);
          return false;
        }, 'the watch on ${topicOf(first)}');
      }

      for (final c in driver.capabilities.where((c) => c.type.hasCommand)) {
        test('${c.id} is published on its topic with its payload', () async {
          final params = sampleParams(c);
          final validated = c.validateParams(params);
          final expected = renderer.render(
            c.command,
            TemplateContext(
              params: {...validated, 'value': ?c.toDevice(validated['value'])},
              device: device.settings,
            ),
          ) as Map;
          await service.invoke('it', c.id, params);
          await until(
            () => published.any((m) => m.$1 == expected['topic']),
            '${c.id} on ${expected['topic']}',
          );
          final (topic, payload) = published.firstWhere(
            (m) => m.$1 == expected['topic'],
          );
          expect(topic, isNot(contains('{{')));
          final want = expected['payload'];
          expect(
            want is Map || want is List ? jsonDecode(payload) : payload,
            want is Map || want is List ? want : '${want ?? ''}',
          );
        });
      }

      test('every watched topic turns into state', () async {
        await watched();
        for (final t in topics) {
          final topic = renderer.renderText(
            t['topic'] as String,
            TemplateContext(device: device.settings),
          );
          final key = t['key'] as String?;
          final (payload, expected) = _payloadFor(driver, key);
          broker.inject(topic, payload);
          await until(() async {
            final state = (await store.get('it'))?.state ?? const {};
            return expected.entries.every((e) => state[e.key] == e.value);
          }, 'state from $topic');
        }
      });

      if (refresh != null) {
        test('a watch asks the device for its state once', () async {
          await channel.watch(device, driver);
          final topic = renderer.renderText(
            refresh['topic'] as String,
            TemplateContext(device: device.settings),
          );
          await until(
            () => published.any((m) => m.$1 == topic),
            'the refresh on $topic',
          );
          expect(published.where((m) => m.$1 == topic), hasLength(1));
        });
      }

      final keyless = topics.where((t) => t['key'] == null).firstOrNull;
      if (keyless != null) {
        test(
          'a payload that is not a JSON object leaves state alone',
          () async {
            await service.mergeState('it', {'kept': 1});
            await watched();
            final topic = renderer.renderText(
              keyless['topic'] as String,
              TemplateContext(device: device.settings),
            );
            broker.inject(topic, 'not json {');
            broker.inject(topic, '[1, 2]');
            final (good, expected) = _payloadFor(driver, null);
            broker.inject(topic, good);
            await until(() async {
              final state = (await store.get('it'))?.state ?? const {};
              return expected.entries.every((e) => state[e.key] == e.value);
            }, 'the good payload after the bad ones');
            expect((await store.get('it'))!.state['kept'], 1);
          },
        );
      }

      test('a topic the driver does not watch is not its state', () async {
        await watched();
        broker.inject('somewhere/else', jsonEncode({'unwatched_marker': 1}));
        final (good, expected) = _payloadFor(
          driver,
          topics.first['key'] as String?,
        );
        broker.inject(
          renderer.renderText(
            topics.first['topic'] as String,
            TemplateContext(device: device.settings),
          ),
          good,
        );
        await until(() async {
          final state = (await store.get('it'))?.state ?? const {};
          return expected.entries.every((e) => state[e.key] == e.value);
        }, 'state from the watched topic');
        expect(
          events.where((e) => e.state.containsKey('unwatched_marker')),
          isEmpty,
        );
        expect(
          (await store.get('it'))!.state.keys,
          isNot(contains('unwatched_marker')),
        );
      });
    });
  }
}

/// The payload a device publishes on a topic with [key] (that value
/// alone) or without one (a JSON object with every state key), and the
/// state it should become.
(String, Map<String, Object?>) _payloadFor(DriverManifest driver, String? key) {
  Object sample(CapabilitySpec c) =>
      c.onOff?.$1 ??
      switch (c.type) {
        CapabilityType.toggle => true,
        CapabilityType.sensor when c.values.isNotEmpty => c.values.first,
        _ => 42,
      };
  final caps = [
    for (final c in driver.capabilities)
      if (stateKeyOf(c.stateJsonPath) != null) c,
  ];
  if (key != null) {
    final c = caps.where((c) => stateKeyOf(c.stateJsonPath) == key).firstOrNull;
    final value = c == null ? 42 : sample(c);
    return (
      value is String ? value : jsonEncode(value),
      {key: c?.fromDevice(value) ?? value},
    );
  }
  final body = <String, Object?>{};
  final expected = <String, Object?>{};
  for (final c in caps) {
    final k = stateKeyOf(c.stateJsonPath)!;
    if (body.containsKey(k)) continue;
    body[k] = sample(c);
    expected[k] = c.fromDevice(body[k]);
  }
  return (jsonEncode(body), expected);
}
