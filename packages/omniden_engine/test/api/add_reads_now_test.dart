@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../support/fake_wiz_bulb.dart';

/// A device added while the hub runs is read at once, so the add's last
/// step and Home say whether it answers, rather than calling a working
/// light offline until its first poll a minute later.
void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_add_reads');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
    final started = await engine.handle('hub.start', {
      'wizPort': 0,
      'helloPort': 0,
    });
    expect(started['ok'], isTrue, reason: '$started');
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> device(String id) async =>
      Map<String, Object?>.from(
        (await engine.handle('device.get', {'id': id}))['device'] as Map,
      );

  test('a light that answers is online without a refresh', () async {
    final bulb = await FakeWizBulb.start(
      module: 'ESP01_SHRGB1C_31',
      range: [2200, 6500],
    );
    addTearDown(bulb.close);
    final added = await engine.handle('device.add', {
      'id': 'desk_lamp',
      'name': 'Desk lamp',
      'driver': 'philips_wiz_udp',
      'host': bulb.host,
      'port': bulb.port,
    });
    expect(added['ok'], isTrue, reason: '$added');
    var d = await device('desk_lamp');
    for (var i = 0; i < 40 && d['online'] != true; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      d = await device('desk_lamp');
    }
    expect(d['online'], isTrue, reason: '$d');
    expect((d['state'] as Map)['dimming'], 100);
    expect([for (final r in bulb.requests) r['method']], contains('getPilot'));
  });

  test('a light that does not answer says so with a poll failure', () async {
    // A port nothing answers on.
    final silent = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(silent.close);
    final failed = engine.events.firstWhere(
      (e) => e['event'] == 'device.pollFailed' && e['device'] == 'far_lamp',
    );
    final added = await engine.handle('device.add', {
      'id': 'far_lamp',
      'name': 'Far lamp',
      'driver': 'philips_wiz_udp',
      'host': InternetAddress.loopbackIPv4.address,
      'port': silent.port,
    });
    expect(added['ok'], isTrue, reason: '$added');
    expect(
      await failed.timeout(const Duration(seconds: 10)),
      containsPair('device', 'far_lamp'),
    );
    expect((await device('far_lamp'))['online'], isFalse);
  });
}
