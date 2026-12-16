@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

const _lamp = {
  'schemaVersion': 1,
  'id': 'test_lamp',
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

void main() {
  late Directory homeA;
  late Directory homeB;
  late OmniEngine a;
  late OmniEngine b;

  Future<OmniEngine> open(Directory home) => OmniEngine.open(
    home: home,
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
  );

  Future<Map<String, Object?>> ok(
    OmniEngine engine,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  Future<Map<String, Object?>> listed(OmniEngine e, String id) async => {
    for (final r in (await ok(e, 'automation.list'))['automations'] as List)
      (r as Map)['id']: Map<String, Object?>.from(r),
  }[id]!;

  setUp(() async {
    homeA = await Directory.systemTemp.createTemp('omni_backup_gone_a');
    homeB = await Directory.systemTemp.createTemp('omni_backup_gone_b');
    a = await open(homeA);
    b = await open(homeB);
    for (final e in [a, b]) {
      await ok(e, 'driver.register', {'manifest': _lamp});
    }
    for (final (id, name) in [('old_desk', 'Old desk'), ('hall', 'Hall')]) {
      await ok(a, 'device.add', {
        'id': id,
        'name': name,
        'driver': 'test_lamp',
      });
    }
    await ok(a, 'automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'desk_at_night',
        'name': 'Desk at night',
        'when': [
          {'time': '22:00'},
        ],
        'then': ['old_desk.power=true', 'hall.power=false'],
      },
    });
    // Removing the desk turns the automation off and holds it for the
    // desk, as the engine always has.
    await ok(a, 'device.remove', {'id': 'old_desk'});
  });

  tearDown(() async {
    await a.close();
    await b.close();
    await homeA.delete(recursive: true);
    await homeB.delete(recursive: true);
  });

  Future<Object?> exported() async =>
      jsonDecode(jsonEncode((await ok(a, 'config.export'))['backup']));

  test(
    'the home before the restore says what the automation waits for',
    () async {
      final rule = await listed(a, 'desk_at_night');
      expect(rule['enabled'], isFalse);
      expect(rule['needs'], ['Needs Old desk, which was removed']);
    },
  );

  for (final replace in [false, true]) {
    test('a home restores from its own backup with an automation that names '
        'a removed device: it comes back off, saying what it needs '
        '(${replace ? 'replace' : 'merge'})', () async {
      final imported = await ok(b, 'config.import', {
        'backup': await exported(),
        'replace': replace,
      });
      expect(imported['ok'], isTrue);
      final rule = await listed(b, 'desk_at_night');
      expect(rule['enabled'], isFalse);
      expect(rule['needs'], ['Needs Old desk, which was removed']);
      // It cannot be turned on while the desk is gone.
      final on = await b.handle('automation.enable', {
        'id': 'desk_at_night',
        'enabled': true,
      });
      expect(on['ok'], isFalse);
      // Adding the desk back turns it on again, as after any removal.
      await ok(b, 'device.add', {
        'id': 'old_desk',
        'name': 'Old desk',
        'driver': 'test_lamp',
      });
      final back = await listed(b, 'desk_at_night');
      expect(back['enabled'], isTrue);
      expect(back['needs'], isEmpty);
    });
  }

  test('an automation that is on and names a device the backup does not '
      'have is still refused', () async {
    final backup = await exported() as Map<String, Object?>;
    for (final r in backup['automations'] as List) {
      (r as Map)['enabled'] = true;
      (r['flow'] as Map)['enabled'] = true;
    }
    final r = await b.handle('config.import', {'backup': backup});
    expect(r['ok'], isFalse);
    expect(jsonEncode(r), contains('old_desk'));
  });
}
