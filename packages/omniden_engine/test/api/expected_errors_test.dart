@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/error_of.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A failure the user can fix (a folder they cannot write, a file that is
/// not there, text in the wrong form) comes back typed and in plain words,
/// never as `internal`.
void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_errors');
    engine = await OmniEngine.open(
      home: Directory('${home.path}/engine'),
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
  });

  tearDown(() async {
    await engine.close();
    for (final d in home.listSync().whereType<Directory>()) {
      await Process.run('chmod', ['-R', 'u+rwx', d.path]);
    }
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> error(
    String command,
    Map<String, Object?> args,
  ) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isFalse, reason: '$command -> $r');
    return Map<String, Object?>.from(r['error']! as Map);
  }

  test('learn.export into a folder that cannot be written', () async {
    final to = await Directory('${home.path}/locked').create();
    await Process.run('chmod', ['555', to.path]);
    final e = await error('learn.export', {'id': 'uno-05', 'to': to.path});
    expect(e['type'], 'invalid');
    expect(e['message'], contains('Could not write the sketch into'));
    expect(e['message'], contains('permission denied'));
    expect(e['message'], endsWith('Pick a folder you can write to'));
  }, testOn: '!windows');

  test('learn.import from a folder that cannot be read', () async {
    final from = await Directory('${home.path}/hidden').create();
    await Process.run('chmod', ['000', from.path]);
    final e = await error('learn.import', {'from': from.path});
    expect(e['type'], 'invalid');
    expect(e['message'], contains('Could not read the sketch folders in'));
    expect(e['message'], contains('permission denied'));
  }, testOn: '!windows');

  test('a file the user named that cannot be read is not internal', () async {
    final missing = FileSystemException(
      'Cannot open file',
      '/nowhere/x.bin',
      const OSError('No such file or directory', 2),
    );
    expect(apiErrorOf(missing).type, 'not_found');
    expect(
      apiErrorOf(missing).message,
      '/nowhere/x.bin: there is no such file or folder',
    );
    final locked = FileSystemException(
      'Cannot open file',
      '/root/x.bin',
      const OSError('Permission denied', 13),
    );
    expect(apiErrorOf(locked).type, 'invalid');
    expect(apiErrorOf(locked).message, contains('permission denied'));
    final full = FileSystemException(
      'Cannot write',
      '/tmp/x',
      const OSError('No space left on device', 28),
    );
    expect(apiErrorOf(full).type, 'unavailable');
    expect(
      apiErrorOf(const FormatException('Unexpected character')).type,
      'invalid',
    );
  });

  test('every ApiError the engine throws by hand is a known type', () {
    // `internal` is the fallback for a bug in apiErrorOf, never a type a
    // command picks.
    final lib = Directory('lib');
    final hits = <String>[];
    for (final f in lib.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('error_of.dart')) {
        continue;
      }
      final text = f.readAsStringSync();
      for (final m in RegExp(r"ApiError\(\s*'internal'").allMatches(text)) {
        hits.add('${f.path} at ${m.start}');
      }
    }
    expect(hits, isEmpty);
  });
}
