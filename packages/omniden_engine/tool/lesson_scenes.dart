import 'dart:io';

import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:omniden_engine/src/learn/scenes.dart';

/// Prints every scene the lessons place, with what each draws: its
/// readouts and the sentence a screen reader hears, so a writer can check
/// the numbers against the lesson's text. A timing scene runs the lesson
/// for its pin history. A line written wrong prints its problem.
///
/// Run from `packages/omniden_engine`:
///
///     dart run tool/lesson_scenes.dart [--only TEXT]
void main(List<String> args) {
  final i = args.indexOf('--only');
  final only = i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  final set = LessonSet.read(lessonFilesIn(Directory('../../lessons')));
  var count = 0;
  var bad = 0;
  for (final l in set.lessons) {
    if (only != null && !l.folder.contains(only)) continue;
    for (final MapEntry(key: section, value: md) in l.sections.entries) {
      for (final line in lessonSceneLinesIn(md)) {
        count++;
        stdout.writeln('${l.id} $section: $line');
        final problems = lessonSceneLineProblems(
          line,
          board: l.board,
          circuit: l.circuit,
        );
        final spec = parseLessonSceneLine(line);
        if (problems.isNotEmpty || spec == null) {
          bad++;
          for (final p in problems) {
            stdout.writeln('    PROBLEM $p');
          }
          continue;
        }
        Map<String, Object?>? trace;
        final ask = lessonSceneTraceArgs(
          spec,
          board: l.board,
          circuit: l.circuit,
        );
        if (ask != null) {
          trace = traceLessonPins(
            l.check,
            circuit: l.circuit,
            hex: l.hex,
            source: l.sketch,
            pins: [for (final p in ask['pins'] as List) '$p'],
            fromMs: ask['from_ms'] as int? ?? 0,
            toMs: ask['to_ms'] as int? ?? 2000,
            spi: ask['spi'] as int?,
            frames: ask['frames'] == true,
            ble: ask['ble'] == true,
          );
        }
        final m = lessonSceneModel(
          spec,
          board: l.board,
          circuit: l.circuit,
          lessonTrace: trace,
        );
        // A scene drawn from the run can only find its byte or frame once
        // the lesson has run.
        if (m['problem'] case final String why) {
          bad++;
          stdout.writeln('    PROBLEM $why');
          continue;
        }
        for (final r in m['readouts'] as List? ?? const []) {
          stdout.writeln('    ${(r as Map)['label']}: ${r['text']}');
        }
        if (m['sum'] case final String sum) stdout.writeln('    $sum');
        stdout.writeln('    says: ${m['describe']}');
      }
    }
  }
  stdout.writeln(
    bad == 0
        ? '$count scenes, all good.'
        : '$bad of $count scenes have problems.',
  );
  if (bad > 0) exitCode = 1;
}
