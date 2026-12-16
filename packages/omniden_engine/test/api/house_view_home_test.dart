import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/houses.dart' show houseViewCommands;
import 'package:omniden_engine/src/cli/house_view.dart';
import 'package:test/test.dart';

/// A light on the virtual transport: commands are taken as sent.
const _light = {
  'schemaVersion': 1,
  'id': 'view_lamp',
  'name': 'Lamp',
  'category': 'lighting',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power',
      'command': {'set': 'power', 'value': '{{value}}'},
      'stateJsonPath': r'$.power',
    },
  ],
};

/// Home's commands for one house follow the house the CLI or an agent is
/// working in, as the lists do, so `omni house use cabin` then `omni home
/// all-off` turns off the cabin and not the first house.
void main() {
  late Directory home;
  late OmniEngine engine;

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_house_view_home');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
    await ok('driver.register', {'manifest': _light});
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<Object?> power(String id) async =>
      (((await ok('device.get', {'id': id}))['device'] as Map)['state']
          as Map)['power'];

  test('Home\'s per-house commands take the house in view', () {
    for (final command in [
      'favourite.tiles',
      'favourite.suggestion',
      'home.kinds',
      'home.allOff',
      'home.layout',
      'home.layout.set',
      'device.findAll',
      'automation.draft.save',
      'automation.draft.list',
      'automation.draft.remove',
    ]) {
      expect(houseViewCommands, contains(command));
      expect(engine.commandNames, contains(command));
    }
  });

  test('all off in the house in view leaves the other house on', () async {
    final cabin = (await ok('house.add', {'name': 'Cabin'}))['house'] as Map;
    await ok('device.add', {'id': 'flat_lamp', 'driver': 'view_lamp'});
    await ok('device.add', {
      'id': 'cabin_lamp',
      'driver': 'view_lamp',
      'house': cabin['id'],
    });
    for (final id in ['flat_lamp', 'cabin_lamp']) {
      await ok('device.invoke', {
        'id': id,
        'capability': 'power',
        'params': {'value': true},
      });
    }
    final cli = HouseViewConnection(
      InProcessConnection(engine),
      house: '${cabin['id']}',
    );
    final off = await cli.handle('home.allOff', {'kind': 'lights'});
    expect(off['ok'], isTrue, reason: '$off');
    expect(await power('cabin_lamp'), isFalse);
    expect(await power('flat_lamp'), isTrue);

    // A draft saved in the cabin is listed there only.
    final saved = await cli.handle('automation.draft.save', {
      'spec': {'name': 'Cabin lights'},
    });
    expect(saved['ok'], isTrue, reason: '$saved');
    final there = await cli.handle('automation.draft.list', const {});
    final here = await ok('automation.draft.list', const {});
    expect('$there', contains('Cabin lights'));
    expect('$here', isNot(contains('Cabin lights')));
  });

  test('with several houses and none chosen, all off asks which', () async {
    await ok('house.add', {'name': 'Cabin'});
    final cli = HouseViewConnection(InProcessConnection(engine));
    final r = await cli.handle('home.allOff', {'kind': 'lights'});
    expect(r['ok'], isFalse);
    expect('${(r['error'] as Map)['message']}', contains('--house'));
  });
}
