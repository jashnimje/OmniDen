@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../support/fake_wiz_bulb.dart';

/// Two clients of one hub (the app and the CLI, or two phones) changing one
/// device at the same moment.
void main() {
  late Directory home;
  late OmniEngine engine;
  late FakeWizBulb bulb;
  late LocalServer server;
  final clients = <LocalClient>[];

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_conc');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
    bulb = await FakeWizBulb.start(
      module: 'ESP56_SHTW3_01',
      range: [2200, 6500],
    );
    final added = await engine.handle('device.add', {
      'id': 'desk_lamp',
      'name': 'Desk lamp',
      'driver': 'philips_wiz_udp',
      'host': bulb.host,
      'port': bulb.port,
    });
    expect(added['ok'], isTrue, reason: '$added');
    server = await LocalServer.start(engine, home: home);
    for (var i = 0; i < 2; i++) {
      clients.add((await LocalClient.connect(server.path))!);
    }
  });

  tearDown(() async {
    for (final c in clients) {
      await c.close();
    }
    clients.clear();
    await server.close();
    await engine.close();
    bulb.close();
    await home.delete(recursive: true);
  });

  List<Map<String, Object?>> setPilots() => [
    for (final r in bulb.requests)
      if (r['method'] == 'setPilot')
        Map<String, Object?>.from(r['params'] as Map),
  ];

  Future<Map<String, Object?>> stored() async =>
      ((await engine.handle('device.get', {'id': 'desk_lamp'}))['device']
              as Map)['state']
          as Map<String, Object?>;

  test('commands from two clients at once all reach the device, and the '
      'stored state is the last one it took', () async {
    final (a, b) = (clients[0], clients[1]);
    final calls = <Future<Map<String, Object?>>>[];
    for (var i = 0; i < 10; i++) {
      calls.add(
        a.handle('device.invoke', {
          'id': 'desk_lamp',
          'capability': 'brightness',
          'params': {'value': 20 + i},
        }),
      );
      calls.add(
        b.handle('device.invoke', {
          'id': 'desk_lamp',
          'capability': 'brightness',
          'params': {'value': 60 + i},
        }),
      );
    }
    final results = await Future.wait(calls);
    for (final r in results) {
      expect(r['ok'], isTrue, reason: '$r');
    }
    final sent = setPilots();
    expect(sent, hasLength(20), reason: 'no command lost or merged');
    expect(
      {for (final p in sent) p['dimming']},
      {
        for (var i = 0; i < 10; i++) ...{20 + i, 60 + i},
      },
    );
    // Last writer wins, and the store agrees with the bulb about who that
    // was: no update lost between the send and the save.
    expect(bulb.pilot['dimming'], sent.last['dimming']);
    expect((await stored())['dimming'], bulb.pilot['dimming']);
  });

  test('a refresh from one client racing commands from the other leaves '
      'the stored state equal to the device', () async {
    final (a, b) = (clients[0], clients[1]);
    final calls = <Future<Map<String, Object?>>>[];
    for (var i = 0; i < 6; i++) {
      calls.add(
        a.handle('device.invoke', {
          'id': 'desk_lamp',
          'capability': 'brightness',
          'params': {'value': 30 + i * 10},
        }),
      );
      calls.add(b.handle('device.refresh', {'id': 'desk_lamp'}));
    }
    final results = await Future.wait(calls);
    for (final r in results) {
      expect(r['ok'], isTrue, reason: '$r');
    }
    expect(bulb.pilot['dimming'], 80);
    final state = await stored();
    expect(state['dimming'], bulb.pilot['dimming']);
    expect(state['state'], bulb.pilot['state']);
  });
}
