import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/home_view.dart' show HomeView;
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// What a widget or a system control shows when switching a favourite
/// fails: the engine's words, never a transport's own text.
void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_home_view_r1');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<int> closedPort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    return port;
  }

  test('a switch whose MQTT broker is down fails in plain words', () async {
    final port = await closedPort();
    final added = await engine.handle('device.add', {
      'id': 'hall',
      'name': 'Hall switch',
      'driver': 'mqtt_switch',
      'host': '127.0.0.1',
      'port': port,
      'settings': {'commandTopic': 'hall/set', 'stateTopic': 'hall/state'},
    });
    expect(added['ok'], isTrue, reason: '$added');
    final r = await engine.handle('favourite.toggle', {
      'id': 'hall',
      'on': true,
    });
    expect(r['ok'], isFalse, reason: '$r');
    final error = r['error'] as Map;
    expect(error['type'], 'timeout');
    final message = error['message'] as String;
    expect(
      message,
      'Hall switch did not answer. Check that it is on and on this Wi-Fi.',
    );
    for (final raw in ['MQTT', 'broker', 'Exception', '127.0.0.1', '$port']) {
      expect(message, isNot(contains(raw)));
    }
  });

  test(
    'asking a device that only reports on its own says so by name',
    () async {
      final added = await engine.handle('device.add', {
        'id': 'hall',
        'name': 'Hall switch',
        'driver': 'mqtt_switch',
        'host': '127.0.0.1',
        'port': await closedPort(),
        'settings': {'commandTopic': 'hall/set', 'stateTopic': 'hall/state'},
      });
      expect(added['ok'], isTrue, reason: '$added');
      final r = await engine.handle('device.refresh', {'id': 'hall'});
      expect(r['ok'], isFalse, reason: '$r');
      final message = (r['error'] as Map)['message'] as String;
      expect(message, startsWith('Hall switch reports its state on its own'));
      expect(message, isNot(contains('statePoll')));
      expect(message, isNot(contains('mqtt_switch')));
    },
  );

  test('each error type gets words that name the device', () {
    for (final type in [
      'timeout',
      'unavailable',
      'needs_user',
      'pairing_failed',
      'missing_secret',
      'secret_rejected',
      'asleep',
      'not_found',
      'device_error',
      'internal',
    ]) {
      final e = HomeView.toggleError(
        'Desk lamp',
        ApiError(type, 'mqtt-client::NoConnectionException at 10.0.0.2'),
      );
      expect(e.type, type);
      expect(e.message, contains('Desk lamp'));
      expect(e.message, isNot(contains('Exception')));
      expect(e.message, isNot(contains('10.0.0.2')));
      expect(e.message, endsWith('.'));
    }
  });
}
