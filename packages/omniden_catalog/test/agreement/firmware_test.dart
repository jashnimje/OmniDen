// The firmware's hand-written pin profiles (omni_core.cpp BoardProfile and
// its caps functions) against the catalogue, and the generated pin table
// against both. A small C++ probe, built here against the firmware's own
// sources, prints each profile's capability byte for GPIO 0 to 63.
@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:test/test.dart';

const firmwareDir = '../../firmware/omniden_node';

/// Pins where the firmware and the catalogue differ, as `profile gpio`,
/// each with its reason. The consumer switch has the firmware read the
/// generated table, which ends them.
const knownDifferences = {
  // The firmware's ESP32 profile is per chip and offers GPIO 37 and 38 as
  // inputs. The ESP32-WROOM-32E module on the DevKitC brings out neither.
  'esp32 37', 'esp32 38',
  // The S3's GPIO 45 picks the flash voltage at boot, as the ESP32's GPIO
  // 12 does. Espressif's guides make both strapping GPIOs, usable once the
  // chip has started, and the firmware offers GPIO 12 with its strap
  // warning. It gives GPIO 45 nothing at all.
  'esp32s3 45',
};

/// Profiles the firmware has that are no board: the native virtual board
/// its host tests run.
const notBoards = {'host'};

Map<String, Object?>? _probe;

/// Builds and runs the probe once. Null where no C++ compiler is found.
Map<String, Object?>? probe() {
  if (_probe != null) return _probe;
  final out = Directory.systemTemp.createTempSync('omni_probe');
  final exe = '${out.path}/probe';
  final ProcessResult build;
  try {
    build = Process.runSync('c++', [
      '-std=c++11', '-Wall', '-Wextra', '-Werror', '-I', firmwareDir, //
      '-o',
      exe,
      'test/fixtures/firmware_probe.cpp',
      '$firmwareDir/omni_core.cpp',
    ]);
  } on ProcessException {
    return null;
  }
  if (build.exitCode != 0) fail('the probe did not build:\n${build.stderr}');
  final run = Process.runSync(exe, const []);
  out.deleteSync(recursive: true);
  if (run.exitCode != 0) fail('the probe failed:\n${run.stderr}');
  return _probe = jsonDecode(run.stdout as String) as Map<String, Object?>;
}

List<int> _ints(Object? list) => [for (final v in list as List) v as int];

void main() {
  final catalog = builtInCatalog;
  final tables = firmwareTables(catalog);
  final hasCompiler = Process.runSync('which', ['c++']).exitCode == 0;

  test('the firmware has one profile per catalogue profile, and no more', () {
    final p = probe()!;
    final firmware = (p['firmware'] as Map).keys.toSet();
    expect(firmware.difference(notBoards), tables.keys.toSet());
    expect((p['generated'] as Map).keys.toSet(), tables.keys.toSet());
  }, skip: hasCompiler ? false : 'no C++ compiler');

  test('every pin of every profile has the catalogue\'s capabilities, apart '
      'from the listed differences', () {
    final firmware = probe()!['firmware'] as Map;
    final differences = <String>{};
    for (final MapEntry(key: profile, value: t) in tables.entries) {
      final fw = firmware[profile] as Map;
      final caps = _ints(fw['caps']);
      for (var g = 0; g < 64; g++) {
        final ours = g < t.caps.length ? t.caps[g] : 0;
        if (caps[g] != ours) differences.add('$profile $g');
      }
      expect(_ints(fw['spi']), t.spi, reason: '$profile SPI');
      expect(_ints(fw['i2c']), t.i2c, reason: '$profile I2C');
    }
    expect(differences, knownDifferences);
  }, skip: hasCompiler ? false : 'no C++ compiler');

  test('the generated header compiles and holds the catalogue\'s tables', () {
    final generated = probe()!['generated'] as Map;
    for (final MapEntry(key: profile, value: t) in tables.entries) {
      final g = generated[profile] as Map;
      expect(_ints(g['caps']), t.caps, reason: profile);
      expect(_ints(g['spi']), t.spi, reason: profile);
      expect(_ints(g['i2c']), t.i2c, reason: profile);
    }
  }, skip: hasCompiler ? false : 'no C++ compiler');

  test('the generated tables apply the format\'s rules', () {
    final s3 = tables['esp32s3']!.caps;
    expect(s3[35], 0, reason: 'the octal PSRAM');
    expect(s3[45], 111, reason: 'a strapping GPIO, as the ESP32 GPIO 12');
    expect(s3[11] & FirmwareCap.adc, 0, reason: 'ADC2 with Wi-Fi up');
    expect(s3[4] & FirmwareCap.adc, FirmwareCap.adc);
    expect(s3[0] & FirmwareCap.strap, FirmwareCap.strap);
    expect(s3[19], 0, reason: 'native USB');
    expect(s3[43], 0, reason: 'console UART');
    expect(tables['esp32']!.caps[34], FirmwareCap.input | FirmwareCap.adc);
    expect(tables['esp8266']!.caps[16], FirmwareCap.input | FirmwareCap.output);
    expect(tables['esp8266']!.caps[17], FirmwareCap.adc);
    expect(tables['uno']!.spi, [13, 12, 11, 10]);
    expect(tables['esp01']!.spi, [-1, -1, -1, -1]);
    expect(tables['pico_w']!.caps.length, 30);
    expect(
      firmwareHeader(catalog),
      contains('// Uno, boards/uno.board.yaml. Also: nano.'),
    );
  });

  test('the firmware refuses exactly the boards the catalogue says it does '
      'not support', () {
    final ino = File('$firmwareDir/omniden_node.ino').readAsStringSync();
    final esp32Error = RegExp(
      r'#error "[^"]*ESP32 pin profiles[^"]*not the ([^"]+)"',
    ).firstMatch(ino)!;
    final refused = esp32Error.group(1)!.split(RegExp(r', | or ')).toSet();
    // The ESP32 chips no supported board carries. The firmware's error names
    // the three it was written against, and its catch-all for any other
    // ESP32 core stops the H2 and P4 builds the same way.
    final supportedChips = {
      for (final b in catalog.boards)
        if (b.firmware.supported) b.mcu.chip,
    };
    final refusedChips = {
      for (final b in catalog.boards)
        if (b.mcu.family == 'esp32' && !supportedChips.contains(b.mcu.chip))
          b.mcu.chip,
    };
    expect(refusedChips, {
      'esp32s2',
      'esp32c3',
      'esp32c6',
      'esp32h2',
      'esp32p4',
    });
    expect(refused, {'S2', 'C3', 'C6'});
    expect(
      refusedChips,
      containsAll([for (final r in refused) 'esp32${r.toLowerCase()}']),
    );
    expect(ino, contains('#elif defined(ARDUINO_ARCH_ESP32)\n#error'));
    final named = {
      for (final m in RegExp(
        r'#define OMNI_FW "omniden-node/2 (\w+)"',
      ).allMatches(ino))
        m.group(1)!,
    };
    expect(named, tables.keys.toSet());
    expect(catalog.board('pico2_w').firmware.supported, isFalse);
    expect(ino, contains('#elif defined(ARDUINO_RASPBERRY_PI_PICO_W)'));
    expect(ino, isNot(contains('PICO_2W')));
  });
}
