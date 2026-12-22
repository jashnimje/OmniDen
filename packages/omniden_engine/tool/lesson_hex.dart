import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart' show builtInCatalog;
import 'package:omniden_sim/omniden_sim.dart' show boardById;

/// Compiles every lesson sketch and exercise answer under `lessons/` with
/// arduino-cli, to the Intel HEX the simulator runs and the flasher writes,
/// stored beside each sketch as `sketch.hex` or `answer.hex`.
///
/// Run from `packages/omniden_engine`:
///
///     dart run tool/lesson_hex.dart [--check] [--only TEXT] [--install-libs]
///
/// `--check` compiles to a scratch folder and fails when a checked-in hex is
/// missing or differs, which is what CI runs. `--only` keeps the sketches
/// whose path holds TEXT. `--install-libs` installs the pinned libraries
/// first. The boards and the core come from the catalogue: each board whose
/// file puts it in the lesson builds, at the AVR core version its build
/// entry pins, because another core version compiles to other bytes.
const lessonsDir = '../../lessons';
final _avr = builtInCatalog.board('uno').toolchains.arduino!;
final avrCore = _avr.package;
final avrCoreVersion = _avr.version;

/// The libraries lesson sketches include, at the versions their hex was
/// built with.
const pinnedLibraries = ['LiquidCrystal I2C@1.1.2', 'Servo@1.3.0'];

/// The build target of each lesson board.
final _fqbn = {
  for (final b in builtInCatalog.boards)
    if (b.release.lessons) b.id: b.toolchains.arduino!.fqbn,
};

Future<void> main(List<String> args) async {
  final check = args.contains('--check');
  final i = args.indexOf('--only');
  final only = i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  if (args.contains('--install-libs')) {
    final r = await Process.run('arduino-cli', [
      'lib',
      'install',
      ...pinnedLibraries,
    ]);
    stdout.write(r.stdout);
    if (r.exitCode != 0) {
      stderr.write(r.stderr);
      exit(1);
    }
  }
  final core = await Process.run('arduino-cli', ['core', 'list']);
  final line = '${core.stdout}'
      .split('\n')
      .where((l) => l.startsWith('$avrCore '))
      .firstOrNull;
  if (line == null || !line.split(RegExp(r'\s+')).contains(avrCoreVersion)) {
    stderr.writeln(
      'Needs $avrCore $avrCoreVersion: arduino-cli core install '
      '$avrCore@$avrCoreVersion',
    );
    exit(1);
  }
  final jobs = <_Job>[];
  for (final lesson in Directory(lessonsDir).listSync(recursive: true)) {
    if (lesson is! File || !lesson.path.endsWith('/lesson.md')) continue;
    final dir = lesson.parent.path;
    final board = RegExp(
      r'^board:\s*(\S+)\s*$',
      multiLine: true,
    ).firstMatch(lesson.readAsStringSync())?.group(1);
    final fqbn = _fqbn[board];
    // A board with no chip model runs its lessons on the interpreter, from
    // the source, so there is nothing to compile.
    if (fqbn == null &&
        board != null &&
        boardById(board)?.hasChipModel == false) {
      continue;
    }
    if (fqbn == null) {
      stderr.writeln('$dir: no compiler set up for board "$board"');
      exitCode = 1;
      continue;
    }
    final sketches = [
      '$dir/sketch',
      if (Directory('$dir/exercises').existsSync())
        for (final e in Directory('$dir/exercises').listSync())
          if (e is Directory && Directory('${e.path}/answer').existsSync())
            '${e.path}/answer',
    ];
    for (final s in sketches) {
      if (only == null || s.contains(only)) jobs.add(_Job(s, fqbn));
    }
  }
  jobs.sort((a, b) => a.dir.compareTo(b.dir));
  final scratch = Directory.systemTemp.createTempSync('omniden-lesson-hex');
  var failed = 0, stale = 0, written = 0;
  // A few at once: each compile is one process, mostly waiting on disk.
  for (var start = 0; start < jobs.length; start += 4) {
    final batch = jobs.skip(start).take(4).toList();
    final results = await Future.wait([
      for (final j in batch) j.compile(scratch),
    ]);
    for (final (j, hex) in [
      for (var k = 0; k < batch.length; k++) (batch[k], results[k]),
    ]) {
      final name = j.dir.split('/').last;
      final rel = j.dir.substring(lessonsDir.length + 1);
      if (hex == null) {
        failed++;
        continue;
      }
      final target = File('${j.dir}/$name.hex');
      if (check) {
        final now = target.existsSync() ? target.readAsStringSync() : null;
        if (now != hex) {
          stale++;
          stderr.writeln(
            now == null ? '$rel: no $name.hex' : '$rel: $name.hex is stale',
          );
        }
      } else {
        if (!target.existsSync() || target.readAsStringSync() != hex) {
          target.writeAsStringSync(hex);
          written++;
          stdout.writeln('wrote $rel/$name.hex');
        }
      }
    }
  }
  stdout.writeln(
    '${jobs.length} sketches: $failed failed to compile'
    '${check ? ', $stale stale' : ', $written written'}',
  );
  if (failed > 0 || stale > 0) {
    if (check && stale > 0) {
      stderr.writeln('Run: dart run tool/lesson_hex.dart');
    }
    exit(1);
  }
}

class _Job {
  _Job(this.dir, this.fqbn);

  final String dir;
  final String fqbn;

  Future<String?> compile(Directory scratch) async {
    final rel = dir.substring(lessonsDir.length + 1);
    final build = '${scratch.path}/${rel.replaceAll('/', '_')}';
    final name = dir.split('/').last;
    final r = await Process.run('arduino-cli', [
      'compile',
      '--fqbn',
      fqbn,
      '--build-path',
      build,
      '--output-dir',
      '$build/out',
      dir,
    ]);
    if (r.exitCode != 0) {
      stderr.writeln('$rel does not compile:\n${r.stdout}${r.stderr}');
      return null;
    }
    final hex = File('$build/out/$name.ino.hex');
    if (!hex.existsSync()) {
      stderr.writeln('$rel: arduino-cli wrote no $name.ino.hex');
      return null;
    }
    return hex.readAsStringSync().replaceAll('\r\n', '\n');
  }
}
