import 'dart:convert';
import 'dart:io';

import 'keychain_secret_store.dart';
import 'secret_store.dart';

/// Secrets for the CLI and the hub on Linux and Windows, which have no
/// keychain the `omni` binary can reach from a service that runs before
/// anyone logs in. They live in one JSON file in the engine's home, mode
/// 0600 in a 0700 folder on Linux, and under the user's own profile on
/// Windows, whose folders only that user and the system can read.
///
/// A file that other users can read is refused rather than used, so a
/// copied or loosened home never leaks keys quietly. Writes go to a
/// private temporary file that is renamed over the old one, so a crash
/// never leaves half a file.
class FileSecretStore implements SecretStore {
  FileSecretStore(Directory home, {bool? posix})
    : file = File('${home.path}${Platform.pathSeparator}secrets.json'),
      _posix = posix ?? !Platform.isWindows;

  final File file;
  final bool _posix;

  /// Group and other read, write or execute.
  static const _shared = 0x3f;

  Future<Map<String, String>> _load() async {
    if (!await file.exists()) return {};
    await _checkPrivate();
    final Object? json;
    try {
      json = jsonDecode(await file.readAsString());
    } on FormatException {
      throw StateError('${file.path} is not a secrets file');
    }
    if (json is! Map) throw StateError('${file.path} is not a secrets file');
    return {
      for (final e in json.entries)
        if (e.value is String) '${e.key}': e.value as String,
    };
  }

  Future<void> _checkPrivate() async {
    if (!_posix) return;
    final mode = (await file.stat()).mode;
    if (mode & _shared != 0) {
      throw StateError(
        '${file.path} can be read by other users (mode '
        '${(mode & 0x1ff).toRadixString(8)}), so its secrets are not used. '
        'Run chmod 600 ${file.path}',
      );
    }
  }

  Future<void> _save(Map<String, String> values) async {
    final dir = file.parent;
    if (!await dir.exists()) await dir.create(recursive: true);
    if (_posix) await _chmod('700', dir.path);
    final temp = File('${file.path}.tmp');
    // Made private before any secret is written into it.
    await temp.writeAsString('');
    if (_posix) await _chmod('600', temp.path);
    await temp.writeAsString(jsonEncode(values), flush: true);
    await temp.rename(file.path);
  }

  static Future<void> _chmod(String mode, String path) async {
    final result = await Process.run('/bin/chmod', [mode, path]);
    if (result.exitCode != 0) {
      throw StateError('cannot set mode $mode on $path: ${result.stderr}');
    }
  }

  @override
  Future<String?> read(String key) async => (await _load())[key];

  @override
  Future<void> write(String key, String value) async {
    final values = await _load();
    values[key] = value;
    await _save(values);
  }

  @override
  Future<void> delete(String key) async {
    final values = await _load();
    if (values.remove(key) == null) return;
    await _save(values);
  }
}

/// The secret store the `omni` CLI and the hub use on this computer: the
/// login keychain on macOS, [FileSecretStore] in [home] on Linux and
/// Windows. Throws [UnsupportedError] on a platform with neither.
SecretStore platformSecretStore(Directory home, {String? os}) {
  switch (os ?? Platform.operatingSystem) {
    case 'macos':
      return KeychainSecretStore();
    case 'linux' || 'windows':
      return FileSecretStore(home);
  }
  throw UnsupportedError(
    'the omni CLI keeps secrets in the macOS keychain or in a private file '
    'on Linux and Windows, so it does not run on ${os ?? Platform.operatingSystem}',
  );
}
