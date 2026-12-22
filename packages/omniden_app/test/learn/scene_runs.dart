import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/learn/built_in_lessons.g.dart';
import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';

import '../fake_engine.dart';

/// The built-in lessons, for scenes drawn from a lesson's own run.
final sceneLessons = LessonSet.read(builtInLessonFiles);

/// A scene drawn from a lesson's run, with the run the engine would give.
class SceneRun {
  SceneRun(this.lesson, this.line);

  final String lesson;
  final String line;

  Lesson get l => sceneLessons.byId[lesson]!;

  /// What `learn.trace` answers for [line] in [lesson], worked out by the
  /// engine's own trace, so the test draws the real run.
  late final Map<String, Object?> trace = () {
    final ask = lessonSceneTraceArgs(
      parseLessonSceneLine(line)!,
      board: l.board,
      circuit: l.circuit,
    )!;
    return {
      'ok': true,
      ...traceLessonPins(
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
      ),
    };
  }();

  /// [engine] answering `learn.trace` with the run.
  FakeEngine answer(FakeEngine engine) {
    final t = trace;
    engine.answerers['learn.trace'] = (_) => t;
    return engine;
  }
}

/// The three scenes drawn from a lesson's run, one per kind.
final sceneRuns = {
  'spi': SceneRun(
    'uno-20',
    '### Scene: spi (byte: 2, from_ms: 0, to_ms: 3500)',
  ),
  'ws2812': SceneRun(
    'esp32_s3_c3-03',
    '### Scene: ws2812 (pin: GPIO38, frame: 1)',
  ),
  'gatt': SceneRun('esp32-09', '### Scene: gatt'),
};
