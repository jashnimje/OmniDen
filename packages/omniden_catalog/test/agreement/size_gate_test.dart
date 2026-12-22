// The size gate check.sh holds every firmware build to
// (firmware/omniden_node/size_gate.sh), run on arduino-cli reports shaped
// as its compile --format json gives them: a build that fits, a program or
// globals past the board's limits, a build arduino-cli stopped for its
// size, and an ESP8266 build, whose core sets no upload.maximum_size.
@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

const gate = '../../firmware/omniden_node/size_gate.sh';

Map<String, Object?> report({
  required bool success,
  List<(String, int, int)> sections = const [],
  List<String> properties = const [],
}) => {
  'success': success,
  'builder_result': {
    if (sections.isNotEmpty)
      'executable_sections_size': [
        for (final (name, size, max) in sections)
          {'name': name, 'size': size, 'max_size': max},
      ],
    'build_properties': properties,
  },
};

const avrLimits = [
  'upload.maximum_size=30720',
  'upload.maximum_data_size=2048',
];

void main() {
  final hasTools =
      Process.runSync('which', ['jq']).exitCode == 0 &&
      Process.runSync('which', ['bash']).exitCode == 0;
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('omni_size_gate'));
  tearDown(() => dir.deleteSync(recursive: true));

  (int, String) run(Map<String, Object?> json, [String log = '']) {
    File('${dir.path}/r.json').writeAsStringSync(jsonEncode(json));
    File('${dir.path}/r.log').writeAsStringSync(log);
    final r = Process.runSync('bash', [
      gate,
      'nano',
      '${dir.path}/r.json',
      '${dir.path}/r.log',
    ]);
    return (r.exitCode, '${r.stdout}');
  }

  final skip = hasTools ? false : 'needs bash and jq';

  test('a build within its board\'s limits passes, with its sizes', () {
    final (code, out) = run(
      report(
        success: true,
        sections: [('text', 29828, 30720), ('data', 985, 2048)],
        properties: avrLimits,
      ),
    );
    expect(code, 0, reason: out);
    expect(out, contains('size nano text: 29828 of 30720 bytes'));
    expect(out, contains('size nano data: 985 of 2048 bytes'));
  }, skip: skip);

  test('a program or globals past the limit fail', () {
    expect(
      run(
        report(
          success: true,
          sections: [('text', 30721, 30720), ('data', 985, 2048)],
          properties: avrLimits,
        ),
      ).$1,
      1,
    );
    expect(
      run(
        report(
          success: true,
          sections: [('text', 29000, 30720), ('data', 2049, 2048)],
          properties: avrLimits,
        ),
      ).$1,
      1,
    );
  }, skip: skip);

  test('a build arduino-cli stopped for its size fails, with what it used', () {
    final (code, out) = run(
      report(success: false, properties: avrLimits),
      'Sketch uses 31616 bytes (102%) of program storage space. Maximum is 30720 bytes.\n'
      'Global variables use 1005 bytes (49%) of dynamic memory, leaving 1043 bytes for local variables. Maximum is 2048 bytes.\n',
    );
    expect(code, 1);
    expect(out, contains('size nano text: 31616 of 30720 bytes'));
  }, skip: skip);

  test('a board with a limit and no size report fails', () {
    final (code, out) = run(report(success: true, properties: avrLimits));
    expect(code, 1);
    expect(out, contains('no size report'));
  }, skip: skip);

  test('an ESP8266 build is held to its core\'s report and the data limit', () {
    const props = ['upload.maximum_data_size=81920'];
    String log(int flash, int ram) =>
        '. Variables and constants in RAM (global, static), used $ram / 80192 bytes (58%)\n'
        '. Code in flash (default, ICACHE_FLASH_ATTR), used $flash / 1048576 bytes (29%)\n';
    final (code, out) = run(
      report(success: true, properties: props),
      log(314000, 46928),
    );
    expect(code, 0, reason: out);
    expect(out, contains('size nano data: 46928 of 81920 bytes'));
    expect(
      run(report(success: true, properties: props), log(1048577, 46928)).$1,
      1,
    );
    expect(
      run(report(success: true, properties: props), log(314000, 81921)).$1,
      1,
    );
  }, skip: skip);

  test('check.sh runs the gate on every build', () {
    final check = File('../../firmware/omniden_node/check.sh')
        .readAsStringSync();
    expect(check, contains('./size_gate.sh "\$profile" "\$json" "\$log"'));
    expect(check, contains('--format json'));
  });
}
