/// The lessons as the screens read them: every call goes through the
/// engine's `learn.*` commands (the same ones `omni learn` sends), and these
/// classes only name the fields of the replies.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/catalog_calls.dart' show SupportAnswer;
import '../../api/learn_calls.dart';
import '../../state/providers.dart';
import '../simulator/sim_host.dart';

/// Where a lesson's and a sample's simulators run: a session in the
/// engine the app reaches, or on the test's own isolate when a test
/// overrides it with [LocalSimHost.new].
final learnSimHostProvider = Provider<SimHostFactory>(
  (ref) =>
      (source) => SessionSimHost(ref.read(engineConnectionProvider), source),
);

/// A reply that was not ok, in plain words.
class LearnFailure implements Exception {
  const LearnFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

Future<Json> _call(Ref ref, String command, Json args) async {
  final r = await ref.read(engineClientProvider).call(command, args);
  if (r['ok'] != true) throw LearnFailure(errorMessage(r));
  return r;
}

/// Every track with its lessons and their state, and the lesson to do next.
final learnListProvider = FutureProvider.autoDispose<LearnList>(
  (ref) async => LearnList(await _call(ref, LearnCalls.list, const {})),
);

/// One whole lesson, its track and the learner's progress.
final lessonProvider = FutureProvider.autoDispose.family<LessonView, String>(
  (ref, id) async => LessonView(
    await _call(ref, LearnCalls.show, {'id': id, 'program': true}),
  ),
);

/// A lesson's wiring, or one exercise's when it changes the circuit.
final lessonWiringProvider = FutureProvider.autoDispose
    .family<LessonWiring, ({String id, int? exercise})>(
      (ref, key) async => LessonWiring(
        await _call(
          ref,
          LearnCalls.wiring,
          LearnCalls.wiringArgs(key.id, exercise: key.exercise),
        ),
      ),
    );

/// The reply to `learn.list`.
class LearnList {
  LearnList(this.json);

  final Json json;

  List<TrackView> get tracks => [
    for (final t in json['tracks'] as List? ?? const [])
      TrackView((t as Map).cast<String, Object?>()),
  ];

  /// The id of the first lesson not done, or null when all are.
  String? get next => json['next'] as String?;

  LessonSummary? get nextLesson => switch (next) {
    final id? => lessonById(id),
    null => null,
  };

  TrackView? track(String id) => tracks.where((t) => t.id == id).firstOrNull;

  LessonSummary? lessonById(String id) {
    for (final t in tracks) {
      for (final l in t.lessons) {
        if (l.id == id) return l;
      }
    }
    return null;
  }
}

/// One track in `learn.list`.
class TrackView {
  TrackView(this.json);

  final Json json;

  String get id => '${json['id']}';
  String get title => '${json['title']}';
  String get summary => '${json['summary'] ?? ''}';
  int get done => (json['done'] as num?)?.toInt() ?? 0;
  int get of => (json['of'] as num?)?.toInt() ?? lessons.length;

  /// The tracks to take first, by id.
  List<String> get after => [
    for (final a in json['after'] as List? ?? []) '$a',
  ];

  List<LessonSummary> get lessons => [
    for (final l in json['lessons'] as List? ?? const [])
      LessonSummary((l as Map).cast<String, Object?>()),
  ];

  /// The first lesson of this track not done yet.
  LessonSummary? get next => lessons.where((l) => !l.isDone).firstOrNull;
}

/// A lesson as `learn.list` and `learn.next` give it.
class LessonSummary {
  LessonSummary(this.json);

  final Json json;

  String get id => '${json['id']}';
  String get track => '${json['track']}';
  int get number => (json['number'] as num?)?.toInt() ?? 0;
  String get title => '${json['title']}';
  String get goal => '${json['goal'] ?? ''}';

  /// `done`, `checked`, `started` or `new`.
  String get state => '${json['state'] ?? 'new'}';
  bool get isDone => state == 'done';
  bool get simulates => json['simulates'] != false;
  List<String> get needs => [
    for (final n in json['needs'] as List? ?? []) '$n',
  ];
}

/// One part of a lesson, with whether the learner has it.
class LessonPartView {
  LessonPartView(this.json);

  final Json json;

  String get name => '${json['name']}';
  String? get kind => json['kind'] as String?;
  int get count => (json['count'] as num?)?.toInt() ?? 1;

  /// True or false for a part the simulator knows, null for one it does
  /// not (a jumper wire, the USB cable).
  bool? get have => json['have'] as bool?;
}

/// One exercise of Try it.
class ExerciseView {
  ExerciseView(this.json);

  final Json json;

  int get number => (json['number'] as num?)?.toInt() ?? 0;
  String get title => '${json['title']}';
  String get task => '${json['task'] ?? ''}';
  String get hint => '${json['hint'] ?? ''}';

  /// The exercise's own circuit, when it changes the lesson's.
  String? get circuit => json['circuit'] as String?;

  /// Whether the answer changes the code, not only the wiring.
  bool get changesCode => json['changesCode'] != false;
  Json get check => (json['check'] as Map? ?? const {}).cast<String, Object?>();
}

/// One quiz question, without its answer.
class QuizView {
  QuizView(this.json);

  final Json json;

  String get question => '${json['question']}';
  List<String> get choices => [
    for (final c in json['choices'] as List? ?? const []) '$c',
  ];
}

/// The reply to `learn.show`.
class LessonView {
  LessonView(this.json);

