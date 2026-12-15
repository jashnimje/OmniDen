import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

void main() {
  late Directory home;
  late OmniEngine engine;

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final result = await engine.handle(command, args);
    expect(result['ok'], isTrue, reason: '$command -> $result');
    return result;
  }

  Future<Map<String, Object?>> device(String id) async =>
      Map<String, Object?>.from(
        (await ok('device.get', {'id': id}))['device'] as Map,
      );

  Future<void> add(String id) => ok('device.add', {
    'id': id,
    'driver': 'philips_wiz_udp',
    'host': '127.0.0.1',
  });

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_favourites');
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

  test('the first four devices added are starred, people and this phone '
      'not counted', () async {
    await ok('device.add', {'id': 'jade', 'driver': 'person'});
    for (final id in ['a', 'b', 'c', 'd', 'e']) {
      await add(id);
    }
    expect((await device('jade'))['favourite'], isFalse);
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e'])
          (await device(id))['favourite'],
      ],
      [true, true, true, true, false],
    );
  });

  test('adding a device again keeps the star the user chose', () async {
    await add('a');
    await ok('device.organize', {'id': 'a', 'favourite': false});
    await ok('device.add', {
      'id': 'a',
      'driver': 'philips_wiz_udp',
      'host': '127.0.0.1',
      'replace': true,
    });
    expect((await device('a'))['favourite'], isFalse);
  });

  test('favourites take the order given, and the rest follow', () async {
    for (final id in ['a', 'b', 'c']) {
      await add(id);
    }
    final ordered = await ok('favourite.order', {
      'ids': ['c', 'a'],
    });
    expect(ordered['favourites'], ['c', 'a', 'b']);
    int? at(Map<String, Object?> d) =>
        (d['settings'] as Map)['favouriteOrder'] as int?;
    expect([at(await device('c')), at(await device('a'))], [0, 1]);
    expect(at(await device('b')), 2);

    final refused = await engine.handle('favourite.order', {
      'ids': ['nope'],
    });
    expect((refused['error'] as Map)['type'], 'not_found');

    final backup = (await ok('config.export'))['backup'] as Map;
    final c = (backup['things'] as List).cast<Map>().firstWhere(
      (t) => t['id'] == 'c',
    );
    expect((c['settings'] as Map)['favouriteOrder'], 0);
  });
}
