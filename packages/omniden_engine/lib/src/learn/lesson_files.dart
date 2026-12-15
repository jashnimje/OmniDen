/// The lesson files: the ones built into the engine, and a `lessons/`
/// folder on disk for the tools and tests that work on the sources.
library;

import 'dart:io';

import 'built_in_lessons.g.dart';
import 'lesson.dart';

/// Files under `lessons/` that are part of a lesson. FORMAT.md and other
/// notes are left out.
bool isLessonFile(String path) {
  if (path == 'tracks.yaml') return true;
  final parts = path.split('/');
  if (parts.length < 3) return false;
  return const ['.md', '.yaml', '.ino', '.h', '.hex'].any(path.endsWith);
}

/// The lesson files in [dir], keyed by their path under it.
Map<String, String> lessonFilesIn(Directory dir) {
  final root = dir.absolute.path;
  final out = <String, String>{};
  for (final f in dir.listSync(recursive: true).whereType<File>()) {
    final path = f.absolute.path
        .substring(root.length + 1)
        .replaceAll(Platform.pathSeparator, '/');
    if (isLessonFile(path)) out[path] = f.readAsStringSync();
  }
  return out;
}

/// The lessons built into this engine.
final LessonSet builtInLessons = LessonSet.read(builtInLessonFiles);
