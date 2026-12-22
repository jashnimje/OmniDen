import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../learn/lesson.dart';
import '../learn/lesson_files.dart';
import '../learn/wire_steps.dart' show boardPinWords;
import '../storage/database.dart';
import 'api_error.dart';
import 'command_args.dart';
import 'engine_core.dart';
import 'isolated.dart';

/// The longest `sim.run` runs, in simulated milliseconds.
const simRunMaxMs = 60000;

/// The most real time one `sim.run` may take before it is stopped.
const simRunWall = Duration(minutes: 2);

/// The real time an agent's `sim.run` may take, set for it by the agent
/// policy whatever it asks: short, so an agent cannot keep a core busy.
const agentSimRunWall = Duration(seconds: 5);

/// The argument that lowers [simRunWall] for one run, in milliseconds.
const simWallArg = 'wallMs';

/// The edit commands, by their `sim.*` name and the workbench command they
/// run.
const simEditCommands = {
  'sim.place': 'add',
  'sim.move': 'move',
  'sim.rotate': 'rotate',
  'sim.flip': 'flip',
  'sim.delete': 'delete',
  'sim.wire': 'wire',
  'sim.unwire': 'unwire',
  'sim.bend': 'bend',
  'sim.colour': 'colour',
  'sim.set': 'set',
  'sim.seat': 'seat',
  'sim.paste': 'paste',
  // Layers: how each item is drawn and whether it takes part.
  'sim.hide': 'hide',
  'sim.unhide': 'unhide',
  'sim.lock': 'lock',
  'sim.unlock': 'unlock',
  'sim.disable': 'disable',
  'sim.enable': 'enable',
  'sim.group': 'group',
  'sim.ungroup': 'ungroup',
  'sim.order': 'order',
};

/// One open circuit: its row and its document with the edit history.
class _Open {
  _Open(this.row, this.session);

  SimCircuitRow row;
  final BenchSession session;
}

/// `sim.*`: the workbench's circuits, kept in the engine database for the
/// whole home. Every edit is a command on the document with an exact undo,
/// saved at once, and the history is kept in the database too, so undo
/// works across CLI runs. A circuit can be built, checked and run from the
/// CLI alone.
class SimCommands {
  SimCommands(this._core, {LessonSet? lessons})
    : lessons = lessons ?? builtInLessons;

  final EngineCore _core;
  final LessonSet lessons;

  OmniDatabase get _db => _core.db;

  /// Circuits already read, so an edit need not read its whole history.
  final _open = <String, _Open>{};

  /// One command on a circuit at a time.
  final _locks = <String, Future<void>>{};

  Map<String, CommandHandler> get commands => {
    'sim.list': list,
    'sim.new': create,
    'sim.open': open,
    'sim.show': show,
    'sim.save': save,
    'sim.rename': rename,
    'sim.remove': remove,
    for (final name in simEditCommands.keys) name: (a) => edit(name, a),
    'sim.copy': copy,
    'sim.undo': (a) => _step(a, undo: true),
    'sim.redo': (a) => _step(a, undo: false),
    'sim.check': check,
    'sim.nets': nets,
    'sim.program': program,
    'sim.run': run,
    'sim.import': importCircuit,
    'sim.export': exportCircuit,
  };

  Future<T> _locked<T>(String id, Future<T> Function() body) async {
    final before = _locks[id] ?? Future<void>.value();
    final done = Completer<void>();
    _locks[id] = done.future;
    try {
      await before;
      return await body();
    } finally {
      done.complete();
      if (identical(_locks[id], done.future)) _locks.remove(id);
    }
  }

  // ----------------------------------------------------------------- store

  Future<SimCircuitRow?> _row(String id) => (_db.select(
    _db.simCircuitRecords,
  )..where((r) => r.id.equals(id))).getSingleOrNull();

  Future<_Open> _load(String id) async {
    final cached = _open[id];
    if (cached != null) return cached;
    final row = await _row(id);
    if (row == null) {
      throw ApiError('not_found', 'no circuit $id. omni sim list shows them');
    }
    final edits = [
      for (final r
          in await (_db.select(_db.simEditRecords)
                ..where((e) => e.circuitId.equals(id))
                ..orderBy([(e) => OrderingTerm.asc(e.seq)]))
              .get())
        BenchEdit.fromJson(
          (jsonDecode(r.editJson) as Map).cast<String, Object?>(),
        ),
    ];
    final at = row.historyAt.clamp(0, edits.length);
    final o = _Open(
      row,
      BenchSession(
        _docOf(row),
        done: edits.take(at).toList(),
        undone: edits.skip(at).toList().reversed.toList(),
      ),
    );
    _open[id] = o;
    return o;
  }

