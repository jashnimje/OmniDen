// Re-checks the conformance suite's expected outputs.
//
//   dart run tool/check_expected.dart            check everything below
//   dart run tool/check_expected.dart show       print what the interpreter gives
//   dart run tool/check_expected.dart write      save the interpreter's output as expected
//
// The check has three parts:
//  1. The interpreter's output matches every expected file.
//  2. Every sketch compiles for the Uno with arduino-cli (compile only).
//  3. For sketches that need no test fixture or library, the 32-bit
//     expected output matches the same sketch compiled by clang for wasm32
//     (int and long 32 bits, char unsigned like the ESP32, wrapping signed
//     arithmetic) and run in node. A host build has a 32-bit int, so it
//     checks only the 32-bit expectations. The 16-bit Uno expectations are
//     checked by hand against the C rules.
import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';

import '../test/conformance/fixtures.dart';

/// Sketches whose output depends on a fixture, a library or a 32-bit
/// board's library behaviour, so the host build cannot stand in for them.
const _notHostCheckable = {
  'serial_input',
  'pins_io',
  'map_constrain',
  'interrupts',
  'pulse_in',
  'millis_wrap', //
  'sprintf_format', 'random_seq',
};

void main(List<String> args) {
  final mode = args.isEmpty ? 'check' : args.first;
  final dir = conformanceDir();
  final sketches =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.ino'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final expectedDir = Directory('${dir.path}/expected')..createSync();
  var failures = 0;
  final compileRows = <String>[];
  final hostRows = <String>[];
  for (final f in sketches) {
    final name = f.uri.pathSegments.last.replaceAll('.ino', '');
    final src = f.readAsStringSync();
    for (final board in boardsFor(name)) {
      final (out, _, _) = runConformance(name, src, board);
      final file = File('${expectedDir.path}/$name.${board.id}.txt');
      switch (mode) {
        case 'show':
          stdout.writeln('=== $name on ${board.id}\n$out');
        case 'write':
          file.writeAsStringSync(out);
        default:
          if (!file.existsSync() || file.readAsStringSync() != out) {
            failures++;
            stdout.writeln('MISMATCH interpreter $name on ${board.id}');
          }
      }
    }
    if (mode != 'check') continue;
    final fqbn = boardsFor(name).contains(Board.uno)
        ? 'arduino:avr:uno'
        : 'esp32:esp32:esp32';
    compileRows.add('$name ($fqbn): ${_arduinoCompile(name, src, fqbn)}');
    if (!_notHostCheckable.contains(name) &&
        !src.contains('#include') &&
        boardsFor(name).contains(Board.esp32)) {
      final want = File('${expectedDir.path}/$name.esp32.txt')
          .readAsStringSync();
      final got = _hostRun(name, src);
      final ok = got == want;
      if (!ok) failures++;
      hostRows.add(
        '$name: ${ok ? 'host build matches' : 'HOST MISMATCH\n--- host\n$got--- expected\n$want'}',
      );
    }
  }
  if (mode != 'check') return;
  stdout.writeln(
    '\narduino-cli compile (the Uno, or the ESP32 for sketches whose library is ESP32-only):',
  );
  compileRows.forEach(stdout.writeln);
  stdout.writeln('\n32-bit host build (clang wasm32 + node):');
  hostRows.forEach(stdout.writeln);
  final compileFails = compileRows.where((r) => r.contains('FAILED')).length;
  stdout.writeln(
    '\n${failures == 0 ? 'All checks pass' : '$failures check(s) failed'}; '
    '$compileFails sketch(es) do not compile with arduino-cli (see the reasons above).',
  );
  exit(failures == 0 ? 0 : 1);
}

final _work = Directory('${Directory.systemTemp.path}/omniden_interp_check')
  ..createSync(recursive: true);

String _arduinoCompile(String name, String src, String fqbn) {
  final sketchDir = Directory('${_work.path}/$name')
    ..createSync(recursive: true);
  File('${sketchDir.path}/$name.ino').writeAsStringSync(src);
  final r = Process.runSync('arduino-cli', [
    'compile',
    '--fqbn',
    fqbn,
    '--build-path',
    '${_work.path}/build_$name',
    sketchDir.path,
  ]);
  if (r.exitCode == 0) return 'compiles';
  final err = '${r.stdout}${r.stderr}';
  final missing = RegExp(r'fatal error: ([\w./]+): No such file')
      .firstMatch(err);
  if (missing != null) {
    return 'FAILED: ${missing.group(1)} is not installed for arduino-cli';
  }
  final first = err
      .split('\n')
      .firstWhere((l) => l.contains('error:'), orElse: () => err.trim());
  return 'FAILED: $first';
}

String _hostRun(String name, String src) {
  final tool = File(Platform.script.toFilePath()).parent.path;
  final host = '$tool/host';
  final cpp = File('${_work.path}/$name.host.cpp')
    ..writeAsStringSync(
      '#include "arduino_host.h"\n#line 1 "$name.ino"\n$src\n#include "arduino_host_main.h"\n',
    );
  final obj = '${_work.path}/$name.wasm';
  final c = Process.runSync('clang++', [
    '--target=wasm32',
    '-O1',
    '-std=gnu++17',
    '-fwrapv',
    '-funsigned-char',
    '-fno-builtin',
    '-fno-exceptions',
    '-fno-rtti',
    '-nostdlib',
    '-nostdinc++',
    '-Wno-everything',
    '-I',
    host,
    '-c',
    cpp.path,
    '-o',
    obj,
  ]);
  if (c.exitCode != 0) return 'host compile failed: ${c.stderr}';
  final r = Process.runSync('node', ['$host/run_host.mjs', obj]);
  if (r.exitCode != 0) return 'host run failed: ${r.stderr}';
  return (r.stdout as String).replaceAll('\r\n', '\n');
}
