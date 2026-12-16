@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

String octal(int mode) => (mode & 0x1ff).toRadixString(8);

/// The secrets file the CLI and the hub use on Linux and Windows.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('omni_file_secrets');
  });

  tearDown(() => tmp.delete(recursive: true));

  test('keeps, replaces and deletes secrets in a private file', () async {
    final home = Directory('${tmp.path}/home');
    final store = FileSecretStore(home);
    expect(await store.read('device/plug/local_key'), isNull);
    await store.write('device/plug/local_key', 'abc');
    await store.write('app/hub/ssh_key', '-----BEGIN-----\nline\n');
    await store.write('device/plug/local_key', 'def');
    final again = FileSecretStore(home);
    expect(await again.read('device/plug/local_key'), 'def');
    expect(await again.read('app/hub/ssh_key'), '-----BEGIN-----\nline\n');
    await again.delete('device/plug/local_key');
    await again.delete('never/written');
    expect(await store.read('device/plug/local_key'), isNull);
    expect(octal(store.file.statSync().mode), '600');
    expect(octal(home.statSync().mode), '700');
    expect(File('${store.file.path}.tmp').existsSync(), isFalse);
  });

  test('a file other users can read is refused, not used', () async {
    final store = FileSecretStore(tmp);
    await store.write('k', 'v');
    await Process.run('/bin/chmod', ['644', store.file.path]);
    await expectLater(
      store.read('k'),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('chmod 600'),
        ),
      ),
    );
  });

  test('a file that is not a secrets file is refused', () async {
    final store = FileSecretStore(tmp);
    store.file.writeAsStringSync('[1, 2]');
    await Process.run('/bin/chmod', ['600', store.file.path]);
    await expectLater(store.read('k'), throwsStateError);
  });

  test('the CLI picks the keychain on macOS and the file elsewhere', () {
    expect(platformSecretStore(tmp, os: 'macos'), isA<KeychainSecretStore>());
    expect(platformSecretStore(tmp, os: 'linux'), isA<FileSecretStore>());
    expect(platformSecretStore(tmp, os: 'windows'), isA<FileSecretStore>());
    expect(
      () => platformSecretStore(tmp, os: 'fuchsia'),
      throwsUnsupportedError,
    );
  });
}
