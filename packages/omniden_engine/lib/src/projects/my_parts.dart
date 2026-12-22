/// My parts: one list of the parts the home has on hand, with how many,
/// and what each costs and where it comes from. Lessons mark a part as had
/// when its count is above zero, and projects read Have and Need from it.
library;

import 'package:drift/drift.dart';
import 'package:omniden_sim/omniden_sim.dart'
    show boards, partKindById, placeholderKindId;

import '../learn/lesson.dart';
import '../storage/database.dart';

/// The prefix of a part the catalogue does not know, such as
/// `item:9v_battery_clip`: the maker names it, and it is counted the same.
const customPartPrefix = 'item:';

/// [name] as the kind of a part of the maker's own: `item:` and the name in
/// lower case, with every run of other characters one `_`.
String customPartKind(String name) {
  final slug = name
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return '$customPartPrefix${slug.isEmpty ? 'part' : slug}';
}

/// One kind of part a list can hold: the simulator's part kinds, every
/// board, and the kinds the lessons list that the simulator does not model
/// yet.
class PartKindInfo {
  const PartKindInfo(this.kind, this.name, this.group);

  final String kind;
  final String name;

  /// `part`, `board` or `lesson` (a kind only the lessons list so far).
  final String group;

  Map<String, Object?> toJson() => {'kind': kind, 'name': name, 'group': group};
}

/// Every part kind a parts list can name, in catalogue order: the
/// simulator's parts, then the boards, then what only [lessons] list.
List<PartKindInfo> knownPartKinds(LessonSet lessons) {
  final out = <String, PartKindInfo>{
    for (final k in partKindById.values)
      if (k.id != placeholderKindId) k.id: PartKindInfo(k.id, k.name, 'part'),
    for (final b in boards.values) b.id: PartKindInfo(b.id, b.name, 'board'),
  };
  for (final l in lessons.lessons) {
    for (final p in l.parts) {
      final kind = p.kind;
      if (kind != null && !out.containsKey(kind)) {
        out[kind] = PartKindInfo(kind, p.name, 'lesson');
      }
    }
  }
  return out.values.toList();
}

/// One row of My parts.
class StockItem {
  StockItem({
    required this.kind,
    this.name,
    this.count = 0,
    this.price,
    this.supplier,
    this.supplierPart,
    this.note,
    this.updated,
  });

  factory StockItem.ofRow(PartStockRow r) => StockItem(
    kind: r.kind,
    name: r.name,
    count: r.count,
    price: r.price,
    supplier: r.supplier,
    supplierPart: r.supplierPart,
    note: r.note,
    updated: r.updatedAt,
  );

  factory StockItem.fromJson(Map<String, Object?> json) => StockItem(
    kind: '${json['kind']}',
    name: json['name'] as String?,
    count: (json['count'] as num?)?.toInt() ?? 0,
    price: (json['price'] as num?)?.toDouble(),
    supplier: json['supplier'] as String?,
    supplierPart: json['supplierPart'] as String?,
    note: json['note'] as String?,
  );

  final String kind;

  /// The maker's own name, for a part the catalogue does not know.
  String? name;
  int count;

  /// The price of one, in the maker's own currency.
  double? price;
  String? supplier;

  /// The supplier's part number, which an order list carries.
  String? supplierPart;
  String? note;
  DateTime? updated;

  Map<String, Object?> toJson({String? displayName}) => {
    'kind': kind,
    'name': displayName ?? name ?? kind,
    'count': count,
    'price': ?price,
    'supplier': ?supplier,
    'supplierPart': ?supplierPart,
    'note': ?note,
    'updated': ?updated?.toUtc().toIso8601String(),
  };

  /// What a backup keeps: the row as it is, with its own name only.
  Map<String, Object?> toBackupJson() => {
    'kind': kind,
    'name': ?name,
    'count': count,
    'price': ?price,
    'supplier': ?supplier,
    'supplierPart': ?supplierPart,
    'note': ?note,
  };
}

/// The My parts rows.
class PartStore {
  PartStore(this._db);

  final OmniDatabase _db;

  Future<List<StockItem>> all() async => [
    for (final r in await (_db.select(
      _db.partStockRecords,
    )..orderBy([(p) => OrderingTerm.asc(p.kind)])).get())
      StockItem.ofRow(r),
  ];

  Future<Map<String, StockItem>> byKind() async => {
    for (final s in await all()) s.kind: s,
  };

  Future<StockItem?> get(String kind) async {
    final r = await (_db.select(
      _db.partStockRecords,
    )..where((p) => p.kind.equals(kind))).getSingleOrNull();
    return r == null ? null : StockItem.ofRow(r);
  }

  Future<void> put(StockItem s) => _db
      .into(_db.partStockRecords)
      .insertOnConflictUpdate(
        PartStockRecordsCompanion.insert(
          kind: s.kind,
          name: Value(s.name),
          count: Value(s.count < 0 ? 0 : s.count),
          price: Value(s.price),
          supplier: Value(s.supplier),
          supplierPart: Value(s.supplierPart),
          note: Value(s.note),
          updatedAt: DateTime.now().toUtc(),
        ),
      );

  Future<bool> remove(String kind) async =>
      await (_db.delete(
        _db.partStockRecords,
      )..where((p) => p.kind.equals(kind))).go() >
      0;

  Future<void> clear() => _db.delete(_db.partStockRecords).go();

  /// The kinds on hand: a count above zero.
  Future<List<String>> haveKinds() async => [
    for (final s in await all())
      if (s.count > 0) s.kind,
  ];

  /// Makes exactly [kinds] the kinds on hand, as the lessons' list of
  /// parts had and missing does: a kind newly had counts 1, a kind no
  /// longer had counts 0, and every other count, price and supplier stays.
  Future<void> setHave(Iterable<String> kinds) async {
    final want = kinds.toSet();
    final here = await byKind();
    for (final kind in want) {
      final s = here[kind];
      if (s == null) {
        await put(StockItem(kind: kind, count: 1));
      } else if (s.count <= 0) {
        await put(s..count = 1);
      }
    }
    for (final s in here.values) {
      if (s.count > 0 && !want.contains(s.kind)) await put(s..count = 0);
    }
  }
}
