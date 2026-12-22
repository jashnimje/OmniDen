import 'engine_calls.dart' show Json;

/// The calls for the lessons, with their argument shapes, so a change in
/// shape is made here only. Each follows the engine's handler of the same
/// name in `learn_commands.dart`, and `omni learn` sends the same.
abstract final class LearnCalls {
  /// `{track?}`: every track and its lessons with their state, and `next`.
  static const list = 'learn.list';

  /// `{id, answers?, program?}`: a whole lesson, its track and its
  /// progress; `program` adds the compiled program the simulator runs.
  static const show = 'learn.show';

  /// `{id, exercise?}`: the connections in plain words, the wiring steps
  /// (`[{line, pins}]`), the circuit and any wiring danger.
  static const wiring = 'learn.wiring';

  /// `{id, port, exercise?}`: writes the lesson's program to the board.
  static const flash = 'learn.flash';

  /// `{id, exercise?, hex?, source?, port?, baud?, seconds?, reading?,
  /// seen?}`: runs the check in the simulator, on an edited sketch's
  /// [source] through the offline interpreter, or on the board.
  static const verify = 'learn.verify';

  /// `{id, quiz?}`: marks the lesson done, scoring the quiz.
  static const done = 'learn.done';

  /// `{track?}`: the first lesson not done.
  static const next = 'learn.next';

  /// `{have?, missing?}`: the part kinds the learner has.
  static const kit = 'learn.kit';

  /// `{id, exercise?, source?}`: keeps the learner's own copy of the code,
  /// or with no [source] puts the lesson's back.
  static const sketch = 'learn.sketch';

  /// `{id, pins, exercise?, from_ms?, to_ms?}`: the level changes on
  /// board [pins] while the lesson runs the way its check does, from the
  /// simulator's pin history, for a timing scene.
  static const trace = 'learn.trace';

  /// `{}`, `{id}` or `{kind, args?, board?, values?}`: the scene kinds, a
  /// lesson's scenes, or what one scene draws.
  static const scene = 'learn.scene';

  static Json traceArgs(
    String id, {
    required List<String> pins,
    int? exercise,
    int? fromMs,
    int? toMs,
  }) => {
    'id': id,
    'pins': pins,
    'exercise': ?exercise,
    'from_ms': ?fromMs,
    'to_ms': ?toMs,
  };

  /// What a scene asks `learn.trace` for, from the engine's
  /// `lessonSceneTraceArgs`: its pins and window, an SPI byte, LED frames
  /// or the GATT table.
  static Json sceneTraceArgs(String id, Json ask) => {'id': id, ...ask};

  static Json sketchArgs(String id, {int? exercise, String? source}) => {
    'id': id,
    'exercise': ?exercise,
    'source': ?source,
  };

  static Json wiringArgs(String id, {int? exercise}) => {
    'id': id,
    'exercise': ?exercise,
  };

  static Json kitArgs({List<String>? have, List<String>? missing}) => {
    'have': ?have,
    'missing': ?missing,
  };

  static Json verifyArgs(
    String id, {
    int? exercise,
    String? hex,
    String? source,
    String? port,
    num? reading,
    bool? seen,
  }) => {
    'id': id,
    'exercise': ?exercise,
    'hex': ?hex,
    'source': ?source,
    'port': ?port,
    'reading': ?reading,
    'seen': ?seen,
  };

  static Json doneArgs(String id, {List<int>? quiz}) => {
    'id': id,
    'quiz': ?quiz,
  };

  /// Whether a `learn.verify` reply's check passed: true, false, or null
  /// when it could not run there or waits on the learner.
  static bool? passed(Json verify) {
    final result = verify['result'];
    return result is Map ? result['passed'] as bool? : null;
  }
}
