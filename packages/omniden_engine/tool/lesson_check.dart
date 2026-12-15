import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:omniden_engine/src/learn/lesson_validate.dart';

/// Validates the lessons in the repo's `lessons/` folder and runs every
/// check in the simulator: each lesson's check against its sketch, and each
/// exercise's check against its answer. For writing lessons; the tests run
/// the same over the built-in copy.
///
/// Run from `packages/omniden_engine`:
///
///     dart run tool/lesson_check.dart [--only TEXT] [--verbose]
///
/// `--only` keeps the lessons whose folder holds TEXT. `--verbose` prints
/// every expectation and the serial output.
void main(List<String> args) {
  final i = args.indexOf('--only');
  final only = i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  final verbose = args.contains('--verbose');
  final set = LessonSet.read(lessonFilesIn(Directory('../../lessons')));
  var bad = 0;
  final issues = validateLessons(set);
  for (final issue in issues) {
    if (only != null && !issue.path.contains(only)) continue;
    stdout.writeln('INVALID $issue');
    bad++;
  }
  for (final l in set.lessons) {
    if (only != null && !l.folder.contains(only)) continue;
    void report(String name, LessonCheck check, String circuit, String? hex) {
      if (!l.simulates) {
        stdout.writeln('SKIP    $name: needs ${l.needs.join(', ')}');
        return;
      }
      if (hex == null) {
        stdout.writeln('NOHEX   $name');
        bad++;
        return;
      }
      final CheckResult r;
      try {
        r = runCheckInSimulator(check, circuit: circuit, hex: hex);
      } on Object catch (e) {
        stdout.writeln('ERROR   $name: $e');
        bad++;
        return;
      }
      final word = switch (r.passed) {
        true => 'PASS   ',
        false => 'FAIL   ',
        null => 'MANUAL ',
      };
      if (r.passed == false) bad++;
      stdout.writeln('$word $name (${check.kind}, ${r.ranMs} ms)');
      if (verbose || r.passed == false) {
        for (final line in r.lines) {
          stdout.writeln(
            '          ${line.ok ? 'ok ' : 'NO '} ${line.want}: ${line.got}',
          );
        }
        for (final p in r.problems) {
          stdout.writeln(
            '          problem ${p.severity.name} ${p.code}: ${p.message}',
          );
        }
        if (verbose && r.serial.isNotEmpty) {
          final text = r.serial.length > 1500
              ? '${r.serial.substring(0, 1500)}...'
              : r.serial;
          stdout.writeln('          serial: ${jsonEncode(text)}');
        }
      }
    }

    report(l.id, l.check, l.circuit, l.hex);
    for (final e in l.exercises) {
      report(
        '${l.id} exercise ${e.number}',
        e.check,
        e.circuit ?? l.circuit,
        e.answerHex,
      );
    }
  }
  stdout.writeln(
    bad == 0 ? 'All good: ${set.lessons.length} lessons.' : '$bad problems.',
  );
  if (bad > 0) exitCode = 1;
}
