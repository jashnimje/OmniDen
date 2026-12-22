// The build targets (FQBNs) and core versions the repo's build scripts,
// shell and markdown use, each now read from the catalogue. Most of these
// are tools or text, so this reads the files as text: each must read the
// catalogue and carry no list of its own. The app's sampleBoards and the
// MCP board list are checked against their real values in the app's and
// the engine's tests.
import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:test/test.dart';

const repo = '../..';

String read(String path) => File('$repo/$path').readAsStringSync();

final _fqbn = RegExp(
  r'(?:arduino:avr|esp32:esp32|esp8266:esp8266|rp2040:rp2040):[A-Za-z0-9_]+(?::[A-Za-z0-9_=,]+)?',
);

void main() {
  final catalog = builtInCatalog;
  final profiles = catalog.firmwareProfiles.values;
  final supported = [
    for (final b in catalog.boards)
      if (b.firmware.supported) b,
  ];

  test('check.sh builds each profile\'s board from the generated header, '
      'with no list of its own', () {
    final text = read('firmware/omniden_node/check.sh');
    expect(_fqbn.allMatches(text), isEmpty);
    expect(text, contains("sed -n 's|^// fqbn ||p' omni_boards.g.h"));
    final header = read('firmware/omniden_node/omni_boards.g.h');
    final lines = [
      for (final m in RegExp(
        r'^// fqbn (\w+): (.+)$',
        multiLine: true,
      ).allMatches(header))
        (m.group(1)!, m.group(2)!),
    ];
    expect(lines, firmwareBuilds(catalog));
    // Every target every supported board's firmware block lists, once.
    expect(
      {for (final (_, f) in lines) f},
      {for (final b in supported) ...b.firmwareFqbns},
    );
    expect({for (final (p, _) in lines) p}, {for (final b in profiles) b.id});
    // The size gate holds each build to the board's limits.
    expect(text, contains('./size_gate.sh'));
    expect(text, contains('does not fit its board'));
  });

  test('the firmware README\'s board, pin and core tables are the '
      'catalogue\'s', () {
    final text = read('firmware/omniden_node/README.md');
    expect(
      withFirmwareReadme(text, catalog),
      text,
      reason: 'run dart run tool/embed_catalog.dart',
    );
    final sections = firmwareReadme(catalog);
    expect(
      _fqbn.allMatches(sections['boards']!).map((m) => m.group(0)).toSet(),
      {for (final b in supported) ...b.firmwareFqbns},
    );
    expect(
      sections['leave_out'],
      contains('| Nano | `nfc_rc522` (`OMNI_HAS_RC522` 0) |'),
    );
    expect(sections['cores'], contains('esp32:esp32@3.3.13'));
    expect(sections['pins'], contains('| ESP32-S3 DevKitC-1 | 0, 3, 45, 46 |'));
  });

  group('the build scripts read the catalogue', () {
    for (final (path, reads) in [
      ('packages/omniden_app/tool/firmware_assets.dart', 'b.firmwareFqbn'),
      ('packages/omniden_app/tool/samples.dart', 'b.release.samples'),
      ('packages/omniden_app/tool/sample_sims.dart', 'b.simulate.chipModel'),
      ('packages/omniden_engine/tool/lesson_hex.dart', 'b.release.lessons'),
      ('packages/omniden_engine/lib/src/mcp/omni_mcp.dart', 'firmwareTables'),
    ]) {
      test(path, () {
        final text = read(path);
        expect(text, contains('builtInCatalog'));
        expect(text, contains(reads));
        expect(
          _fqbn.allMatches(text).map((m) => m.group(0)),
          isEmpty,
          reason: 'an FQBN written out',
        );
        expect(text, isNot(contains("'1.8.8'")));
      });
    }

    test('the app\'s sample checker allows each board\'s header GPIOs from '
        'its board file', () {
      final text = read('packages/omniden_app/tool/samples.dart');
      expect(text, contains('builtInCatalog.board(id).headerGpios.toSet()'));
    });
  });

  test('CI installs the AVR core the board files pin', () {
    final avr = catalog.board('uno').toolchains.arduino!;
    expect(
      read('.github/workflows/ci.yml'),
      contains('core install ${avr.core}'),
    );
  });
}
