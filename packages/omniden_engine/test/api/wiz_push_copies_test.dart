@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
// ignore: implementation_imports, the WiZ manifest copied onto another port
import 'package:omniden_engine/src/manifest/built_in_drivers.g.dart';
import 'package:test/test.dart';

import '../support/fake_wiz_bulb.dart';

/// The hub keeps every WiZ light pushing its state, whichever driver speaks
/// the WiZ pilot: a copy of the built-in driver on another port too.
void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_wiz_copies');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<void> ok(String command, Map<String, Object?> args) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
  }

  for (final atStart in [true, false]) {
    test(
      'a light on a copy of the WiZ driver is registered for pushes at its '
      "driver's port, ${atStart ? 'when the hub starts' : 'once added'}",
      () async {
        final bulb = await FakeWizBulb.start(
          module: 'ESP01_SHRGB1C_31',
          range: [2200, 6500],
        );
        addTearDown(bulb.close);
        final manifest = jsonDecode(
          builtInDriverSources['philips_wiz_udp.omni_driver.json']!,
        ) as Map<String, Object?>;
        await ok('driver.register', {
          'manifest': {
            ...manifest,
            'id': 'my_wiz',
            'name': 'My WiZ light',
            'transport': {
              ...manifest['transport'] as Map<String, Object?>,
              'port': bulb.port,
            },
          },
        });
        Future<void> add() => ok('device.add', {
          'id': 'desk_lamp',
          'name': 'Desk lamp',
          'driver': 'my_wiz',
          'host': bulb.host,
          'stableId': bulb.mac,
        });
        if (atStart) await add();
        await ok('hub.start', {'wizPort': 0, 'helloPort': 0});
        if (!atStart) await add();
        bool registered() =>
            bulb.requests.any((r) => r['method'] == 'registration');
        for (var i = 0; i < 40 && !registered(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(registered(), isTrue, reason: '${bulb.requests}');
      },
    );
  }
}
