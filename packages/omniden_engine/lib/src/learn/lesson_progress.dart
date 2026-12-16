/// What the learner has done in each lesson, kept in the engine database
/// for the whole home and carried in backups.
library;

import 'dart:convert';

import '../storage/database.dart';

/// One lesson's progress. Times are UTC ISO 8601 text, as the JSON keeps
/// them.
class LessonProgress {
  LessonProgress({
    this.started,
    this.simPassed,
    this.boardPassed,
    Map<int, String>? exercises,
    this.quizRight,
    this.quizOf,
    this.done,
    this.how,
    Map<String, String>? sketches,
  }) : exercises = exercises ?? {},
       sketches = sketches ?? {};

  factory LessonProgress.fromJson(Map<String, Object?> json) {
    final ex = json['exercises'];
    final quiz = json['quiz'];
    return LessonProgress(
      started: _text(json['started']),
      simPassed: _text(json['simPassed']),
      boardPassed: _text(json['boardPassed']),
      exercises: {
        if (ex is Map)
          for (final MapEntry(:key, :value) in ex.entries)
            if (int.tryParse('$key') case final n? when value is String)
              n: value,
      },
      quizRight: quiz is Map && quiz['right'] is int
          ? quiz['right'] as int
          : null,
      quizOf: quiz is Map && quiz['of'] is int ? quiz['of'] as int : null,
      done: _text(json['done']),
      how: _text(json['how']),
      sketches: {
        if (json['sketches'] case final Map mine)
          for (final MapEntry(:key, :value) in mine.entries)
            if (value is String && value.isNotEmpty) '$key': value,
      },
    );
  }

  static String? _text(Object? v) => v is String && v.isNotEmpty ? v : null;

  /// When the learner first ran a check.
  String? started;
  String? simPassed;
  String? boardPassed;

  /// When each exercise's check passed, by exercise number.
  final Map<int, String> exercises;
  int? quizRight;
  int? quizOf;
  String? done;

  /// How it was marked done: `done` by the learner, or `import` from a
  /// sketch folder they had already made.
  String? how;

  /// The learner's own copy of the code, kept until they put the lesson's
  /// back: [lessonSketch] for the Code section, and an exercise's number
  /// for its own.
  final Map<String, String> sketches;

  /// The key of the Code section's copy in [sketches].
  static const lessonSketch = 'lesson';

  /// This progress with [over], a backup's, merged over it: a step done in
  /// either stays done at the first time it was done, and [over]'s quiz
  /// score and code win where it has them.
  LessonProgress mergedWith(LessonProgress over) {
    String? first(String? a, String? b) =>
        a == null ? b : (b == null || a.compareTo(b) <= 0 ? a : b);
    final doneHere =
        done != null && (over.done == null || first(done, over.done) == done);
    final quizOver = over.quizRight != null && over.quizOf != null;
    return LessonProgress(
      started: first(started, over.started),
      simPassed: first(simPassed, over.simPassed),
      boardPassed: first(boardPassed, over.boardPassed),
      exercises: {
        ...exercises,
        for (final MapEntry(:key, :value) in over.exercises.entries)
          key: first(exercises[key], value)!,
      },
      quizRight: quizOver ? over.quizRight : quizRight,
      quizOf: quizOver ? over.quizOf : quizOf,
      done: first(done, over.done),
      how: doneHere ? how : over.how,
      sketches: {...sketches, ...over.sketches},
    );
  }

  /// `done`, `checked` (a check passed, not yet done), `started` or `new`.
  String get state => done != null
      ? 'done'
      : (simPassed != null || boardPassed != null)
      ? 'checked'
      : started != null
      ? 'started'
      : 'new';

  Map<String, Object?> toJson() => {
    'state': state,
    'started': ?started,
    'simPassed': ?simPassed,
    'boardPassed': ?boardPassed,
    if (exercises.isNotEmpty)
      'exercises': {
        for (final e
            in (exercises.entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key))))
          '${e.key}': e.value,
      },
    if (quizRight != null && quizOf != null)
      'quiz': {'right': quizRight, 'of': quizOf},
    'done': ?done,
    'how': ?how,
    if (sketches.isNotEmpty)
      'sketches': {
        for (final k in (sketches.keys.toList()..sort())) k: sketches[k],
      },
  };
}

/// The progress rows, by lesson id.
class LessonProgressStore {
  LessonProgressStore(this._db);

  final OmniDatabase _db;

  /// The row that holds the learner's parts, beside the lessons' rows. A
  /// lesson id never starts with `@`.
  static const kitRow = '@kit';

  Future<Map<String, LessonProgress>> all() async => {
    for (final r in await _db.select(_db.lessonProgressRecords).get())
      if (r.lessonId != kitRow) r.lessonId: _decode(r.progressJson),
  };

  /// The part kinds the learner has said they have, sorted.
  Future<List<String>> kit() async {
    final r = await (_db.select(
      _db.lessonProgressRecords,
    )..where((p) => p.lessonId.equals(kitRow))).getSingleOrNull();
    if (r == null) return const [];
    try {
      final v = jsonDecode(r.progressJson);
      if (v is Map && v['have'] is List) {
        return [for (final k in v['have'] as List) '$k']..sort();
      }
    } on FormatException {
      // A damaged row reads as no parts.
    }
    return const [];
  }

  Future<void> putKit(Iterable<String> have) => _db
      .into(_db.lessonProgressRecords)
      .insertOnConflictUpdate(
        LessonProgressRecordsCompanion.insert(
          lessonId: kitRow,
          progressJson: jsonEncode({'have': have.toSet().toList()..sort()}),
          updatedAt: DateTime.now().toUtc(),
        ),
      );

  Future<LessonProgress> get(String id) async {
    final r = await (_db.select(
      _db.lessonProgressRecords,
    )..where((p) => p.lessonId.equals(id))).getSingleOrNull();
    return r == null ? LessonProgress() : _decode(r.progressJson);
  }

  Future<void> put(String id, LessonProgress p) => _db
      .into(_db.lessonProgressRecords)
      .insertOnConflictUpdate(
        LessonProgressRecordsCompanion.insert(
          lessonId: id,
          progressJson: jsonEncode(p.toJson()..remove('state')),
          updatedAt: DateTime.now().toUtc(),
        ),
      );

  Future<int> clear() => _db.delete(_db.lessonProgressRecords).go();

  static LessonProgress _decode(String json) {
    try {
      final v = jsonDecode(json);
      if (v is Map) return LessonProgress.fromJson(v.cast<String, Object?>());
    } on FormatException {
      // A damaged row reads as no progress rather than stopping the list.
    }
    return LessonProgress();
  }
}
