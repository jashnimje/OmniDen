// The build targets (FQBNs) and core versions written out across the repo,
// against the catalogue. Most live in build scripts as private constants or
// in shell and markdown, so this reads the files as text. The app's
// sampleBoards and the MCP board list are checked against their real values
// in the app's and the engine's tests.
import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:test/test.dart';

const repo = '../..';

String read(String path) => File('$repo/$path').readAsStringSync();

final _fqbn = RegExp(
  r'(?:arduino:avr|esp32:esp32|esp8266:esp8266|rp2040:rp2040):[A-Za-z0-9_]+(?::[A-Za-z0-9_=,]+)?',
);

/// `'id': ('fqbn', 'x', 'y')` entries of a Dart record map, by id.
Map<String, List<String>> recordMap(String text) => {
  for (final m in RegExp(
    r"'(\w+)': \(\s*'([^']+)',\s*'([^']+)',\s*'([^']+)',?\s*\)",
  ).allMatches(text))
    m.group(1)!: [m.group(2)!, m.group(3)!, m.group(4)!],
};

/// `'id': 'fqbn'` entries of a Dart string map, by id.
Map<String, String> stringMap(String text) => {
  for (final m in RegExp(
    r"'(\w+)': '([a-z0-9]+:[a-z0-9]+:[^']+)'",
  ).allMatches(text))
    m.group(1)!: m.group(2)!,
};

void main() {
  final catalog = builtInCatalog;
  final profiles = catalog.firmwareProfiles.values;
  final supported = [
    for (final b in catalog.boards)
      if (b.firmware.supported) b,
  ];

  test('check.sh compiles the firmware for each profile\'s board', () {
    final text = read('firmware/omniden_node/check.sh');
    final list = RegExp(r'boards=\(\n([^)]*)\)').firstMatch(text)!.group(1)!;
    expect(_fqbn.allMatches(list).map((m) => m.group(0)).toSet(), {
      for (final b in profiles) b.firmwareFqbn,
    });
  });

  test('the firmware README lists every supported board\'s build and pins '
      'its cores', () {
    final text = read('firmware/omniden_node/README.md');
    final table = [
      for (final line in text.split('\n'))
        if (line.startsWith('| ') && line.contains('`')) line,
    ].join('\n');
    expect(_fqbn.allMatches(table).map((m) => m.group(0)).toSet(), {
      for (final b in supported) b.firmwareFqbn,
    });
    final install = RegExp(r'arduino-cli core install (.*)')
        .firstMatch(text)!
        .group(1)!;
    expect(install.split(' ').toSet(), {
      for (final b in supported) b.toolchains.arduino!.core,
    });
  });

  test('the app\'s release image builder builds each image the catalogue '
      'ships', () {
    // arduino-cli exports an ESP32 build as one merged image, with its
    // bootloader and partition table, and every other build by its type.
    String built(Board b) {
      final artifact = b.toolchains.arduino!.artifact;
      return 'omniden_node.ino.${b.mcu.family == 'esp32' ? 'merged.$artifact' : artifact}';
    }

    final images = recordMap(
      read('packages/omniden_app/tool/firmware_assets.dart'),
    );
    expect(images, {
      for (final b in supported)
        if (b.firmware.image != null)
          b.firmware.profile!: [b.firmwareFqbn!, built(b), b.firmware.image!],
    });
  });

  test('the app\'s sample builder builds each sample board', () {
    final boards = recordMap(read('packages/omniden_app/tool/samples.dart'));
    expect(
      {
        for (final e in boards.entries) e.key: [e.value[0], e.value[2]],
      },
      {
        for (final b in catalog.boards)
          if (b.release.samples)
            b.id: [b.toolchains.arduino!.fqbn, b.toolchains.arduino!.artifact],
      },
    );
  });

  test('the lesson and sample hex builds target the boards with a chip '
      'model, at the pinned AVR core', () {
    final lessons = {
      for (final b in catalog.boards)
        if (b.release.lessons) b.id: b.toolchains.arduino!.fqbn,
    };
    final chipBoards = {
      for (final b in catalog.boards)
        if (b.simulate.chipModel != null) b.id: b.toolchains.arduino!.fqbn,
    };
    final lessonHex = read('packages/omniden_engine/tool/lesson_hex.dart');
    final sampleSims = read('packages/omniden_app/tool/sample_sims.dart');
    expect(stringMap(lessonHex), lessons);
    expect(stringMap(sampleSims), chipBoards);
    final avr = catalog.board('uno').toolchains.arduino!;
    expect(lessonHex, contains("avrCore = '${avr.package}'"));
    expect(lessonHex, contains("avrCoreVersion = '${avr.version}'"));
    expect(sampleSims, contains("_core = '${avr.package}'"));
    expect(sampleSims, contains("_coreVersion = '${avr.version}'"));
    expect(
      read('.github/workflows/ci.yml'),
      contains('core install ${avr.core}'),
    );
  });

  test('the MCP firmware tool names a catalogue build for each board', () {
    final text = read('packages/omniden_engine/lib/src/mcp/omni_mcp.dart');
    final block = RegExp(
      r'const Map<String, _Board> _boards = \{(.*?)\n\};',
      dotAll: true,
    ).firstMatch(text)!.group(1)!;
    final entries = {
      for (final m in RegExp(
        r"'(\w+)': \(\s*(?://[^\n]*\n\s*)?fqbn: '([^']+)'",
        dotAll: true,
      ).allMatches(block))
        m.group(1)!: m.group(2)!,
    };
    expect(entries, {
      for (final id in entries.keys) id: catalog.board(id).firmwareFqbn,
    });
    expect(entries.keys.toSet(), {'esp32', 'esp8266', 'pico_w', 'uno'});
  });
}