  static BenchDoc _docOf(SimCircuitRow row) => BenchDoc.fromState(
    (jsonDecode(row.docJson) as Map).cast<String, Object?>(),
  );

  Future<void> _writeDoc(_Open o) async {
    final now = DateTime.now().toUtc();
    final doc = o.session.doc;
    await (_db.update(
      _db.simCircuitRecords,
    )..where((r) => r.id.equals(o.row.id))).write(
      SimCircuitRecordsCompanion(
        docJson: Value(jsonEncode(doc.toState())),
        board: Value(doc.board),
        historyAt: Value(o.session.done.length),
        updatedAt: Value(now),
      ),
    );
    o.row = (await _row(o.row.id))!;
  }

  Future<void> _clearHistory(String id) => (_db.delete(
    _db.simEditRecords,
  )..where((e) => e.circuitId.equals(id))).go();

  /// The edit-history row a removed circuit leaves, so its id is never
  /// given to another circuit: a CLI script, an agent or a page still
  /// holding the old id then finds nothing, not someone else's circuit.
  static const _removedSeq = -1;

  /// The next id, one past every id in use or once used.
  Future<String> _newId() async {
    final ids = {
      for (final r in await _db.select(_db.simCircuitRecords).get()) r.id,
      for (final r in await (_db.select(
        _db.simEditRecords,
      )..where((e) => e.seq.equals(_removedSeq))).get())
        r.circuitId,
    };
    var n = 0;
    for (final id in ids) {
      if (RegExp(r'^c(\d+)$').firstMatch(id) case final m?) {
        n = math.max(n, int.parse(m[1]!));
      }
    }
    return 'c${n + 1}';
  }

