// ignore_for_file: file_names
// A home restored from its own backup after a device was removed: the
// automation that used it comes back off, and its card says what it needs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_engine/omniden_engine.dart';

import 'C_harness.dart';

const _lamp = {
  'schemaVersion': 1,
  'id': 'restore_lamp',
  'name': 'Restore lamp',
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

/// The old home's backup: a desk and a hall lamp, an automation using
/// both, then the desk removed, which turned the automation off.
Future<Object?> _oldHomeBackup() async {
  final dir = await Directory.systemTemp.createTemp('omni_old_home');
  final old = await OmniEngine.open(home: dir, secrets: InMemorySecretStore());
  Future<Map<String, Object?>> ok(String c, Map<String, Object?> a) async {
    final r = await old.handle(c, a);
    expect(r['ok'], isTrue, reason: '$c: $r');
    return r;
  }

  await ok('driver.register', {'manifest': _lamp});
  for (final (id, name) in [('old_desk', 'Old desk'), ('hall', 'Hall lamp')]) {
    await ok('device.add', {'id': id, 'name': name, 'driver': 'restore_lamp'});
  }
  await ok('automation.save', {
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
  await ok('device.remove', {'id': 'old_desk'});
  final backup = (await ok('config.export', {}))['backup'];
  await old.close();
  await dir.delete(recursive: true);
  return backup;
}

void main() {
  testWidgets('the automation comes back off, its card naming the removed '
      'device', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    late Object? backup;
    await tester.runAsync(() async => backup = await _oldHomeBackup());
    // What Restore a backup sends once the file is picked.
    await app.call(tester, 'config.import', {
      'backup': backup,
      'replace': true,
    });
    await app.pump(tester);
    await openTab(tester, 'Automations');
    await until(tester, byKey('automation-desk_at_night'));
    expect(
      find.descendant(
        of: byKey('automation-desk_at_night'),
        matching: find.textContaining(
          'Off. Needs Old desk, which was removed',
          findRichText: true,
        ),
      ),
      findsWidgets,
    );
    await app.close(tester);
  });
}
