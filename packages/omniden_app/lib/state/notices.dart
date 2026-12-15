import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// The Home notices put away with Not now, kept on this phone only: they
/// say what this phone shows, and the state they name stays in Settings.
abstract interface class NoticeStore {
  Future<Set<String>> read();
  Future<void> write(Set<String> putAway);
}

/// A small JSON file next to the app's own data. Where it cannot be read
/// (tests, a first launch) no notice is put away.
class FileNoticeStore implements NoticeStore {
  const FileNoticeStore();

  Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/notices_put_away.json',
  );

  @override
  Future<Set<String>> read() async {
    try {
      final json = jsonDecode(await (await _file()).readAsString());
      return json is Map && json['putAway'] is List
          ? {...(json['putAway'] as List).whereType<String>()}
          : {};
    } on Object {
      return {};
    }
  }

  @override
  Future<void> write(Set<String> putAway) async {
    try {
      await (await _file()).writeAsString(
        jsonEncode({'putAway': putAway.toList()..sort()}),
      );
    } on Object {
      // Kept for this session only: the next launch shows it again.
    }
  }
}

/// Holds the notices in memory, for tests.
class MemoryNoticeStore implements NoticeStore {
  MemoryNoticeStore([Set<String>? saved]) : saved = saved ?? {};

  Set<String> saved;

  @override
  Future<Set<String>> read() async => {...saved};

  @override
  Future<void> write(Set<String> putAway) async => saved = {...putAway};
}

final noticeStoreProvider = Provider<NoticeStore>(
  (ref) => const FileNoticeStore(),
);

/// The ids of the Home notices put away with Not now.
class PutAwayNotices extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() => ref.watch(noticeStoreProvider).read();

  /// Puts notice [id] away now, and keeps it put away.
  Future<void> putAway(String id) async {
    final next = {...state.value ?? const <String>{}, id};
    state = AsyncData(next);
    await ref.read(noticeStoreProvider).write(next);
  }
}

final putAwayNoticesProvider =
    AsyncNotifierProvider<PutAwayNotices, Set<String>>(PutAwayNotices.new);
