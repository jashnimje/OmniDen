import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// Find it on the network: a device found at a new address keeps what the
/// engine stored about it, not only the settings its driver lists.
void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_move_r1');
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

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  Future<Map<String, Object?>> device(String id) async =>
      Map.from((await ok('device.get', {'id': id}))['device'] as Map);

  test('an ordered favourite on its own port moves and keeps both', () async {
    for (final id in ['desk', 'hall']) {
      await ok('device.add', {
        'id': id,
        'name': id == 'desk' ? 'Desk lamp' : 'Hall lamp',
        'driver': 'philips_wiz_udp',
        'host': '127.0.0.1',
        'port': 38901,
      });
    }
    await ok('favourite.order', {
      'ids': ['hall', 'desk'],
    });
    final before = await device('desk');
    final order = (before['settings'] as Map)['favouriteOrder'];
    expect(order, isNotNull, reason: 'the engine stores the order: $before');

    final moved = await ok('device.move', {'id': 'desk', 'host': '127.0.0.2'});
    expect(moved['host'], '127.0.0.2');
    final after = await device('desk');
    expect(after['host'], '127.0.0.2');
    expect(after['port'], 38901);
    expect((after['settings'] as Map)['favouriteOrder'], order);
    expect(after['name'], 'Desk lamp');
  });
}