  Future<SimCircuitRow> _insert({
    required String name,
    required BenchDoc doc,
    Map<String, Object?>? program,
    String? from,
  }) async {
    final id = await _newId();
    final now = DateTime.now().toUtc();
    await _db
        .into(_db.simCircuitRecords)
        .insert(
          SimCircuitRecordsCompanion.insert(
            id: id,
            name: name,
            board: doc.board,
            docJson: jsonEncode(doc.toState()),
            programJson: Value(program == null ? null : jsonEncode(program)),
            fromRef: Value(from),
            historyAt: const Value(0),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _clearHistory(id);
    _open.remove(id);
    return (await _row(id))!;
  }

  // ------------------------------------------------------------------ views

  static Map<String, Object?>? _program(SimCircuitRow row) {
    final p = row.programJson;
    if (p == null) return null;
    return (jsonDecode(p) as Map).cast<String, Object?>();
  }

  /// What every reply carries about a circuit.
  Map<String, Object?> _view(_Open o, {bool programText = false}) {
    final doc = o.session.doc;
    final program = _program(o.row);
    return {
      'id': o.row.id,
      'name': o.row.name,
      'board': doc.board,
      'from': ?o.row.fromRef,
      'updated': o.row.updatedAt.toUtc().toIso8601String(),
      'doc': doc.toState(),
      'file': doc.toCircuit().toJson(),
      'nets': _netsOf(doc),
      'pins': {
        for (final MapEntry(:key, :value) in doc.pinStates.entries)
          key: value.name,
      },
      'canUndo': o.session.canUndo,
      'canRedo': o.session.canRedo,
      'program': {
        'label': ?program?['label'],
        'kind': program == null
            ? null
            : program['hex'] != null
            ? 'hex'
            : program['sketch'] != null
            ? 'sketch'
            : null,
        if (programText) ...{
          'hex': ?program?['hex'],
          'sketch': ?program?['sketch'],
          'lesson': ?program?['lesson'],
        },
      },
    };
  }

  static List<Map<String, Object?>> _netsOf(BenchDoc doc) {
    String word(PinRef p) {
      if (p.isBoard) return boardPinWords(p.pin);
      final part = doc.part(p.owner);
      final label = part?.label;
      final who = label == null ? p.owner : '${p.owner} ($label)';
      return '$who ${p.pin}';
    }

    return [
      for (final n in doc.nets())
        {
          'name': ?n.name,
          'pins': [for (final p in n.pins) '$p'],
          'line': [for (final p in n.pins) word(p)].join(' -> '),
        },
    ];
  }

  String _id(Map<String, Object?> args) => stringArg(args, 'id');

  // --------------------------------------------------------------- commands

  /// The circuits projects hold, which the list of loose circuits leaves
  /// out. Set by the engine.
  Future<Set<String>> Function()? projectCircuits;

  /// `{all?}`: every circuit not in a project, the newest first, or with
  /// [all] every circuit.
  Future<Map<String, Object?>> list(Map<String, Object?> args) async {
    int n(String id) => int.tryParse(id.substring(1)) ?? 0;
    final inProjects = args['all'] == true
        ? const <String>{}
        : await projectCircuits?.call() ?? const <String>{};
    // Times are kept to the second, so two made in one second go newest
    // made first.
    final rows = (await _db.select(_db.simCircuitRecords).get())
      ..removeWhere((r) => inProjects.contains(r.id))
      ..sort((a, b) {
        final t = b.updatedAt.compareTo(a.updatedAt);
        if (t != 0) return t;
        final c = b.createdAt.compareTo(a.createdAt);
        return c != 0 ? c : n(b.id).compareTo(n(a.id));
      });
    return {
      'circuits': [
        for (final r in rows)
          () {
            final doc = _docOf(r);
            return {
              'id': r.id,
              'name': r.name,
              'board': r.board,
              'parts': doc.parts.length,
              'wires': doc.wires.length,
              'from': ?r.fromRef,
              'updated': r.updatedAt.toUtc().toIso8601String(),
            };
          }(),
      ],
    };
  }

  ({String circuit, String? hex, String? sketch, String name, String from})
  _lessonCopy(Map<String, Object?> args) {
    final ref = args['lesson'];
    final l = lessons.find('$ref');
    if (l == null) {
      throw ApiError('not_found', 'no lesson $ref, such as uno-06');
    }
    final n = optIntArg(args, 'exercise');
    final e = n == null
        ? null
        : l.exercises.where((e) => e.number == n).firstOrNull;
    if (n != null && e == null) {
      throw ApiError(
        'not_found',
        '${l.id} has exercises 1 to ${l.exercises.length}, not $n',
      );
    }
    return (
      circuit: e?.circuit ?? l.circuit,
      hex: l.hex,
      sketch: l.sketch,
      name: e == null ? l.title : '${l.title}: ${e.title}',
      from: e == null ? 'lesson ${l.id}' : 'lesson ${l.id} exercise $n',
    );
  }

  static BenchDoc _docFromText(String text) {
    final load = loadCircuit(text);
    if (!load.ok) {
      final why = load.errors.isEmpty
          ? 'it is not a circuit'
          : '${load.errors.first.path}: ${load.errors.first.message}';
      throw ApiError('invalid', 'the circuit did not load: $why');
    }
    return benchFromCircuit(load.circuit!);
  }

  /// `{name?, board?, breadboard?, circuit?, lesson?, exercise?, from?,
  /// program?}`: a new circuit, empty, from circuit text, or a copy of a
  /// lesson's circuit with its program. The lesson itself is never edited.
  Future<Map<String, Object?>> create(Map<String, Object?> args) async {
    BenchDoc doc;
    Map<String, Object?>? program;
    String? from = optStringArg(args, 'from');
    String? name = optStringArg(args, 'name');
    if (args['lesson'] != null) {
      final copy = _lessonCopy(args);
      doc = _docFromText(copy.circuit);
      program = {
        'label': copy.name,
        'hex': ?copy.hex,
        'sketch': ?copy.sketch,
        'lesson': args['lesson'],
      };
      from ??= copy.from;
      name ??= copy.name;
    } else if (optStringArg(args, 'circuit') case final text?) {
      doc = _docFromText(text);
      name ??= doc.title;
    } else {
      final board = optStringArg(args, 'board') ?? await _lastBoard();
      if (boardById(board) == null) {
        throw ApiError(
          'invalid',
          'no board $board. Boards: ${boards.keys.join(', ')}',
        );
      }
      final size = optStringArg(args, 'breadboard') ?? 'half';
      if (!breadboardColumns.containsKey(size)) {
        throw ApiError('invalid', 'breadboard is none, mini, half or full');
      }
      doc = BenchDoc(board: board, breadboard: size);
    }
    if (args['program'] case final Map p) {
      for (final k in ['label', 'hex', 'sketch']) {
        if (p[k] != null && p[k] is! String) {
          throw ApiError('invalid', 'program.$k must be a string');
        }
      }
      program = {
        'label': ?p['label'],
        'hex': ?p['hex'],
        'sketch': ?p['sketch'],
      };
    }
    final title = name ?? await _nextName();
    // A name the caller gives is the file's title too.
    if (args['name'] != null) {
      doc.title = title;
    } else {
      doc.title ??= title;
    }
    final row = await _insert(
      name: title,
      doc: doc,
      program: program,
      from: from,
    );
    return {'circuit': _view(await _load(row.id))};
  }

  /// The board of the circuit changed last, so a new one opens on the
  /// board in use; the Uno when there is none.
  Future<String> _lastBoard() async {
    final rows = await _db.select(_db.simCircuitRecords).get();
    if (rows.isEmpty) return 'uno';
    rows.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final board = rows.first.board;
    return boardById(board) == null ? 'uno' : board;
  }

  /// "Circuit 1", or the next number no saved circuit has.
  Future<String> _nextName() async {
    final names = {
      for (final r in await _db.select(_db.simCircuitRecords).get())
        r.name.trim().toLowerCase(),
    };
    var n = 1;
    while (names.contains('circuit $n')) {
      n++;
    }
    return 'Circuit $n';
  }

  /// `{id}`: the circuit with its program, starting a fresh edit history.
  Future<Map<String, Object?>> open(Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      final o = await _load(id);
      o.session.done.clear();
      o.session.undone.clear();
      await _clearHistory(id);
      await _writeDoc(o);
      return {'circuit': _view(o, programText: true)};
    });
  }

