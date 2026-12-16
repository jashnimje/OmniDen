import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// The platform matrix: every feature has a path on every platform or a
/// recorded reason, and the design doc's tables are rendered from it.
void main() {
  const doc = '../../docs/design/platform-parity-design.md';

  test('every feature has a path or a recorded reason on every platform', () {
    expect(parityProblems(), isEmpty);
    expect(platformParity, isNotEmpty);
  });

  test('a missing platform, a block with no rule and a gap with no plan '
      'are each reported', () {
    final broken = [
      const ParityFeature('one', 'Hub', 'One', {
        AppPlatform.android: PlatformPath.native('yes'),
      }),
      ParityFeature('two', 'Hub', 'Two', {
        for (final p in AppPlatform.values)
          p: const PlatformPath.blocked('no', rule: ' '),
      }),
      ParityFeature('three', 'Nowhere', 'Three', {
        for (final p in AppPlatform.values)
          p: const PlatformPath.open('later', plan: ''),
      }),
      const ParityFeature('one', 'Hub', 'Again', {}),
    ];
    final problems = parityProblems(broken).join('\n');
    expect(problems, contains('one has no path or reason on iOS'));
    expect(problems, contains('two on Windows is blocked by no rule'));
    expect(problems, contains('three on Linux is open with no plan'));
    expect(problems, contains('three is in Nowhere'));
    expect(problems, contains('one is listed twice'));
  });

  test('the design doc shows the matrix as the code has it', () {
    final text = File(doc).readAsStringSync();
    expect(
      text,
      withParityMatrix(text),
      reason: 'run dart run tool/platform_parity_doc.dart',
    );
    for (final f in platformParity) {
      expect(text, contains('| ${f.name} |'), reason: f.id);
    }
  });

  test('every device can use a hub, and only macOS and Linux serve one', () {
    for (final p in AppPlatform.values) {
      expect(parityFeature('hub_client')[p].kind, PathKind.native);
    }
    final server = parityFeature('hub_server');
    expect(server[AppPlatform.macos].kind, PathKind.native);
    expect(server[AppPlatform.linux].kind, PathKind.native);
    expect(server[AppPlatform.windows].kind, PathKind.open);
  });

  test('a board on the hub is flashed and read from iOS', () {
    for (final id in ['board_flash', 'serial_monitor', 'build_on_board']) {
      expect(parityFeature(id)[AppPlatform.ios].kind, PathKind.hub, reason: id);
    }
  });

  test('every iOS block names the iOS rule it rests on', () {
    for (final f in platformParity) {
      final path = f[AppPlatform.ios];
      if (path.kind != PathKind.blocked) continue;
      expect(path.rule, contains('iOS'), reason: f.id);
    }
  });

  test('an unknown feature and an unknown system are told apart', () {
    expect(() => parityFeature('nope'), throwsArgumentError);
    expect(AppPlatform.fromOperatingSystem('ios'), AppPlatform.ios);
    expect(AppPlatform.fromOperatingSystem('fuchsia'), isNull);
  });
}
