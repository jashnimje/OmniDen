import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/learn/lesson_progress.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('omni_lesson_progress');
    file = File('${dir.path}/omniden.sqlite');
  });

  tearDown(() => dir.delete(recursive: true));

  test('a version 8 database gains the lesson progress table', () async {
    // Today's schema without the progress table, at user_version 8, as a
    // phone on the last release has it.
    final created = OmniDatabase.file(file);
    await created.customSelect('SELECT 1').get();
    await created.close();
    final v8 = sqlite3.open(file.path);
    v8.execute('DROP TABLE lesson_progress_records');
    v8.execute('PRAGMA user_version = 8');
    v8.close();

    final db = OmniDatabase.file(file);
    addTearDown(db.close);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 11);
    final store = LessonProgressStore(db);
    expect(await store.all(), isEmpty);
    await store.put(
      'uno-06',
      LessonProgress(
        simPassed: '2026-12-08T10:00:00.000Z',
        exercises: {2: 'x'},
      ),
    );
    final back = await store.get('uno-06');
    expect(back.state, 'checked');
    expect(back.exercises, {2: 'x'});
  });

  test('progress reads its state from what was done', () {
    expect(LessonProgress().state, 'new');
    expect(LessonProgress(started: 't').state, 'started');
    expect(LessonProgress(boardPassed: 't').state, 'checked');
    expect(LessonProgress(simPassed: 't', done: 't').state, 'done');
    final json = LessonProgress(
      started: 'a',
      quizRight: 2,
      quizOf: 3,
      done: 'b',
      how: 'import',
    ).toJson();
    expect(json, {
      'state': 'done',
      'started': 'a',
      'quiz': {'right': 2, 'of': 3},
      'done': 'b',
      'how': 'import',
    });
    expect(LessonProgress.fromJson(json).toJson(), json);
  });
}