  /// `{id}`: the circuit with its program.
  Future<Map<String, Object?>> show(Map<String, Object?> args) async => {
    'circuit': _view(await _load(_id(args)), programText: true),
  };

  /// `{text, format?, name?}`: a new circuit from a file another tool
  /// wrote: `diagram` for diagram.json, `circuit` for our own. The format
  /// is told from the text when not given. Says in plain words what the
  /// import could not carry over exactly.
  Future<Map<String, Object?>> importCircuit(Map<String, Object?> args) async {
    final text = stringArg(args, 'text');
    final format = optStringArg(args, 'format') ?? circuitTextFormat(text);
    final List<DiagramWarning> warnings;
    final BenchDoc doc;
    switch (format) {
      case 'diagram':
        try {
          final i = importDiagramText(text);
          doc = i.doc;
          warnings = i.warnings;
        } on BenchError catch (e) {
          throw ApiError('invalid', e.message);
        }
      case 'circuit':
        doc = _docFromText(text);
        warnings = const [];
      case null:
        throw ApiError(
          'invalid',
          'this is neither diagram.json nor a circuit file',
        );
      default:
        throw ApiError('invalid', 'format is diagram or circuit');
    }
    final name = optStringArg(args, 'name') ?? doc.title ?? await _nextName();
    doc.title = name;
    final row = await _insert(name: name, doc: doc, from: 'import $format');
    return {
      'circuit': _view(await _load(row.id)),
      'format': format,
      'warnings': [for (final w in warnings) w.toJson()],
    };
  }

  /// `{id, format}`: the circuit written as `diagram` (diagram.json) or
  /// `circuit` (our own file), with what the format could not carry.
  Future<Map<String, Object?>> exportCircuit(Map<String, Object?> args) async {
    final o = await _load(_id(args));
    final format = optStringArg(args, 'format') ?? 'diagram';
    final doc = o.session.doc;
    return switch (format) {
      'diagram' => () {
        final out = exportDiagram(doc);
        return {
          'format': format,
          'text': out.text,
          'warnings': [for (final w in out.warnings) w.toJson()],
        };
      }(),
      'circuit' => {
        'format': format,
        'text': doc.toCircuit().toJsonString(),
        'warnings': const <Object?>[],
      },
      _ => throw ApiError('invalid', 'format is diagram or circuit'),
    };
  }

