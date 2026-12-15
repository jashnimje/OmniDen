import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// What kind of thing was opened: a device or a scene.
enum RecentKind { device, scene }

/// One thing opened lately.
typedef RecentItem = ({RecentKind kind, String id});

/// What search shows before anything is typed: the last searches, newest
/// first, and the devices and scenes opened lately, newest first.
class Recents {
  const Recents({this.searches = const [], this.opened = const []});

  /// How many of each are kept.
  static const keep = 5;

  final List<String> searches;
  final List<RecentItem> opened;

  /// [text] as the newest search, once, in any case.
  Recents withSearch(String text) {
    final t = text.trim();
    if (t.isEmpty) return this;
    return Recents(
      searches: [
        t,
        for (final s in searches)
          if (s.toLowerCase() != t.toLowerCase()) s,
      ].take(keep).toList(),
      opened: opened,
    );
  }

  /// [item] as the newest thing opened, once.
  Recents withOpened(RecentItem item) => Recents(
    searches: searches,
    opened: [
      item,
      for (final o in opened)
        if (o != item) o,
    ].take(keep).toList(),
  );

  Recents withoutSearches() => Recents(opened: opened);

  Map<String, Object?> toJson() => {
    'searches': searches,
    'opened': [
      for (final o in opened) {'kind': o.kind.name, 'id': o.id},
    ],
  };

  static Recents fromJson(Map<String, Object?> json) => Recents(
    searches: [
      for (final s in json['searches'] as List? ?? const [])
        if (s is String && s.trim().isNotEmpty) s,
    ].take(keep).toList(),
    opened: [
      for (final o in json['opened'] as List? ?? const [])
        if (o is Map && o['id'] is String)
          if (RecentKind.values.where((k) => k.name == o['kind']).firstOrNull
              case final kind?)
            (kind: kind, id: o['id'] as String),
    ].take(keep).toList(),
  );
}

abstract interface class RecentsStore {
  Future<Recents> read();
  Future<void> write(Recents recents);
}

/// A small JSON file next to the app's own data. Where it cannot be read
/// (tests, a first launch) nothing is recent yet.
class FileRecentsStore implements RecentsStore {
  const FileRecentsStore();

  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/recents.json');

  @override
  Future<Recents> read() async {
    try {
      final json = jsonDecode(await (await _file()).readAsString());
      return json is Map
          ? Recents.fromJson(Map<String, Object?>.from(json))
          : const Recents();
    } on Object {
      return const Recents();
    }
  }

  @override
  Future<void> write(Recents recents) async {
    try {
      await (await _file()).writeAsString(jsonEncode(recents.toJson()));
    } on Object {
      return;
    }
  }
}

/// Keeps them in memory: tests, and phones that cannot write files.
class MemoryRecentsStore implements RecentsStore {
  MemoryRecentsStore([this.saved = const Recents()]);

  Recents saved;

  @override
  Future<Recents> read() async => saved;

  @override
  Future<void> write(Recents recents) async => saved = recents;
}

final recentsStoreProvider = Provider<RecentsStore>(
  (ref) => const FileRecentsStore(),
);

class RecentsNotifier extends AsyncNotifier<Recents> {
  @override
  Future<Recents> build() => ref.watch(recentsStoreProvider).read();

  Future<void> _change(Recents Function(Recents) change) async {
    final next = change(state.value ?? await future);
    state = AsyncData(next);
    await ref.read(recentsStoreProvider).write(next);
  }

  Future<void> searched(String text) => _change((r) => r.withSearch(text));

  Future<void> opened(RecentKind kind, String id) =>
      _change((r) => r.withOpened((kind: kind, id: id)));

  Future<void> clearSearches() => _change((r) => r.withoutSearches());
}

final recentsProvider = AsyncNotifierProvider<RecentsNotifier, Recents>(
  RecentsNotifier.new,
);

/// Notes that [id] was opened, from any page that opens it. Outside the
/// app's provider scope (a widget shown on its own) it does nothing.
void noteOpened(BuildContext context, RecentKind kind, String id) {
  final ProviderContainer container;
  try {
    container = ProviderScope.containerOf(context, listen: false);
  } on Object {
    return;
  }
  unawaited(container.read(recentsProvider.notifier).opened(kind, id));
}
