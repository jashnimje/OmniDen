/// The project rows and their code versions in the engine database.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../storage/database.dart';
import 'project.dart';

/// One saved version of a project's program.
class CodeVersion {
  CodeVersion({
    required this.number,
    required this.source,
    required this.reason,
    required this.at,
    this.program = 'main',
    this.label,
    this.note,
  });

  factory CodeVersion.ofRow(ProjectCodeRow r) => CodeVersion(
    number: r.number,
    source: r.source,
    reason: r.reason,
    at: r.createdAt.toUtc(),
    program: r.program,
    label: r.label,
    note: r.note,
  );

  factory CodeVersion.fromJson(Map<String, Object?> json) => CodeVersion(
    number: (json['number'] as num).toInt(),
    source: '${json['source'] ?? ''}',
    reason: '${json['reason'] ?? 'saved'}',
    at: DateTime.tryParse('${json['at']}')?.toUtc() ?? DateTime.now().toUtc(),
    program: '${json['program'] ?? 'main'}',
    label: json['label'] as String?,
    note: json['note'] as String?,
  );

  final int number;
  final String source;

  /// `saved`, `start`, `flash`, `passed` or `import`.
  final String reason;
  final DateTime at;
  final String program;
  final String? label;
  final String? note;

  Map<String, Object?> toJson({bool withSource = false}) => {
    'number': number,
    'program': program,
    'label': ?label,
    'note': ?note,
    'reason': reason,
    'at': at.toIso8601String(),
    'lines': '\n'.allMatches(source).length + 1,
    if (withSource) 'source': source,
  };
}

/// A project as it is kept: the document and the row's own columns.
class StoredProject {
  StoredProject(
    this.project, {
    required this.trusted,
    this.created,
    this.updated,
  });

  final Project project;
  bool trusted;
  final DateTime? created;
  final DateTime? updated;
}

class ProjectStore {
  ProjectStore(this._db);

  final OmniDatabase _db;

  static Project _decode(ProjectRow r) {
    try {
      final v = jsonDecode(r.docJson);
      if (v is Map) {
        return Project.fromJson({...v.cast<String, Object?>(), 'id': r.id});
      }
    } on FormatException {
      // A damaged row reads as an empty project, so the list still shows.
    }
    return Project(id: r.id, name: r.name);
  }

  static StoredProject _stored(ProjectRow r) => StoredProject(
    _decode(r),
    trusted: r.trusted,
    created: r.createdAt.toUtc(),
    updated: r.updatedAt.toUtc(),
  );

  Future<List<StoredProject>> all() async => [
    for (final r in await _db.select(_db.projectRecords).get()) _stored(r),
  ];

  Future<StoredProject?> get(String id) async {
    final r = await (_db.select(
      _db.projectRecords,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    return r == null ? null : _stored(r);
  }

  /// The circuits every project draws, so the workbench's list of loose
  /// circuits leaves them out.
  Future<Set<String>> circuitIds() async => {
    for (final r in await _db.select(_db.projectRecords).get()) ?r.circuitId,
  };

  Future<void> put(
    Project p, {
    bool? trusted,
    DateTime? created,
    DateTime? updated,
  }) async {
    final now = DateTime.now().toUtc();
    final here = await (_db.select(
      _db.projectRecords,
    )..where((r) => r.id.equals(p.id))).getSingleOrNull();
    await _db
        .into(_db.projectRecords)
        .insertOnConflictUpdate(
          ProjectRecordsCompanion.insert(
            id: p.id,
            name: p.name,
            circuitId: Value(p.circuit),
            docJson: jsonEncode(p.toJson()),
            trusted: Value(trusted ?? here?.trusted ?? true),
            createdAt: created ?? here?.createdAt ?? now,
            updatedAt: updated ?? now,
          ),
        );
  }

  Future<void> remove(String id) async {
    await (_db.delete(_db.projectRecords)..where((r) => r.id.equals(id))).go();
    await (_db.delete(
      _db.projectCodeRecords,
    )..where((r) => r.projectId.equals(id))).go();
  }

  Future<void> clear() async {
    await _db.delete(_db.projectRecords).go();
    await _db.delete(_db.projectCodeRecords).go();
  }

  /// The next id, one past every `p<n>` in use.
  Future<String> newId() async {
    var n = 0;
    for (final r in await _db.select(_db.projectRecords).get()) {
      if (RegExp(r'^p(\d+)$').firstMatch(r.id) case final m?) {
        n = math.max(n, int.parse(m[1]!));
      }
    }
    return 'p${n + 1}';
  }

  Future<List<CodeVersion>> versions(
    String id, {
    String program = 'main',
  }) async => [
    for (final r
        in await (_db.select(_db.projectCodeRecords)
              ..where((c) => c.projectId.equals(id) & c.program.equals(program))
              ..orderBy([(c) => OrderingTerm.asc(c.number)]))
            .get())
      CodeVersion.ofRow(r),
  ];

  Future<CodeVersion?> version(
    String id,
    int number, {
    String program = 'main',
  }) async {
    final r =
        await (_db.select(_db.projectCodeRecords)..where(
              (c) =>
                  c.projectId.equals(id) &
                  c.program.equals(program) &
                  c.number.equals(number),
            ))
            .getSingleOrNull();
    return r == null ? null : CodeVersion.ofRow(r);
  }

  /// Adds the next version. A version is never written over: an insert
  /// that finds the number taken fails.
  Future<CodeVersion> addVersion(
    String id, {
    required String source,
    required String reason,
    String program = 'main',
    String? label,
    String? note,
    DateTime? at,
  }) async {
    final last = (await versions(id, program: program)).lastOrNull;
    final v = CodeVersion(
      number: (last?.number ?? 0) + 1,
      source: source,
      reason: reason,
      at: (at ?? DateTime.now()).toUtc(),
      program: program,
      label: label,
      note: note,
    );
    await insertVersion(id, v);
    return v;
  }

  /// Puts [v] in as it is, for an import or a restore. A number already
  /// there is left as it is.
  Future<void> insertVersion(String id, CodeVersion v) => _db
      .into(_db.projectCodeRecords)
      .insert(
        ProjectCodeRecordsCompanion.insert(
          projectId: id,
          program: Value(v.program),
          number: v.number,
          source: v.source,
          label: Value(v.label),
          note: Value(v.note),
          reason: v.reason,
          createdAt: v.at,
        ),
        mode: InsertMode.insertOrIgnore,
      );
}