  /// `{id}`: the circuit as a file, JSON text, ready to write.
  Future<Map<String, Object?>> save(Map<String, Object?> args) async {
    final o = await _load(_id(args));
    return {
      'text': o.session.doc.toCircuit().toJsonString(),
      'circuit': _view(o),
    };
  }

  /// `{id, name}`.
  Future<Map<String, Object?>> rename(Map<String, Object?> args) {
    final id = _id(args);
    final name = stringArg(args, 'name').trim();
    if (name.isEmpty) throw ApiError('invalid', 'name is required');
    return _locked(id, () async {
      final o = await _load(id);
      o.session.doc.title = name;
      await _writeDoc(o);
      await (_db.update(
        _db.simCircuitRecords,
      )..where((r) => r.id.equals(id))).write(
        SimCircuitRecordsCompanion(
          name: Value(name),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      o.row = (await _row(id))!;
      return {'circuit': _view(o)};
    });
  }

  /// `{id}`: deletes the circuit and its history.
  Future<Map<String, Object?>> remove(Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      await _load(id);
      await (_db.delete(
        _db.simCircuitRecords,
      )..where((r) => r.id.equals(id))).go();
      await _clearHistory(id);
      await _db
          .into(_db.simEditRecords)
          .insert(
            SimEditRecordsCompanion.insert(
              circuitId: id,
              seq: _removedSeq,
              editJson: '{"removed":true}',
            ),
          );
      _open.remove(id);
      return {'removed': id};
    });
  }

