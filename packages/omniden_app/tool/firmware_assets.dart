// Builds the Omni Den board firmware with arduino-cli and puts the images
// the app flashes over USB into assets/firmware/. They are build outputs,
// so git ignores them: run this before `flutter build apk`.
//
//   dart run tool/firmware_assets.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:omniden_catalog/omniden_catalog.dart';

/// Each prebuilt image the catalogue ships, by firmware profile: the
/// firmware build target (the Pico W's keeps 1 MB of flash for LittleFS,
/// where a wireless update is staged), the file arduino-cli builds, and the
/// asset name. arduino-cli exports an ESP32 build as one merged image, with
/// its bootloader and partition table, and every other build by its type.
final _boards = {
  for (final b in builtInCatalog.boards)
    if (b.firmware.image case final image?)
      b.firmware.profile!: (
        b.firmwareFqbn!,
        'omniden_node.ino.${b.mcu.family == 'esp32' ? 'merged.' : ''}'
            '${b.toolchains.arduino!.artifact}',
        image,
      ),
};

/// The image `omni board update` sends to a board on Wi-Fi: the app alone,
/// without the ESP32's bootloader and partition table. A board whose build
/// is already that image (the ESP8266's) sends its flash image.
final _updates = {
  for (final MapEntry(key: profile, value: (_, built, image))
      in _boards.entries)
    if (builtInCatalog.board(profile).has(BoardCap.wifi))
      profile: (
        'omniden_node.ino.bin',
        built == 'omniden_node.ino.bin' ? image : '$profile-ota.bin',
      ),
};

/// The merged ESP32 image is padded with 0xFF to the whole 4 MiB flash.
/// Writing the padding only erases what is blank already, so it stops at
/// the last 4 KiB sector that holds data.
Uint8List _trimmed(Uint8List image) {
  var end = image.length;
  while (end > 0 && image[end - 1] == 0xFF) {
    end--;
  }
  final sectors = (end + 0xFFF) & ~0xFFF;
  return Uint8List.sublistView(image, 0, sectors.clamp(0, image.length));
}

/// Copies an update image and describes it for firmware.json.
Map<String, Object?> _copy(String from, String to, String asset) {
  final bytes = File(from).readAsBytesSync();
  File(to).writeAsBytesSync(bytes);
  stdout.writeln('   ${bytes.length} bytes -> assets/firmware/$asset (update)');
  return {
    'file': asset,
    'bytes': bytes.length,
    'sha256': sha256.convert(bytes).toString(),
  };
}

Future<void> main() async {
  final app = File(Platform.script.toFilePath()).parent.parent;
  final sketch = Directory('${app.path}/../../firmware/omniden_node');
  final out = Directory('${app.path}/assets/firmware')
    ..createSync(recursive: true);
  final work = Directory.systemTemp.createTempSync('omni_fw');
  final manifest = <String, Object?>{};
  for (final MapEntry(key: chip, value: (fqbn, built, asset))
      in _boards.entries) {
    final dir = '${work.path}/$chip';
    stdout.writeln('== $fqbn');
    final r = await Process.run('arduino-cli', [
      'compile',
      '--fqbn',
      fqbn,
      '--output-dir',
      dir,
      sketch.path,
    ]);
    if (r.exitCode != 0) {
      stderr.writeln(r.stdout);
      stderr.writeln(r.stderr);
      exit(1);
    }
    var bytes = File('$dir/$built').readAsBytesSync();
    if (chip == 'esp32') bytes = _trimmed(bytes);
    File('${out.path}/$asset').writeAsBytesSync(bytes);
    // The app checks an image against this before it writes it to a board.
    manifest[chip] = {
      'file': asset,
      'bytes': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
      if (_updates[chip] case (final built, final asset)) ...{
        'update': _copy('$dir/$built', '${out.path}/$asset', asset),
      },
    };
    stdout.writeln('   ${bytes.length} bytes -> assets/firmware/$asset');
  }
  manifest['built'] = DateTime.now().toUtc().toIso8601String();
  File('${out.path}/firmware.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
  work.deleteSync(recursive: true);
}
