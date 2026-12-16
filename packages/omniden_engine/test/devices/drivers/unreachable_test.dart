import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/tv_media_runtime.dart';
import 'package:test/test.dart';

import 'driver_samples.dart';

/// A device whose port refuses connections, for the transports whose own
/// tests do not point one at a closed port: Cast, DLNA and the Android TV
/// remote. ADB, the TV WebSocket, ESPHome, Tuya, HTTP and MQTT have theirs
/// in adb_channel_test, tv_channel_test, esphome_test, tuya_channel_test,
/// http_drivers_test and mqtt_round1_test.
void main() {
  final registry = DriverRegistry.withBuiltIns();
  late InMemorySecretStore secrets;
  late InMemoryDeviceStore store;
  late TvMediaChannels media;
  late DeviceService service;
  late int closedPort;

  setUp(() async {
    secrets = InMemorySecretStore();
    store = InMemoryDeviceStore();
    media = TvMediaChannels(secrets);
    service = DeviceService(
      registry: registry,
      store: store,
      channels: media.channels,
    );
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    closedPort = s.port;
    await s.close();
  });

  tearDown(() => service.close());

  Future<void> addAt(
    String driver, {
    Map<String, Object?> settings = const {},
  }) => store.put(
    Device(
      id: 'it',
      name: 'It',
      driverId: driver,
      host: InternetAddress.loopbackIPv4.address,
      port: closedPort,
      settings: settings,
    ),
  );

  // A renderer with its description address set is reached directly, so
  // no SSDP search leaves the machine.
  Map<String, Object?> settingsFor(String id) => id == 'dlna_renderer'
      ? const {'description': '/description.xml'}
      : const {};

  for (final id in ['chromecast', 'dlna_renderer']) {
    final driver = registry[id]!;
    final command = driver.capabilities.firstWhere((c) => c.type.hasCommand);

    test('$id: a refused connection is a transport timeout', () async {
      await addAt(id, settings: settingsFor(id));
      final clock = Stopwatch()..start();
      await expectLater(
        service.invoke('it', command.id, sampleParams(command)),
        throwsA(isA<TransportTimeoutException>()),
      );
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test('$id: a refused state poll is a transport timeout too', () async {
      await addAt(id, settings: settingsFor(id));
      await expectLater(
        service.refreshState('it'),
        throwsA(isA<TransportTimeoutException>()),
      );
    });
  }

  test('android_tv_remote: an unpaired TV needs pairing before it is reached, '
      'without a prompt for an agent', () async {
    await addAt('android_tv_remote');
    await expectLater(
      service.invoke('it', 'power', const {}, allowPairing: false),
      throwsA(isA<PairingRequiredException>()),
    );
  });
}