  /// One edit, saved at once with its place in the history.
  Future<Map<String, Object?>> edit(String command, Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      final o = await _load(id);
      final at = o.session.done.length;
      final BenchEdit e;
      try {
        e = o.session.apply(simEditCommands[command]!, {...args}..remove('id'));
      } on BenchError catch (err) {
        throw ApiError('invalid', err.message);
      } on TypeError {
        // An argument of the wrong type (`color: 5`, `bends: 'x'`).
        throw ApiError(
          'invalid',
          '${command.replaceFirst('sim.', '')}: an '
              'argument has the wrong type',
        );
      }
      if (e.changes.isNotEmpty) {
        await _db.transaction(() async {
          await (_db.delete(_db.simEditRecords)..where(
                (r) => r.circuitId.equals(id) & r.seq.isBiggerOrEqualValue(at),
              ))
              .go();
          await _db
              .into(_db.simEditRecords)
              .insert(
                SimEditRecordsCompanion.insert(
                  circuitId: id,
                  seq: at,
                  editJson: jsonEncode(e.toJson()),
                ),
              );
          await _writeDoc(o);
        });
      }
      return {
        'circuit': _view(o),
        'edit': {'command': e.command, 'added': e.added},
      };
    });
  }

  Future<Map<String, Object?>> _step(
    Map<String, Object?> args, {
    required bool undo,
  }) {
    final id = _id(args);
    return _locked(id, () async {
      final o = await _load(id);
      final BenchEdit e;
      try {
        e = undo ? o.session.undo() : o.session.redo();
      } on BenchError catch (err) {
        throw ApiError('invalid', err.message);
      }
      await _writeDoc(o);
      return {
        'circuit': _view(o),
        'edit': {'command': e.command},
      };
    });
  }

  /// `{id, parts}`: what copying the parts carries, for `sim.paste`.
  Future<Map<String, Object?>> copy(Map<String, Object?> args) async {
    final o = await _load(_id(args));
    final parts = switch (args['parts']) {
      final String s => [s],
      final List l => [for (final p in l) '$p'],
      _ => throw ApiError('invalid', 'parts names the parts to copy'),
    };
    try {
      return {'clip': BenchCommands.copy(o.session.doc, parts)};
    } on BenchError catch (e) {
      throw ApiError('invalid', e.message);
    }
  }

  /// `{id}`: the wiring checks: the simulator's problems before any program
  /// runs, and what the drawing leaves loose.
  Future<Map<String, Object?>> check(Map<String, Object?> args) async {
    final o = await _load(_id(args));
    final doc = o.session.doc;
    // What is turned off on the bench takes no part in the run.
    final sim = Simulation(doc.toCircuit().live);
    final problems = [for (final p in sim.problems) p.toJson()];
    await sim.dispose();
    return {'problems': problems, 'wiring': wiringChecks(doc)};
  }

  /// What the drawing leaves loose (open pins, two leads pushed into one
  /// hole, wires that end where nothing else is), then the wiring notes:
  /// power that relies on crossing a split rail, and the habits that
  /// invite a mistake.
  static List<Map<String, Object?>> wiringChecks(BenchDoc doc) {
    final out = <Map<String, Object?>>[];
    String name(String id) {
      final p = doc.part(id);
      return partDisplayName(id, kind: p?.kind, label: p?.label);
    }

    for (final MapEntry(key: who, value: state) in doc.pinStates.entries) {
      final dot = who.indexOf('.');
      final id = who.substring(0, dot), pin = who.substring(dot + 1);
      final part = name(id);
      switch (state) {
        case PinState.open:
          out.add({
            'code': 'open_pin',
            'message':
                '$part $pin is in no hole and has no wire, so it '
                'joins nothing.',
            'where': [id],
          });
        case PinState.clash:
          out.add({
            'code': 'two_leads',
            'message':
                '$part $pin is pushed into a hole another lead '
                'already holds, so it is not in it.',
            'where': [id],
          });
        case PinState.seated || PinState.wired:
          break;
      }
    }
    final use = doc.holeUse;
    final b = doc.bb;
    for (final w in doc.wires) {
      for (final (i, e) in w.ends.indexed) {
        if (e is! HoleEnd || !b.has(e.hole)) continue;
        final who = '${w.id}.${i == 0 ? 'from' : 'to'}';
        if (use.conflicts.contains(who)) {
          out.add({
            'code': 'two_leads',
            'message':
                'A wire ends in ${e.hole}, which another lead already '
                'holds, so it is not in it.',
            'where': [w.id],
          });
          continue;
        }
        final strip = b.stripOf(e.hole);
        final others = [
          for (final h in b.holesOf(strip))
            if (h != e.hole && use.holders.containsKey(h)) h,
        ];
        if (others.isEmpty) {
          out.add({
            'code': 'loose_wire',
            'message': 'A wire ends in ${e.hole}, where nothing else is.',
            'where': [w.id],
          });
        }
      }
    }
    return [...out, for (final n in wiringNotes(doc)) n.toJson()];
  }

  /// `{id}`: the nets the drawing makes, in plain words.
  Future<Map<String, Object?>> nets(Map<String, Object?> args) async => {
    'nets': _netsOf((await _load(_id(args))).session.doc),
  };

  /// `{id, hex?, sketch?, label?, lesson?, exercise?}`: the program the
  /// circuit runs.
  Future<Map<String, Object?>> program(Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      final o = await _load(id);
      Map<String, Object?> p;
      if (args['lesson'] != null) {
        final copy = _lessonCopy(args);
        p = {
          'label': optStringArg(args, 'label') ?? copy.name,
          'hex': ?copy.hex,
          'sketch': ?copy.sketch,
          'lesson': args['lesson'],
        };
      } else {
        final hex = optStringArg(args, 'hex');
        final sketch = optStringArg(args, 'sketch');
        if (hex == null && sketch == null) {
          throw ApiError('invalid', 'give hex, sketch or lesson');
        }
        p = {
          'label': ?optStringArg(args, 'label'),
          'hex': ?hex,
          'sketch': ?sketch,
        };
      }
      await (_db.update(
        _db.simCircuitRecords,
      )..where((r) => r.id.equals(id))).write(
        SimCircuitRecordsCompanion(
          programJson: Value(jsonEncode(p)),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      o.row = (await _row(id))!;
      return {'circuit': _view(o)};
    });
  }

  /// `{id, hex?, sketch?, ms?, events?}`: runs the circuit with a program
  /// for [ms] of simulated time, with [_events] part way, and says what it
  /// printed, what was wrong, how each wired pin moved and, on a board with
  /// a radio, its network.
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final o = await _load(_id(args));
    final ms = optIntArg(args, 'ms') ?? 1000;
    if (ms < 1 || ms > simRunMaxMs) {
      throw ApiError('invalid', 'ms is 1 to $simRunMaxMs');
    }
    final stored = _program(o.row);
    var hex = optStringArg(args, 'hex');
    var sketch = optStringArg(args, 'sketch');
    if (hex == null && sketch == null) {
      hex = stored?['hex'] as String?;
      sketch = stored?['sketch'] as String?;
    }
    final events = _events(args['events'], ms);
    final circuit = o.session.doc.toCircuit().live;
    // A minute of simulated time can be minutes of work for a busy loop,
    // so it runs on an isolate of its own, and the engine keeps answering
    // meanwhile. It stops after a budget of real time: an agent's, which it
    // may call at read, is short.
    final wall = math.min(
      optIntArg(args, simWallArg) ?? simRunWall.inMilliseconds,
      simRunWall.inMilliseconds,
    );
    if (wall < 1) throw ApiError('invalid', '$simWallArg is at least 1');
    return runIsolated(
      () =>
          runCircuit(circuit, hex: hex, sketch: sketch, ms: ms, events: events),
      within: Duration(milliseconds: wall),
      what: 'The simulation',
    );
  }

  /// `events` of `sim.run`, each `{at, do, ...}`: `do` is `serial` with
  /// `text`, `fetch` with `url`, `publish` with `topic` and `payload`, or
  /// `connect`, `disconnect` or `write` (with `characteristic` and `value`)
  /// for the phone over Bluetooth LE.
  static List<Map<String, Object?>> _events(Object? raw, int ms) {
    if (raw == null) return const [];
    if (raw is! List) throw ApiError('invalid', 'events is a list');
    const kinds = {
      'serial': ['text'],
      'fetch': ['url'],
      'publish': ['topic', 'payload'],
      'connect': <String>[],
      'disconnect': <String>[],
      'write': ['characteristic', 'value'],
    };
    return [
      for (final e in raw)
        if (e is! Map || e['at'] is! int || !kinds.containsKey(e['do']))
          throw ApiError(
            'invalid',
            'each event is {at: ms, do: ${kinds.keys.join(' | ')}, ...}',
          )
        else if ((e['at'] as int) < 0 || (e['at'] as int) > ms)
          throw ApiError(
            'invalid',
            'an event at ${e['at']} ms is outside the '
                'run of $ms ms',
          )
        else if (kinds[e['do']]!.where((k) => e[k] == null).firstOrNull
            case final k?)
          throw ApiError('invalid', '${e['do']} needs $k')
        else
          e.cast<String, Object?>(),
    ];
  }

  // ----------------------------------------------------------------- backup

  /// What a backup keeps: every circuit as a file, with its program. The
  /// edit history is not kept.
  Future<List<Map<String, Object?>>> backupJson() async => [
    for (final r in await (_db.select(
      _db.simCircuitRecords,
    )..orderBy([(r) => OrderingTerm.asc(r.id)])).get())
      {
        'id': r.id,
        'name': r.name,
        'from': ?r.fromRef,
        'created': r.createdAt.toUtc().toIso8601String(),
        'updated': r.updatedAt.toUtc().toIso8601String(),
        'program': ?_program(r),
        'circuit': _docOf(r).toCircuit().toJson(),
      },
  ];

  /// Why [json] is not the circuits of a backup, or null when it is.
  static String? backupProblem(Object? json) {
    if (json is! List) return 'circuits in a backup is a list of circuits';
    for (final (i, c) in json.indexed) {
      if (c is! Map || c['id'] is! String || c['name'] is! String) {
        return 'circuits[$i] needs an id and a name';
      }
      if (c['program'] != null && c['program'] is! Map) {
        return 'circuits[$i].program is a map';
      }
      final load = loadCircuitJson(c['circuit']);
      if (!load.ok) {
        final e = load.errors.firstOrNull;
        return 'circuits[$i] (${c['id']}) does not load'
            '${e == null ? '' : ': ${e.path}: ${e.message}'}';
      }
    }
    return null;
  }

  /// Takes a backup's circuits back: merged over what is here by id, a
  /// circuit here with the same id but made at another time kept beside
  /// the backup's, or, with [replace], exactly the backup's.
  Future<int> restore(Object? json, {required bool replace}) async {
    final why = backupProblem(json);
    if (why != null) throw ApiError('invalid', why);
    _open.clear();
    if (replace) {
      await _db.delete(_db.simCircuitRecords).go();
      await _db.delete(_db.simEditRecords).go();
    }
    final list = json! as List;
    for (final raw in list) {
      final c = (raw as Map).cast<String, Object?>();
      final doc = benchFromCircuit(loadCircuitJson(c['circuit']).circuit!);
      final now = DateTime.now().toUtc();
      final created = DateTime.tryParse('${c['created']}');
      var id = c['id'] as String;
      // Ids count up in each home, so another home's c1 is not this home's
      // c1: a circuit made at another time keeps both, the backup's under
      // a new id.
      final here = replace ? null : await _row(id);
      if (here != null &&
          (created == null || !here.createdAt.isAtSameMomentAs(created))) {
        id = await _newId();
      }
      await _db
          .into(_db.simCircuitRecords)
          .insertOnConflictUpdate(
            SimCircuitRecordsCompanion.insert(
              id: id,
              name: c['name'] as String,
              board: doc.board,
              docJson: jsonEncode(doc.toState()),
              programJson: Value(
                c['program'] == null ? null : jsonEncode(c['program']),
              ),
              fromRef: Value(c['from'] as String?),
              historyAt: const Value(0),
              createdAt: created ?? now,
              updatedAt: DateTime.tryParse('${c['updated']}') ?? now,
            ),
          );
      await _clearHistory(id);
    }
    _open.clear();
    return list.length;
  }
}

