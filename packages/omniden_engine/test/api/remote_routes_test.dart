@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/devices/adb/adb_key.dart';
import 'package:omniden_engine/src/devices/adb/adb_tls.dart';
import 'package:omniden_engine/src/devices/atv/atv_channel.dart';
import 'package:omniden_engine/src/devices/atv/atv_identity.dart';
import 'package:omniden_engine/src/devices/atv/atv_names.dart';
import 'package:test/test.dart';

import '../devices/adb/fake_adbd.dart';
import '../devices/atv/fake_atv.dart';

/// The pin of a TV whose certificate is [key]'s, as pairing stores it.
String _pinOf(AdbHostKey key) {
  return adbIdentitySha256(
    _der(adbCertificatePem(key, subject: const [('2.5.4.3', 'tv')])),
  );
}

void main() {
  late AdbHostKey clientKey;
  late AdbHostKey tvKey;
  late AdbHostKey adbKey;
  late Directory home;
  late InMemorySecretStore secrets;
  late FakeAndroidTv tv;
  late OmniEngine engine;

  setUpAll(() {
    clientKey = AdbHostKey.generateSync();
    tvKey = AdbHostKey.generateSync();
    adbKey = AdbHostKey.generateSync();
  });

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_remote_routes');
    secrets = InMemorySecretStore();
    await secrets.write(adbHostKeySecret, adbKey.toPem());
    final identity = await loadOrCreateAtvIdentity(
      secrets,
      generate: () async => clientKey,
    );
    tv = await FakeAndroidTv.start(
      key: tvKey,
      clientCertificatePem: identity.certificatePem,
    );
    engine = await OmniEngine.open(
      home: home,
      secrets: secrets,
      discoveryTargets: () async => const [],
    );
    final added = await engine.handle('device.add', {
      'id': 'smart_tv',
      'name': 'Smart TV Pro',
      'driver': 'android_tv_remote',
      'host': InternetAddress.loopbackIPv4.address,
      'port': tv.remotePort,
    });
    expect(added['ok'], isTrue, reason: '$added');
  });

  tearDown(() async {
    await engine.close();
    await tv.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> remoteOf(String id) async {
    final got = await engine.handle('device.get', {'id': id});
    expect(got['ok'], isTrue, reason: '$got');
    return Map<String, Object?>.from((got['device'] as Map)['remote'] as Map);
  }

  Future<Map<String, Object?>> listed(String id) async {
    final list = await engine.handle('device.list', const {});
    return Map<String, Object?>.from(
      (list['devices'] as List).cast<Map>().singleWhere((d) => d['id'] == id),
    );
  }

  Future<void> pin(String value) =>
      secrets.write(deviceSecretKey('smart_tv', atvPairedSecret), value);

  group('whether a remote TV is paired', () {
    test('a TV never paired says so in device.list and device.get, and its '
        'state read asks for the user', () async {
      expect(await remoteOf('smart_tv'), {'paired': false});
      expect((await listed('smart_tv'))['remote'], {'paired': false});
      final state = await engine.handle('remote.state', {'id': 'smart_tv'});
      expect((state['error'] as Map)['type'], 'needs_user');
      expect(tv.remoteSockets, isEmpty, reason: 'nothing reaches the TV');
    });

    test('a paired TV that answers reads its state and stays paired', () async {
      await pin(_pinOf(tvKey));
      tv.trusted.add(
        adbIdentitySha256(_der((await secrets.read(atvClientCertSecret))!)),
      );
      final state = await engine.handle('remote.state', {'id': 'smart_tv'});
      expect(state['ok'], isTrue, reason: '$state');
      expect(state['power'], 'on');
      expect(await remoteOf('smart_tv'), {'paired': true});
    });

    test('a TV that answers but no longer trusts the engine has lost its '
        'pairing: Pair, not off', () async {
      await pin(_pinOf(tvKey));
      final changed = engine.events
          .where((e) => e['event'] == 'device.changed' && e['id'] == 'smart_tv')
          .first;
      final state = await engine.handle('remote.state', {'id': 'smart_tv'});
      final error = Map<String, Object?>.from(state['error'] as Map);
      expect(error['type'], 'needs_user');
      expect(error['message'], contains('no longer trusts'));
      await changed.timeout(const Duration(seconds: 5));
      expect(await remoteOf('smart_tv'), {'paired': false, 'lost': true});
    });

    test('a TV with another identity there has lost its pairing too', () async {
      await pin('ff' * 32);
      final state = await engine.handle('remote.state', {'id': 'smart_tv'});
      expect((state['error'] as Map)['type'], 'certificate_mismatch');
      expect(await remoteOf('smart_tv'), {'paired': false, 'lost': true});
    });

    test('a paired TV that does not answer on any port is not answering, and '
        'stays paired', () async {
      await pin(_pinOf(tvKey));
      await tv.close();
      final state = await engine.handle('remote.state', {'id': 'smart_tv'});
      expect((state['error'] as Map)['type'], 'timeout');
      expect(await remoteOf('smart_tv'), {'paired': true});
    });

    test(
      'an ADB TV says whether its remote is paired as a second route',
      () async {
        final added = await engine.handle('device.add', {
          'id': 'den_tv',
          'driver': 'android_tv_adb',
          'host': InternetAddress.loopbackIPv4.address,
        });
        expect(added['ok'], isTrue, reason: '$added');
        expect(await remoteOf('den_tv'), {'paired': false});
        await secrets.write(
          deviceSecretKey('den_tv', atvRemotePinOnAdb),
          _pinOf(tvKey),
        );
        expect(await remoteOf('den_tv'), {'paired': true});
        final lamp = await engine.handle('device.add', {
          'id': 'lamp',
          'driver': 'philips_wiz_udp',
          'host': '127.0.0.1',
        });
        expect(lamp['ok'], isTrue, reason: '$lamp');
        expect((await listed('lamp')).containsKey('remote'), isFalse);
      },
    );
  });

  group('remote.adb', () {
    late FakeAdbd adbd;

    setUp(() async => adbd = await FakeAdbd.start());
    tearDown(() => adbd.close());

    test('moves a TV paired with its code to ADB and keeps the remote as its '
        'second route', () async {
      await pin(_pinOf(tvKey));
      final changed = engine.events
          .where((e) => e['event'] == 'device.changed' && e['id'] == 'smart_tv')
          .first;
      final r = await engine.handle('remote.adb', {
        'id': 'smart_tv',
        'port': adbd.port,
      });
      expect(r['ok'], isTrue, reason: '$r');
      expect(r['driver'], 'android_tv_adb');
      expect(r['remotePaired'], isTrue);
      await changed.timeout(const Duration(seconds: 5));
      final got = await engine.handle('device.get', {'id': 'smart_tv'});
      final device = got['device'] as Map;
      expect(device['driver'], 'android_tv_adb');
      expect(device['port'], adbd.port);
      expect(device['name'], 'Smart TV Pro');
      expect(device['remote'], {'paired': true});
      expect(
        await secrets.read(deviceSecretKey('smart_tv', atvPairedSecret)),
        isNull,
      );
      expect(
        await secrets.read(deviceSecretKey('smart_tv', atvRemotePinOnAdb)),
        _pinOf(tvKey),
      );
      // ADB answers now, so the TV's tools work.
      final state = await engine.handle('tv.state', {'id': 'smart_tv'});
      expect(state['ok'], isTrue, reason: '$state');
      // It takes ADB already, so asking again is refused.
      final again = await engine.handle('remote.adb', {'id': 'smart_tv'});
      expect((again['error'] as Map)['type'], 'invalid');
    });

    test('a TV with network debugging off says to turn it on, and stays as '
        'it was', () async {
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      final r = await engine.handle('remote.adb', {
        'id': 'smart_tv',
        'port': port,
      });
      expect(r['ok'], isFalse);
      final error = r['error'] as Map;
      expect(error['type'], 'timeout');
      expect(error['message'], contains('network debugging'));
      final got = await engine.handle('device.get', {'id': 'smart_tv'});
      expect((got['device'] as Map)['driver'], 'android_tv_remote');
    });

    test('only an Android TV paired with its code takes it', () async {
      final lamp = await engine.handle('device.add', {
        'id': 'lamp',
        'driver': 'philips_wiz_udp',
        'host': '127.0.0.1',
      });
      expect(lamp['ok'], isTrue);
      final r = await engine.handle('remote.adb', {'id': 'lamp'});
      expect((r['error'] as Map)['type'], 'invalid');
      final bad = await engine.handle('remote.adb', {
        'id': 'smart_tv',
        'port': 70000,
      });
      expect((bad['error'] as Map)['type'], 'invalid');
    });

    test('is the user\'s alone', () {
      expect(
        agentRefusal('remote.adb', const {}, AgentAccess.setup),
        contains('for the user only'),
      );
      expect(engine.commandNames, contains('remote.adb'));
    });
  });
}

/// The DER inside a PEM certificate.
Uint8List _der(String pem) => Uint8List.fromList(
  base64Decode(
    pem.split('\n').where((l) => l.isNotEmpty && !l.startsWith('-----')).join(),
  ),
);
