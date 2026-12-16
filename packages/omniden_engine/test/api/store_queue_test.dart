@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A switch whose state read the test holds open, so a read is still on
/// its way while something else changes the device.
Map<String, Object?> _slowSwitch(int port) => {
  'schemaVersion': 1,
  'id': 'slow_switch',
  'name': 'Slow switch',
  'category': 'power',
  'transport': {'type': 'http', 'port': port},
  'statePoll': {
    'command': {'method': 'GET', 'path': '/state'},
    'intervalSeconds': 3600,
  },
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power',
      'command': {
        'method': 'POST',
        'path': '/power',
        'body': {'on': '{{value}}'},
      },
      'stateJsonPath': r'$.on',
    },
  ],
};

/// Every write to the device store goes through the device's queue, so a
/// command or read still on its way, which read the device before, cannot
/// save its older copy over a change made meanwhile.
void main() {
  late Directory home;
  late OmniEngine engine;
  late HttpServer server;
  late Completer<void> release;
  var reads = 0;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_store_queue');
    release = Completer<void>();
    reads = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/state') {
        reads++;
        await release.future;
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'on': true}));
      await request.response.close();
    });
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      discoveryTargets: () async => const [],
    );
    final registered = await engine.handle('driver.register', {
      'manifest': _slowSwitch(server.port),
    });
    expect(registered['ok'], isTrue, reason: '$registered');
    final added = await engine.handle('device.add', {
      'id': 'kettle',
      'name': 'Kettle',
      'driver': 'slow_switch',
      'host': '127.0.0.1',
    });
    expect(added['ok'], isTrue, reason: '$added');
  });

  tearDown(() async {
    if (!release.isCompleted) release.complete();
    await engine.close();
    await server.close(force: true);
    await home.delete(recursive: true);
  });

  Future<void> untilRead() async {
    for (var i = 0; i < 200 && reads == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(reads, greaterThan(0), reason: 'the read never reached the switch');
  }

  test(
    'device.add with replace is not undone by a read still on its way',
    () async {
      final read = engine.handle('device.refresh', {'id': 'kettle'});
      await untilRead();
      final replaced = engine.handle('device.add', {
        'id': 'kettle',
        'name': 'Kitchen kettle',
        'driver': 'slow_switch',
        'host': '127.0.0.2',
        'replace': true,
      });
      // Let the add reach as far as it can before the read answers.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      release.complete();
      await read;
      expect((await replaced)['ok'], isTrue);
      final device =
          (await engine.handle('device.get', {'id': 'kettle'}))['device']
              as Map;
      expect(device['host'], '127.0.0.2');
      expect(device['name'], 'Kitchen kettle');
    },
  );
}