/// Runs [circuit] with a program for [ms] of simulated time: what it
/// printed, what was wrong, and how each wired pin moved. Pure, so it runs
/// on an isolate of its own.
Future<Map<String, Object?>> runCircuit(
  Circuit circuit, {
  String? hex,
  String? sketch,
  required int ms,
  List<Map<String, Object?>> events = const [],
}) async {
  final Simulation sim;
  try {
    sim = Simulation(circuit, hex: hex, sketch: sketch);
  } on UnsupportedError catch (e) {
    throw ApiError('invalid', '${e.message}');
  } on FormatException catch (e) {
    throw ApiError('invalid', 'the program is not Intel HEX: ${e.message}');
  }
  sim.historyLimit = 1 << 22;
  final end = sim.timeNs + ms * nsPerMs;
  final serial = StringBuffer();
  // What happens part way, in time order: a line typed into serial, a page
  // fetched, a message published, the phone over Bluetooth LE.
  final steps = [...events]
    ..sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));
  final missed = <String>[];
  for (final e in steps) {
    final at = math.min((e['at'] as int) * nsPerMs, end);
    if (sim.timeNs < at) sim.runUntilNs(at);
    final what = '${e['do']}';
    if (what == 'serial') {
      sim.writeSerial('${e['text']}\n');
    } else if (!sim.networkAction(what, e)) {
      missed.add('At ${e['at']} ms, $what did not happen: ${_whyNot(what)}');
    }
  }
  if (sim.timeNs < end) sim.runUntilNs(end);
  serial.write(sim.serialText);
  final halted = sim.sketchError?.describe ?? sim.chip?.halted;
  final board = sim.board;
  final gpios = <int>{
    for (final n in circuit.nets)
      for (final p in n.pins)
        if (p.isBoard) ?board.resolve(p.pin)?.gpio,
  }.toList()..sort();
  final result = {
    'ms': ms,
    'serial': serial.toString(),
    'problems': [for (final p in sim.problems) p.toJson()],
    'pins': {
      for (final g in gpios)
        board.labelOf(g): {
          'changes': sim.history(g).length,
          'level': switch (sim.wiring.pins[g]?.level) {
            true => 'high',
            false => 'low',
            null => 'floating',
          },
        },
    },
    'parts': {for (final p in sim.wiring.parts.values) p.id: p.state},
    'halted': ?halted,
    'runs_on': sim.simulatorNote,
    if (sim.board.hasWifi || sim.circuit.network != null)
      'network': sim.network.view(),
    if (missed.isNotEmpty) 'missed': missed,
  };
  await sim.dispose();
  return jsonDecode(jsonEncode(result)) as Map<String, Object?>;
}

String _whyNot(String action) => switch (action) {
  'publish' => 'the circuit has no MQTT broker.',
  'connect' => 'the board is not advertising over Bluetooth LE.',
  _ => 'the phone is not connected, or that characteristic takes no writes.',
};