  final Json json;

  Json get lesson => (json['lesson'] as Map).cast<String, Object?>();
  Json get progress =>
      (json['progress'] as Map? ?? const {}).cast<String, Object?>();
  Json get trackJson =>
      (json['track'] as Map? ?? const {}).cast<String, Object?>();

  String get id => '${lesson['id']}';
  String get title => '${lesson['title']}';
  String get goal => '${lesson['goal'] ?? ''}';
  String get board => '${lesson['board'] ?? 'uno'}';
  int get number => (lesson['number'] as num?)?.toInt() ?? 0;
  String get trackTitle => '${trackJson['title'] ?? lesson['track']}';
  String? get safety => lesson['safety'] as String?;
  String? get datasheet => lesson['datasheet'] as String?;
  String get circuit => '${lesson['circuit']}';
  String get sketch => '${lesson['sketch']}';
  String? get next => lesson['next'] as String?;

  /// Whether the Build step can put this lesson on the real board from the
  /// device running the engine, as `learn.show` answers: the board, this
  /// device and the lesson's own built program. Allowed when an older
  /// engine does not say.
  SupportAnswer get install => switch (lesson['install']) {
    final Map m => SupportAnswer.fromJson(m),
    _ => const SupportAnswer.yes(),
  };
  bool get simulates => lesson['simulates'] != false;
  List<String> get needs => [
    for (final n in lesson['needs'] as List? ?? const []) '$n',
  ];

  /// The parts the simulator lacks, by the names the lesson gives them.
  String get lacks => [
    for (final n in lesson['lacks'] as List? ?? lesson['needs'] as List? ?? [])
      '$n',
  ].join(' and ');

  /// The lesson to go on to, from `learn.show`.
  String? get after => json['after'] as String? ?? next;

  /// The learner's own copy of the Code section's sketch, or of exercise
  /// [exercise]'s, kept by `learn.sketch`.
  String? mySketch({int? exercise}) =>
      (progress['sketches'] as Map?)?['${exercise ?? 'lesson'}'] as String?;

  /// The quiz score from the last time it was marked, such as (2, 3).
  (int, int)? get quizScore => switch (progress['quiz']) {
    {'right': final int right, 'of': final int of} => (right, of),
    _ => null,
  };
  String get checkKind => '${lesson['check'] ?? ''}';
  Json get check =>
      (lesson['checkDetail'] as Map? ?? const {}).cast<String, Object?>();

  /// The markdown of each section, by its title.
  Map<String, String> get sections => {
    for (final s in lesson['sections'] as List? ?? const [])
      '${(s as Map)['title']}': '${s['markdown']}',
  };

  List<LessonPartView> get parts => [
    for (final p in lesson['parts'] as List? ?? const [])
      LessonPartView((p as Map).cast<String, Object?>()),
  ];

  List<ExerciseView> get exercises => [
    for (final e in lesson['exercises'] as List? ?? const [])
      ExerciseView((e as Map).cast<String, Object?>()),
  ];

  List<QuizView> get quiz => [
    for (final q in lesson['quiz'] as List? ?? const [])
      QuizView((q as Map).cast<String, Object?>()),
  ];

  String get state => '${progress['state'] ?? 'new'}';
  bool get isDone => state == 'done';
  bool get simPassed => progress['simPassed'] != null;
  bool get boardPassed => progress['boardPassed'] != null;

  /// The exercises whose check has passed, by number.
  Set<int> get exercisesPassed => {
    for (final k in (progress['exercises'] as Map? ?? const {}).keys)
      ?int.tryParse('$k'),
  };
}

/// One step of the wiring: the run in plain words and the pins it joins.
class WireStepView {
  WireStepView(this.json);

  final Json json;

  String get line => '${json['line']}';
  List<String> get pins => [for (final p in json['pins'] as List? ?? []) '$p'];
}

/// The reply to `learn.wiring`.
class LessonWiring {
  LessonWiring(this.json);

  final Json json;

  List<WireStepView> get steps => [
    for (final s in json['steps'] as List? ?? const [])
      WireStepView((s as Map).cast<String, Object?>()),
  ];

  /// Wiring dangers before anything runs, in plain words.
  List<String> get problems => [
    for (final p in json['problems'] as List? ?? const [])
      '${(p as Map)['message']}',
  ];
}

/// A check's result from `learn.verify`.
class CheckView {
  CheckView(this.json);

  /// The whole reply.
  final Json json;

  Json get result =>
      (json['result'] as Map? ?? const {}).cast<String, Object?>();

  /// True or false, or null when it could not run here.
  bool? get passed => LearnCalls.passed(json);

  /// Why it did not run here, or what the learner is to do.
  String? get skipped => result['skipped'] as String?;
  List<String> get todo => [
    for (final t in result['todo'] as List? ?? []) '$t',
  ];

  /// Each expectation: what was wanted, whether it held, what happened.
  List<({String want, bool ok, String got})> get lines => [
    for (final e in result['expect'] as List? ?? const [])
      (want: '${(e as Map)['want']}', ok: e['ok'] == true, got: '${e['got']}'),
  ];

  /// Why an edited sketch could not run, with where.
  Json? get sketchError =>
      (result['sketchError'] as Map?)?.cast<String, Object?>();
}
