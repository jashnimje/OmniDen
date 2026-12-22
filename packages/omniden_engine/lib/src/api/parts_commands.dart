import '../learn/lesson.dart';
import '../learn/lesson_files.dart';
import '../projects/my_parts.dart';
import 'api_error.dart';
import 'command_args.dart';
import 'engine_core.dart';

/// `parts.*`: My parts, the one list of parts the home has on hand, with
/// how many, the price and the supplier. The lessons mark their parts as
/// had from it, and every project reads Have and Need from it.
class PartsCommands {
  PartsCommands(this._core, {LessonSet? lessons})
    : lessons = lessons ?? builtInLessons;

  final EngineCore _core;
  final LessonSet lessons;

  late final store = PartStore(_core.db);

  Map<String, CommandHandler> get commands => {
    'parts.list': list,
    'parts.kinds': kinds,
    'parts.set': set,
    'parts.remove': remove,
  };

  late final Map<String, PartKindInfo> _known = {
    for (final k in knownPartKinds(lessons)) k.kind: k,
  };

  /// The name a part reads as: its own, the catalogue's, or its kind.
  String nameOf(String kind, {String? own}) =>
      own ?? _known[kind]?.name ?? kind;

  /// Whether [kind] is one a parts list can hold.
  bool isKnown(String kind) =>
      _known.containsKey(kind) || kind.startsWith(customPartPrefix);

  /// The kind [args] names: `kind`, or a `name` of the maker's own.
  String kindOf(Map<String, Object?> args) {
    final kind = optStringArg(args, 'kind');
    if (kind != null) {
      if (!isKnown(kind)) {
        throw ApiError(
          'not_found',
          'no part kind $kind. omni parts kinds lists them, or give --name '
              'for a part of your own',
        );
      }
      return kind;
    }
    final name = optStringArg(args, 'name');
    if (name == null || name.trim().isEmpty) {
      throw ApiError('invalid', 'kind or name is required');
    }
    return customPartKind(name);
  }

  Map<String, Object?> itemJson(StockItem s) =>
      s.toJson(displayName: nameOf(s.kind, own: s.name));

  /// `{}`: every part on the list, with its count, price and supplier, and
  /// the value of what is on hand where the prices are known.
  Future<Map<String, Object?>> list(Map<String, Object?> args) async {
    final items = await store.all();
    var value = 0.0;
    for (final s in items) {
      if (s.price != null) value += s.price! * s.count;
    }
    return {
      'parts': [for (final s in items) itemJson(s)],
      'kinds': items.where((s) => s.count > 0).length,
      'value': double.parse(value.toStringAsFixed(2)),
    };
  }

  /// `{}`: every part kind a list can name, the simulator's parts and the
  /// boards first.
  Future<Map<String, Object?>> kinds(Map<String, Object?> args) async => {
    'kinds': [for (final k in _known.values) k.toJson()],
  };

  /// `{kind | name, count?, add?, price?, supplier?, supplierPart?,
  /// note?}`: sets how many are on hand ([count]), or adds [add] (taken
  /// away when below zero), and the price, supplier, supplier part number
  /// and note. An empty text clears one.
  Future<Map<String, Object?>> set(Map<String, Object?> args) async {
    final kind = kindOf(args);
    final count = optIntArg(args, 'count');
    final add = optIntArg(args, 'add');
    if (count != null && add != null) {
      throw ApiError('invalid', 'give count or add, not both');
    }
    if (count != null && count < 0) {
      throw ApiError('invalid', 'count is 0 or more');
    }
    final price = optNumArg(args, 'price');
    if (price != null && price < 0) {
      throw ApiError('invalid', 'price is 0 or more');
    }
    final s = await store.get(kind) ?? StockItem(kind: kind);
    if (kind.startsWith(customPartPrefix)) {
      s.name ??= optStringArg(args, 'name')?.trim();
    }
    if (count != null) s.count = count;
    if (add != null) s.count = (s.count + add).clamp(0, 1 << 30);
    if (args.containsKey('price')) s.price = price?.toDouble();
    String? text(String key) => switch (optStringArg(args, key)) {
      final t? when t.trim().isNotEmpty => t.trim(),
      _ => null,
    };
    if (args.containsKey('supplier')) s.supplier = text('supplier');
    if (args.containsKey('supplierPart')) s.supplierPart = text('supplierPart');
    if (args.containsKey('note')) s.note = text('note');
    await store.put(s);
    _changed(kind);
    return {'part': itemJson((await store.get(kind))!)};
  }

  /// `{kind}`: takes the part off the list, with its price and supplier.
  Future<Map<String, Object?>> remove(Map<String, Object?> args) async {
    final kind = stringArg(args, 'kind');
    if (!await store.remove(kind)) {
      throw ApiError('not_found', '$kind is not on the list');
    }
    _changed(kind);
    return {'removed': kind};
  }

  void _changed(String kind) =>
      _core.emit({'event': 'parts.changed', 'kind': kind});

  // ---------------------------------------------------------------- backup

  /// What a backup keeps: every row as it is.
  Future<List<Map<String, Object?>>> backupJson() async => [
    for (final s in await store.all()) s.toBackupJson(),
  ];

  /// Why [json] is not My parts of a backup, or null when it is.
  static String? backupProblem(Object? json) {
    if (json is! List) return 'parts in a backup is a list of parts';
    for (final (i, p) in json.indexed) {
      if (p is! Map || p['kind'] is! String || p['count'] is! num) {
        return 'parts[$i] needs a kind and a count';
      }
    }
    return null;
  }

  /// Takes a backup's parts back: each over the row of its kind here, or,
  /// with [replace], exactly the backup's list.
  Future<int> restore(Object? json, {required bool replace}) async {
    final why = backupProblem(json);
    if (why != null) throw ApiError('invalid', why);
    if (replace) await store.clear();
    final list = json! as List;
    for (final p in list) {
      await store.put(StockItem.fromJson((p as Map).cast<String, Object?>()));
    }
    return list.length;
  }
}
