import 'dart:async';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

const _localKey = '0123456789abcdef';
const _devId = 'bf0000000000000000test';

/// A smart plug's failures before any command reaches it: a device that
/// takes the connection and never starts the session, a setup missing its
/// device id, a command the driver cannot render, and a bad key in the
/// engine's words.
void main() {
  late ServerSocket quiet;
  late List<Socket> held;
  late int bytesHeard;
  late InMemorySecretStore secrets;
  late InMemoryDeviceStore store;
  late TuyaChannel channel;
  late DeviceService service;

  setUp(() async {
    held = [];
    bytesHeard = 0;
    quiet = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    quiet.listen((s) {
      held.add(s);
      s.listen((data) => bytesHeard += data.length, onError: (_) {});
    });
    secrets = InMemorySecretStore();
    store = InMemoryDeviceStore();
    channel = TuyaChannel(secrets);
    service = DeviceService(
      registry: DriverRegistry.withBuiltIns(),
      store: store,
      channels: {TransportType.tuya: channel},
    );
    await secrets.write(deviceSecretKey('plug', 'localKey'), _localKey);
  });

  tearDown(() async {
    await channel.close();
    for (final s in held) {
      s.destroy();
    }
    await quiet.close();
  });

  Future<void> addPlug(Map<String, Object?> settings) => store.put(
    Device(
      id: 'plug',
      name: 'Desk plug',
      driverId: 'tuya_plug',
      host: InternetAddress.loopbackIPv4.address,
      port: quiet.port,
      settings: settings,
    ),
  );

  test('a newer-protocol device that never answers the session start is a '
      'timeout naming the session', () async {
    await addPlug({'devId': _devId, 'version': '3.4'});
    await expectLater(
      service.invoke('plug', 'power', {'value': true}),
      throwsA(
        isA<TransportTimeoutException>().having(
          (e) => e.message,
          'message',
          allOf(contains('session'), isNot(contains(_localKey))),
        ),
      ),
    );
    expect(bytesHeard, greaterThan(0), reason: 'the session start went out');
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('a plug with no device id is refused before connecting', () async {
    await addPlug(const {});
    await expectLater(
      service.invoke('plug', 'power', {'value': true}),
      throwsA(
        isA<ArgumentError>().having(
          (e) => '${e.message}',
          'message',
          contains('devId'),
        ),
      ),
    );
    expect(held, isEmpty);
  });

  Future<Object?> raw(Object? command) async {
    final device = Device(
      id: 'plug',
      name: 'Desk plug',
      driverId: 'tuya_plug',
      host: InternetAddress.loopbackIPv4.address,
      port: quiet.port,
      settings: const {'devId': _devId},
    );
    try {
      await channel.send(
        ChannelRequest(
          device: device,
          manifest: DriverRegistry.withBuiltIns()['tuya_plug']!,
          command: command,
          context: TemplateContext(),
        ),
      );
      return null;
    } catch (e) {
      return e;
    }
  }

  test('a command that is not an object, or an unknown cmd, is refused '
      'before connecting', () async {
    expect(await raw('power on'), isA<ArgumentError>());
    final unknown = await raw(const {'cmd': 'reboot', 'dps': {}});
    expect(unknown, isA<ArgumentError>());
    expect('${(unknown! as ArgumentError).message}', contains('reboot'));
    expect(held, isEmpty);
  });

  test('through the engine, a plug with no local key asks for it in words '
      'that name no key value', () async {
    final home = await Directory.systemTemp.createTemp('omni_tuya_round1');
    final engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      discoveryTargets: () async => const [],
    );
    addTearDown(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
    final added = await engine.handle('device.add', {
      'id': 'desk_plug',
      'name': 'Desk plug',
      'driver': 'tuya_plug',
      'host': InternetAddress.loopbackIPv4.address,
      'port': quiet.port,
      'settings': {'devId': _devId},
    });
    expect(added['ok'], isTrue, reason: '$added');
    final reply = await engine.handle('device.invoke', {
      'id': 'desk_plug',
      'capability': 'power',
      'params': {'value': true},
    });
    expect(reply['ok'], isFalse);
    final error = reply['error'] as Map;
    expect(error['type'], anyOf('missing_secret', 'needs_user'));
    expect(held, isEmpty, reason: 'nothing is sent without the key');
  });
}
