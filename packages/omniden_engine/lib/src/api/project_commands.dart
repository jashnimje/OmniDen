import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart' show boardById, placeholderKindId;

import '../learn/lesson.dart';
import '../learn/lesson_check.dart';
import '../learn/lesson_files.dart';
import '../maker/session/session_runner.dart' show runOnSessionIsolate;
import '../projects/check_words.dart';
import '../dag/canonical.dart';
import '../projects/home_plan.dart';
import '../projects/home_rules.dart';
import '../projects/my_parts.dart';
import '../projects/project.dart';
import '../projects/project_store.dart';
import '../projects/photos.dart';
import '../projects/project_files.dart';
import 'api_error.dart';
import 'command_args.dart';
import 'engine_core.dart';
import 'error_of.dart' show fileProblem;
import 'learn_commands.dart' show CallCommand, FlashHex, boardStartMs;
import 'parts_commands.dart';
import 'suggestions.dart' show SuggestionCommands;

/// The largest photo a log entry takes, in bytes.
const projectPhotoMaxBytes = 20 * 1024 * 1024;

/// The largest project file an import reads, in bytes.
const projectImportMaxBytes = 200 * 1024 * 1024;

/// The event every change to a project sends, with its id.
const projectChangedEvent = 'project.changed';

/// `project.*`: the maker's projects. Each holds one workbench circuit and
/// everything around it: the goal, requirements with checks that run in
/// the simulator and on the real board, the parts with Have and Need from
/// My parts, numbered code versions that are never written over, tasks, a
/// build log with photos, named circuit versions and the Omni Den device
/// it becomes. Circuits and programs go through the `sim.*` commands, so
/// the workbench and a project never disagree about either.
class ProjectCommands {
  ProjectCommands(
    this._core, {
    required this.call,
    required this.flashHex,
    required this.parts,
    required this.home,
    required this.suggestions,
    LessonSet? lessons,
  }) : lessons = lessons ?? builtInLessons;

  final EngineCore _core;
  final CallCommand call;
  final FlashHex flashHex;
  final PartsCommands parts;

  /// The engine's home folder, which holds each project's photos.
  final Directory Function() home;

  /// The habit suggestions, whose Not now and covered steps the rules a
  /// project offers share.
  final SuggestionCommands suggestions;
  final LessonSet lessons;

  late final store = ProjectStore(_core.db);

  /// One command on a project at a time.
  final _locks = <String, Future<void>>{};

  Map<String, CommandHandler> get commands => {
    'project.list': list,
    'project.show': show,
    'project.new': create,
    'project.update': update,
    'project.remove': remove,
    'project.trust': trust,
    'project.require.add': requireAdd,
    'project.require.set': requireSet,
    'project.require.remove': requireRemove,
    'project.test': test,
    'project.part.set': partSet,
    'project.part.remove': partRemove,
    'project.parts': partsView,
    'project.order': order,
    'project.bought': bought,
    'project.code': code,
    'project.code.save': codeSave,
    'project.code.use': codeUse,
    'project.flash': flash,
    'project.task.add': taskAdd,
    'project.task.set': taskSet,
    'project.task.remove': taskRemove,
    'project.log.add': logAdd,
    'project.log.set': logSet,
    'project.log.remove': logRemove,
    'project.photo.add': photoAdd,
    'project.photo': photo,
    'project.photo.remove': photoRemove,
    'project.circuit.save': circuitSave,
    'project.circuit.restore': circuitRestore,
    'project.home': homePlan,
    'project.home.link': homeLink,
    'project.home.apply': homeApply,
    'project.export': export,
    'project.import': import,
  };

  static String _now() => DateTime.now().toUtc().toIso8601String();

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

  // ------------------------------------------------------------- plumbing

  /// Runs a core command and gives its reply, or throws its error.
  Future<Map<String, Object?>> _run(
    String command,
    Map<String, Object?> args,
  ) async {
    final r = await call(command, args);
    if (r['ok'] != true) {
      final e = r['error'];
      throw ApiError(
        e is Map ? '${e['type']}' : 'failed',
        e is Map ? '${e['message']}' : '$command failed',
      );
    }
    return r;
  }

  Future<StoredProject> _load(String id) async {
    final p = await store.get(id);
    if (p == null) {
      throw ApiError(
        'not_found',
        'no project $id. omni project list shows them',
      );
    }
    return p;
  }

  String _id(Map<String, Object?> args) => stringArg(args, 'id');

  /// Loads the project, runs [body] on it, saves it and replies with it.
  Future<Map<String, Object?>> _edit(
    Map<String, Object?> args,
    FutureOr<Map<String, Object?>?> Function(StoredProject s) body,
  ) {
    final id = _id(args);
    return _locked(id, () async {
      final s = await _load(id);
      final extra = await body(s);
      await store.put(s.project);
      _changed(id);
      return {...?extra, 'project': await _view(s)};
    });
  }

  void _changed(String id) =>
      _core.emit({'event': projectChangedEvent, 'id': id});

  Directory _photoDir(String id) =>
      Directory('${home().path}/projects/$id/photos');

  /// The circuit as the workbench has it, or null when it is gone.
  Future<Map<String, Object?>?> _circuit(Project p) async {
    final id = p.circuit;
    if (id == null) return null;
    final r = await call('sim.show', {'id': id});
    if (r['ok'] != true) return null;
    return (r['circuit'] as Map).cast<String, Object?>();
  }

  Future<String?> _circuitText(Project p) async {
    final id = p.circuit;
    if (id == null) return null;
    final r = await call('sim.save', {'id': id});
    return r['ok'] == true ? r['text'] as String? : null;
  }

  Lesson? _lessonOf(Project p) =>
      p.lesson == null ? null : lessons.byId[p.lesson];

  /// The compiled program [source] runs as exactly: the lesson's, while the
  /// code is still the lesson's sketch with only comments or spaces
  /// changed.
  String? _shippedHex(Project p, String source) {
    final l = _lessonOf(p);
    if (l == null || l.hex == null) return null;
    return sameCode(source, l.sketch) ? l.hex : null;
  }

  /// The default targets of a board: its chip model where it has one, else
  /// the interpreter.
  static List<String> _targetsFor(String board) => [
    if (board == 'uno' || board == 'nano') 'sim.chip' else 'sim.interp',
  ];

  // ----------------------------------------------------------------- views

  Future<Map<String, Object?>> _summary(StoredProject s) async {
    final p = s.project;
    final versions = await store.versions(p.id);
    return {
      'id': p.id,
      'name': p.name,
      'goal': p.goal,
      'board': p.boards.firstOrNull,
      'circuit': ?p.circuit,
      'stage': p.stage,
      'stageTitle': projectStages[p.stage],
      'next': p.nextStep(),
      'versions': versions.length,
      'trusted': s.trusted,
      'updated': s.updated?.toIso8601String(),
    };
  }

  Map<String, Object?> _requirementJson(Requirement r) {
    String? words;
    String? problem;
    if (r.check case final c?) {
      final issues = <LessonIssue>[];
      final check = readCheck(c, 'check', issues);
      if (check != null) {
        words = checkWords(check);
      } else {
        problem = issues.map((i) => '${i.path}: ${i.message}').join('; ');
      }
    }
    return {
      ...r.toJson(),
      'words': ?words,
      'checkProblem': ?problem,
      'state': r.check == null
          ? 'not_checked'
          : r.sim?.passed == true && r.board?.passed == true
          ? 'passed'
          : r.sim?.passed == true
          ? 'passed_sim'
          : r.sim?.passed == false || r.board?.passed == false
          ? 'failed'
          : 'not_run',
    };
  }

  Future<Map<String, Object?>> _view(StoredProject s) async {
    final p = s.project;
    final versions = await store.versions(p.id);
    final circuit = await _circuit(p);
    final checked = p.requirements.where((r) => r.check != null).toList();
    return {
      ...p.toJson()
        ..remove('counters')
        ..['circuitVersions'] = [
          for (final v in p.circuitVersions) v.toJson(withText: false),
        ],
      'requirements': [for (final r in p.requirements) _requirementJson(r)],
      'trusted': s.trusted,
      'created': s.created?.toIso8601String(),
      'updated': s.updated?.toIso8601String(),
      'stage': p.stage,
      'stages': p.stagesJson(),
      'next': p.nextStep(),
      'tests': {
        'checked': checked.length,
        'of': p.requirements.length,
        'simPassed': checked.where((r) => r.sim?.passed == true).length,
        'boardPassed': checked.where((r) => r.board?.passed == true).length,
      },
      'programs': [
        {
          'id': 'main',
          'versions': versions.length,
          'latest': versions.lastOrNull?.number,
          'passed': ?p.passedVersion,
          'onBoard': ?p.boardVersion,
        },
      ],
      'circuitInfo': circuit == null
          ? null
          : {
              'id': circuit['id'],
              'name': circuit['name'],
              'board': circuit['board'],
              'parts': ((circuit['doc'] as Map?)?['parts'] as List?)?.length,
              'program': circuit['program'],
            },
      'photoBytes': p.log.fold<int>(
        0,
        (n, e) => n + e.photos.fold<int>(0, (m, ph) => m + ph.bytes),
      ),
    };
  }

  // -------------------------------------------------------------- commands

  /// `{}`: every project, the one touched last first, each with its stage
  /// and next step, and the id of the one to carry on with.
  Future<Map<String, Object?>> list(Map<String, Object?> args) async {
    final all = (await store.all())
      ..sort((a, b) {
        final t = (b.updated ?? DateTime(0)).compareTo(
          a.updated ?? DateTime(0),
        );
        if (t != 0) return t;
        int n(String id) => int.tryParse(id.substring(1)) ?? 0;
        return n(b.project.id).compareTo(n(a.project.id));
      });
    var bytes = 0;
    for (final s in all) {
      for (final e in s.project.log) {
        for (final ph in e.photos) {
          bytes += ph.bytes;
        }
      }
    }
    return {
      'projects': [for (final s in all) await _summary(s)],
      'last': all.firstOrNull?.project.id,
      'photoBytes': bytes,
    };
  }

  /// `{id}`: the whole project, with its stages, next step, test results,
  /// programs and circuit.
  Future<Map<String, Object?>> show(Map<String, Object?> args) async => {
    'project': await _view(await _load(_id(args))),
  };

  /// `{name?, goal?, board?, lesson?, circuit?, text?, sample?, sketch?,
  /// trusted?}`: a new project. With [lesson], from a lesson: its circuit,
  /// sketch, parts and goal, and its check as the first requirement's
  /// test. With [circuit], a workbench circuit moves into it. With [text],
  /// from a circuit file or a diagram.json. With [sample] and [text], from a
  /// sample's circuit and [sketch]. Else blank: an empty breadboard on
  /// [board], or the board used last.
  Future<Map<String, Object?>> create(Map<String, Object?> args) async {
    final id = await store.newId();
    final p = Project(id: id, name: '');
    String? sketch = optStringArg(args, 'sketch');
    final lessonRef = args['lesson'];
    final circuitId = optStringArg(args, 'circuit');
    final text = optStringArg(args, 'text');
    final sample = optStringArg(args, 'sample');
    if (lessonRef != null) {
      final l = lessons.find('$lessonRef');
      if (l == null) {
        throw ApiError('not_found', 'no lesson $lessonRef, such as uno-06');
      }
      final made = await _run('sim.new', {'lesson': l.id});
      p
        ..circuit = (made['circuit'] as Map)['id'] as String
        ..name = l.title
        ..goal = l.goal
        ..from = 'lesson ${l.id}'
        ..lesson = l.id;
      sketch ??= l.sketch;
      p.requirements.add(
        Requirement(
          id: p.nextId('r'),
          text: 'It does what the lesson asks: ${l.title}',
          check: checkSourceJson(l.check),
        ),
      );
      for (final part in l.parts) {
        p.parts.add(
          ProjectPart(
            kind: part.kind ?? customPartKind(part.name),
            count: part.count,
            name: part.kind == null ? part.name : null,
          ),
        );
      }
    } else if (circuitId != null) {
      final taken = await store.circuitIds();
      if (taken.contains(circuitId)) {
        throw ApiError('exists', 'circuit $circuitId is already in a project');
      }
      final shown = await _run('sim.show', {'id': circuitId});
      final c = (shown['circuit'] as Map).cast<String, Object?>();
      p
        ..circuit = circuitId
        ..name = '${c['name']}'
        ..from = 'circuit $circuitId';
      final program = (c['program'] as Map?)?.cast<String, Object?>();
      sketch ??= program?['sketch'] as String?;
      if (program?['lesson'] case final String lessonId) p.lesson = lessonId;
    } else if (text != null) {
      final made = sample == null
          ? await _run('sim.import', {
              'text': text,
              'name': ?optStringArg(args, 'name'),
            })
          : await _run('sim.new', {
              'circuit': text,
              'name': ?optStringArg(args, 'name'),
              'from': 'sample $sample',
              if (sketch != null)
                'program': {'sketch': sketch, 'label': sample},
            });
      final c = (made['circuit'] as Map).cast<String, Object?>();
      p
        ..circuit = c['id'] as String
        ..name = '${c['name']}'
        ..from = sample == null ? 'file' : 'sample $sample';
    } else {
      final made = await _run('sim.new', {
        'board': ?optStringArg(args, 'board'),
        'name': ?optStringArg(args, 'name'),
      });
      final c = (made['circuit'] as Map).cast<String, Object?>();
      p
        ..circuit = c['id'] as String
        ..name = '${c['name']}'
        ..from = 'blank';
    }
    if (optStringArg(args, 'name') case final name?
        when name.trim().isNotEmpty) {
      p.name = name.trim();
    }
    if (p.name.trim().isEmpty) p.name = 'Project ${id.substring(1)}';
    if (optStringArg(args, 'goal') case final goal?) p.goal = goal.trim();
    final circuit = await _circuit(p);
    final board =
        '${circuit?['board'] ?? optStringArg(args, 'board') ?? 'uno'}';
    p.boards.add(board);
    p.targets.addAll(_targetsFor(board));
    for (final (stage, words, milestone) in projectStartTasks) {
      p.tasks.add(
        ProjectTask(
          id: p.nextId('t'),
          text: words,
          stage: stage,
          milestone: milestone,
        ),
      );
    }
    p.log.add(
      LogEntry(
        id: p.nextId('l'),
        at: _now(),
        text:
            'Started the project${p.from == 'blank' ? '' : ' from ${_fromWords(p.from!)}'}',
        milestone: 'start',
      ),
    );
    final trusted = args['trusted'] != false;
    await store.put(p, trusted: trusted);
    if (sketch != null && sketch.trim().isNotEmpty) {
      await store.addVersion(
        id,
        source: sketch,
        reason: 'start',
        label: 'First version',
      );
    }
    _changed(id);
    return {'project': await _view((await store.get(id))!)};
  }

  String _fromWords(String from) {
    if (from.startsWith('lesson ')) {
      final l = lessons.byId[from.substring(7)];
      return l == null ? from : 'the lesson ${l.title}';
    }
    if (from.startsWith('sample ')) return 'the sample ${from.substring(7)}';
    if (from.startsWith('circuit ')) return 'a workbench circuit';
    return 'a file';
  }

  /// `{id, name?, goal?, boards?, targets?, licence?}`. Setting [licence], to
  /// one or to null for none, marks the maker as asked, so Share asks once.
  Future<Map<String, Object?>> update(Map<String, Object?> args) =>
      _edit(args, (s) {
        final p = s.project;
        if (optStringArg(args, 'name') case final name?) {
          if (name.trim().isEmpty) throw ApiError('invalid', 'name is empty');
          p.name = name.trim();
        }
        if (optStringArg(args, 'goal') case final goal?) p.goal = goal.trim();
        if (args['boards'] case final List list) {
          final unknown = [
            for (final b in list)
              if (boardById('$b') == null) '$b',
          ];
          if (unknown.isNotEmpty || list.isEmpty) {
            throw ApiError(
              'invalid',
              'boards names one or more boards, such as [uno]',
            );
          }
          p.boards
            ..clear()
            ..addAll([for (final b in list) '$b']);
        }
        if (args['targets'] case final List list) {
          final bad = [
            for (final t in list)
              if (t != 'sim.chip' &&
                  t != 'sim.interp' &&
                  !'$t'.startsWith('board:'))
                '$t',
          ];
          if (bad.isNotEmpty) {
            throw ApiError(
              'invalid',
              'a target is sim.chip, sim.interp or board:PORT, not '
                  '${bad.join(', ')}',
            );
          }
          p.targets
            ..clear()
            ..addAll([for (final t in list) '$t']);
        }
        if (args.containsKey('licence')) {
          final l = args['licence'];
          if (l != null && !projectLicences.containsKey(l)) {
            throw ApiError(
              'invalid',
              'licence is ${projectLicences.keys.join(', ')}, or null for none',
            );
          }
          p
            ..licence = l as String?
            ..licenceAsked = true;
        }
        return null;
      });

  /// `{id}`: removes the project, its code versions and its photos. Its
  /// circuit stays, back in the workbench's list.
  Future<Map<String, Object?>> remove(Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      final s = await _load(id);
      await store.remove(id);
      final dir = Directory('${home().path}/projects/$id');
      if (await dir.exists()) await dir.delete(recursive: true);
      _changed(id);
      return {'removed': id, 'circuit': ?s.project.circuit};
    });
  }

  /// `{id}`: marks a project made by an agent or brought in from a file as
  /// the maker's own, so its checks run and its code can be flashed.
  Future<Map<String, Object?>> trust(Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      final s = await _load(id);
      s.trusted = true;
      await store.put(s.project, trusted: true);
      _changed(id);
      return {'project': await _view(s)};
    });
  }

  // ---------------------------------------------------------- requirements

  /// The check in [args], checked against the lesson format, or null when
  /// it is left out or cleared.
  Map<String, Object?>? _checkArg(Map<String, Object?> args) {
    final raw = args['check'];
    if (raw == null) return null;
    if (raw is! Map) throw ApiError('invalid', 'check is an object');
    final issues = <LessonIssue>[];
    final check = readCheck(raw, 'check', issues);
    if (check == null) {
      throw ApiError(
        'invalid',
        'the check is not right: ${issues.map((i) => '${i.path}: ${i.message}').join('; ')}',
      );
    }
    return checkSourceJson(check);
  }

  Requirement _requirement(Project p, Map<String, Object?> args) {
    final rid = stringArg(args, 'req');
    final r = p.requirement(rid);
    if (r == null) {
      throw ApiError('not_found', '${p.id} has no requirement $rid');
    }
    return r;
  }

  /// `{id, text, check?}`: a thing the project must do, with the check
  /// that proves it, in the lesson check format.
  Future<Map<String, Object?>> requireAdd(Map<String, Object?> args) =>
      _edit(args, (s) {
        final text = stringArg(args, 'text').trim();
        final r = Requirement(
          id: s.project.nextId('r'),
          text: text,
          check: _checkArg(args),
        );
        s.project.requirements.add(r);
        return {'requirement': r.id};
      });

  /// `{id, req, text?, check?}`: changes a requirement's words or its
  /// check (null clears it). A new check forgets the old one's results.
  Future<Map<String, Object?>> requireSet(Map<String, Object?> args) =>
      _edit(args, (s) {
        final r = _requirement(s.project, args);
        if (optStringArg(args, 'text') case final t?) {
          if (t.trim().isEmpty) throw ApiError('invalid', 'text is empty');
          r.text = t.trim();
        }
        if (args.containsKey('check')) {
          r
            ..check = _checkArg(args)
            ..sim = null
            ..board = null;
        }
        return {'requirement': r.id};
      });

  /// `{id, req}`.
  Future<Map<String, Object?>> requireRemove(Map<String, Object?> args) =>
      _edit(args, (s) {
        final r = _requirement(s.project, args);
        s.project.requirements.remove(r);
        return {'removed': r.id};
      });

  // ----------------------------------------------------------------- tests

  /// `{id, req?, version?, port?, baud?, seconds?, reading?, seen?,
  /// record?}`: runs the checks. With no [port], [reading] or [seen], every
  /// checked requirement (or [req]) runs in the simulator on code version
  /// [version], the latest by default. With them, on the real board: what
  /// it prints on [port], the meter [reading], or whether the maker [seen]
  /// it, as `omni learn verify --port` does. Results are kept on each
  /// requirement unless [record] is false. A project from a file or an
  /// agent runs no checks until the maker trusts it.
  Future<Map<String, Object?>> test(Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      final s = await _load(id);
      final p = s.project;
      if (!s.trusted) {
        throw ApiError(
          'needs_user',
          '${p.name} came from a file or an agent: open it in the app and '
              'trust it (omni project trust ${p.id}) before its checks run',
        );
      }
      final port = optStringArg(args, 'port');
      final reading = optNumArg(args, 'reading');
      final seen = args['seen'] is bool ? args['seen'] as bool : null;
      final onBoard = port != null || reading != null || seen != null;
      final only = optStringArg(args, 'req');
      final chosen = [
        for (final r in p.requirements)
          if ((only == null || r.id == only) && r.check != null) r,
      ];
      if (only != null && p.requirement(only) == null) {
        throw ApiError('not_found', '${p.id} has no requirement $only');
      }
      if (chosen.isEmpty) {
        throw ApiError(
          'not_found',
          only == null
              ? '${p.name} has no requirement with a check yet'
              : '$only has no check yet',
        );
      }
      if (onBoard && chosen.length > 1 && (reading != null || seen != null)) {
        throw ApiError(
          'invalid',
          'a reading or what you saw is for one requirement: give req',
        );
      }
      final record = args['record'] != false;
      final now = _now();
      final results = <Map<String, Object?>>[];
      int? versionNumber;
      if (onBoard) {
        versionNumber = p.boardVersion;
        for (final r in chosen) {
          final check = readCheck(r.check, 'check', [])!;
          var serial = '';
          if (port != null &&
              (check.kind == 'serial' || check.kind == 'plot')) {
            serial = await _readBoard(port, check, args);
          }
          final result = checkOnBoard(
            check,
            serial: serial,
            reading: reading,
            seen: seen,
          );
          results.add(_testJson(r, result));
          if (record) r.board = _run0(result, now, versionNumber);
        }
      } else {
        final (source, hex, number) = await _programFor(p, args);
        versionNumber = number;
        final circuit = await _circuitText(p);
        if (circuit == null) {
          throw ApiError('not_found', '${p.name} has no circuit any more');
        }
        for (final r in chosen) {
          final check = readCheck(r.check, 'check', [])!;
          final CheckResult result;
          try {
            result = await _checkIsolated(check, circuit, hex, source);
          } on FormatException catch (e) {
            throw ApiError('invalid', 'the program did not load: ${e.message}');
          }
          results.add(_testJson(r, result));
          if (record) r.sim = _run0(result, now, number);
        }
        // Code that first passes a check while it is only on the bench is
        // kept as a version, so the code that passed is never lost.
        if (record &&
            number == null &&
            results.any((r) => r['passed'] == true)) {
          final v = await _save(p, source: source, reason: 'passed');
          versionNumber = v.number;
          for (final r in chosen) {
            if (r.sim case final run?) {
              r.sim = TestRun(
                passed: run.passed,
                at: run.at,
                version: v.number,
                why: run.why,
                result: run.result,
              );
            }
          }
        }
      }
      if (record) {
        await _milestones(p, now, onBoard: onBoard, version: versionNumber);
        await store.put(p);
        _changed(id);
      }
      return {
        'where': onBoard ? 'board' : 'simulator',
        'version': ?versionNumber,
        'results': results,
        'passed': results.where((r) => r['passed'] == true).length,
        'of': results.length,
        'recorded': record,
        'project': await _view(s),
      };
    });
  }

  /// Runs [check] on a session isolate of its own. Static, so the
  /// closure the isolate is sent holds only its arguments, not the
  /// engine.
  static Future<CheckResult> _checkIsolated(
    LessonCheck check,
    String circuit,
    String? hex,
    String source,
  ) => runOnSessionIsolate(
    () => runLessonCheck(check, circuit: circuit, hex: hex, source: source),
    within: null,
    what: 'The check',
  );

  static TestRun _run0(CheckResult r, String at, int? version) => TestRun(
    passed: r.passed,
    at: at,
    version: version,
    why: _whyOf(r),
    result: r.toJson()..remove('serial'),
  );

  static String? _whyOf(CheckResult r) {
    if (r.passed == true) return null;
    if (r.skipped case final s?) return s;
    if (r.todo.isNotEmpty) return r.todo.first;
    final bad = r.lines.where((l) => !l.ok).firstOrNull;
    if (bad != null) return 'Wanted ${bad.want}, saw ${bad.got}';
    final danger = r.problems.firstOrNull;
    return danger?.message;
  }

  Map<String, Object?> _testJson(Requirement r, CheckResult result) => {
    'req': r.id,
    'text': r.text,
    'passed': result.passed,
    'why': ?_whyOf(result),
    'result': result.toJson(),
  };

  /// The program a simulator test runs: the code [version] asked for, the
  /// latest version, or the circuit's own program when there is no
  /// version yet; with the compiled program when it is exactly the
  /// lesson's.
  Future<(String source, String? hex, int? number)> _programFor(
    Project p,
    Map<String, Object?> args,
  ) async {
    final asked = optIntArg(args, 'version');
    final CodeVersion? v = asked != null
        ? await store.version(p.id, asked)
        : (await store.versions(p.id)).lastOrNull;
    if (asked != null && v == null) {
      throw ApiError('not_found', '${p.name} has no code version $asked');
    }
    if (v != null) return (v.source, _shippedHex(p, v.source), v.number);
    final c = p.circuit == null
        ? null
        : await call('sim.show', {'id': p.circuit});
    final program = c?['ok'] == true
        ? ((c!['circuit'] as Map)['program'] as Map?)
        : null;
    final sketch = program?['sketch'] as String?;
    if (sketch == null || sketch.trim().isEmpty) {
      throw ApiError(
        'not_found',
        '${p.name} has no code yet: write it and save a version',
      );
    }
    return (sketch, program?['hex'] as String? ?? _shippedHex(p, sketch), null);
  }

  Future<String> _readBoard(
    String port,
    LessonCheck check,
    Map<String, Object?> args,
  ) async {
    final seconds = optNumArg(args, 'seconds');
    final listenMs = seconds != null
        ? (seconds * 1000).round()
        : boardStartMs + check.runMs;
    final r = await _run('serial.send', {
      'port': port,
      'baud': optIntArg(args, 'baud') ?? check.baud,
      'waitMs': listenMs.clamp(0, 60000),
      'steps': [
        for (final s in check.steps)
          if (s.action == 'send')
            {'atMs': boardStartMs + s.atMs, 'text': s.text},
      ],
    });
    return '${r['text'] ?? ''}';
  }

  /// Ticks the milestone tasks and writes the log lines once, the first
  /// time every check passes in the simulator or on the board.
  Future<void> _milestones(
    Project p,
    String now, {
    required bool onBoard,
    int? version,
  }) async {
    final checked = p.requirements.where((r) => r.check != null).toList();
    if (checked.isEmpty) return;
    final all = checked.every(
      (r) => (onBoard ? r.board : r.sim)?.passed == true,
    );
    if (!all) return;
    if (!onBoard && version != null) p.passedVersion = version;
    _milestone(
      p,
      onBoard ? 'board_pass' : 'sim_pass',
      now,
      extra: !onBoard && version != null ? ' on code version $version' : '',
    );
  }

  /// Ticks [milestone]'s tasks, and logs it the first time it happens.
  void _milestone(
    Project p,
    String milestone,
    String now, {
    String extra = '',
  }) {
    for (final t in p.tasks) {
      if (t.milestone == milestone) t.done ??= now;
    }
    final first = !p.log.any((e) => e.milestone == milestone);
    if (first) {
      p.log.add(
        LogEntry(
          id: p.nextId('l'),
          at: now,
          text: '${projectMilestones[milestone]}$extra',
          milestone: milestone,
        ),
      );
    }
  }

  // ----------------------------------------------------------------- parts

  /// What the project needs, by kind: what its circuit holds (the board
  /// and every part placed), raised to the count listed by hand.
  Future<List<Map<String, Object?>>> _partRows(Project p) async {
    final circuit = await _circuit(p);
    final inCircuit = <String, int>{};
    if (circuit != null) {
      final board = '${circuit['board']}';
      inCircuit[board] = 1;
      final file = (circuit['file'] as Map?)?.cast<String, Object?>();
      for (final part in (file?['parts'] as List? ?? const [])) {
        final kind = '${(part as Map)['kind']}';
        if (kind == placeholderKindId) continue;
        inCircuit[kind] = (inCircuit[kind] ?? 0) + 1;
      }
    }
    final listed = {for (final x in p.parts) x.kind: x};
    final stock = await parts.store.byKind();
    final kinds = [
      ...inCircuit.keys,
      for (final k in listed.keys)
        if (!inCircuit.containsKey(k)) k,
    ];
    return [
      for (final kind in kinds)
        () {
          final mine = listed[kind];
          final placed = inCircuit[kind] ?? 0;
          final count = placed > (mine?.count ?? 0) ? placed : mine!.count;
          final s = stock[kind];
          final onHand = s?.count ?? 0;
          final have = onHand < count ? onHand : count;
          final price = mine?.price ?? s?.price;
          return {
            'kind': kind,
            'name': parts.nameOf(kind, own: mine?.name ?? s?.name),
            'count': count,
            'inCircuit': placed,
            'listed': mine != null,
            'notInCircuit': placed == 0 && mine != null,
            'onHand': onHand,
            'have': have,
            'need': count - have,
            'status': count - have > 0 ? 'need' : 'have',
            'price': ?price,
            'supplier': ?(mine?.supplier ?? s?.supplier),
            'supplierPart': ?(mine?.supplierPart ?? s?.supplierPart),
            'note': ?(mine?.note ?? s?.note),
          };
        }(),
    ];
  }

  static double _money(double v) => double.parse(v.toStringAsFixed(2));

  Map<String, Object?> _partsSummary(List<Map<String, Object?>> rows) {
    var total = 0.0;
    var needed = 0.0;
    var unpriced = 0;
    for (final r in rows) {
      final price = (r['price'] as num?)?.toDouble();
      if (price == null) {
        unpriced++;
        continue;
      }
      total += price * (r['count'] as int);
      needed += price * (r['need'] as int);
    }
    return {
      'total': _money(total),
      'stillNeeded': _money(needed),
      'unpriced': unpriced,
      'needCount': rows.where((r) => (r['need'] as int) > 0).length,
    };
  }

  /// `{id}`: every part the project uses, each marked Have or Need from My
  /// parts, with the total cost and the cost of what is still needed. A
  /// part listed and not placed yet says so.
  Future<Map<String, Object?>> partsView(Map<String, Object?> args) async {
    final s = await _load(_id(args));
    final rows = await _partRows(s.project);
    return {'id': s.project.id, 'parts': rows, ..._partsSummary(rows)};
  }

  /// `{id, kind | name, count?, price?, supplier?, supplierPart?, note?}`:
  /// lists a part by hand, or sets its count, price or supplier for this
  /// project. An empty text clears one.
  Future<Map<String, Object?>> partSet(Map<String, Object?> args) =>
      _edit(args, (s) {
        final kind = parts.kindOf(args);
        final p = s.project;
        var part = p.parts.where((x) => x.kind == kind).firstOrNull;
        if (part == null) {
          part = ProjectPart(kind: kind, count: 1);
          if (kind.startsWith(customPartPrefix)) {
            part.name = optStringArg(args, 'name')?.trim();
          }
          p.parts.add(part);
        }
        if (optIntArg(args, 'count') case final n?) {
          if (n < 1) throw ApiError('invalid', 'count is 1 or more');
          part.count = n;
        }
        if (args.containsKey('price')) {
          final price = optNumArg(args, 'price');
          if (price != null && price < 0) {
            throw ApiError('invalid', 'price is 0 or more');
          }
          part.price = price?.toDouble();
        }
        String? text(String key) => switch (optStringArg(args, key)) {
          final t? when t.trim().isNotEmpty => t.trim(),
          _ => null,
        };
        if (args.containsKey('supplier')) part.supplier = text('supplier');
        if (args.containsKey('supplierPart')) {
          part.supplierPart = text('supplierPart');
        }
        if (args.containsKey('note')) part.note = text('note');
        return {'kind': kind};
      });

  /// `{id, kind}`: takes a part listed by hand off the project. A part the
  /// circuit holds stays, at the circuit's count.
  Future<Map<String, Object?>> partRemove(Map<String, Object?> args) =>
      _edit(args, (s) {
        final kind = stringArg(args, 'kind');
        final before = s.project.parts.length;
        s.project.parts.removeWhere((x) => x.kind == kind);
        if (s.project.parts.length == before) {
          throw ApiError('not_found', '$kind is not listed on ${s.project.id}');
        }
        return {'removed': kind};
      });

  static String _csvCell(Object? v) {
    final t = '${v ?? ''}';
    return t.contains(RegExp(r'[",\n\r]')) ? '"${t.replaceAll('"', '""')}"' : t;
  }

  static String _csv(List<List<Object?>> rows) =>
      '${rows.map((r) => r.map(_csvCell).join(',')).join('\r\n')}\r\n';

  /// `{id, supplier?}`: what is still needed, grouped by supplier, each
  /// with its count, price and total, and as CSV with one row per part:
  /// the supplier's part number, the count and the description, the
  /// columns cart and order tools read. With [supplier], that supplier's
  /// rows alone; with none, every row with the supplier first.
  Future<Map<String, Object?>> order(Map<String, Object?> args) async {
    final s = await _load(_id(args));
    final only = optStringArg(args, 'supplier');
    final rows = [
      for (final r in await _partRows(s.project))
        if ((r['need'] as int) > 0) r,
    ];
    final groups = <String, List<Map<String, Object?>>>{};
    for (final r in rows) {
      groups.putIfAbsent('${r['supplier'] ?? ''}', () => []).add(r);
    }
    final shown = only == null
        ? groups
        : {only: groups[only] ?? const <Map<String, Object?>>[]};
    final out = [
      for (final MapEntry(key: supplier, value: items) in shown.entries)
        {
          'supplier': supplier.isEmpty ? null : supplier,
          'items': [
            for (final r in items)
              {
                'kind': r['kind'],
                'name': r['name'],
                'count': r['need'],
                'supplierPart': ?r['supplierPart'],
                'price': ?r['price'],
                if (r['price'] case final num price)
                  'total': _money((price * (r['need'] as int)).toDouble()),
              },
          ],
          'total': _money(
            items.fold<double>(
              0,
              (n, r) =>
                  n +
                  ((r['price'] as num?)?.toDouble() ?? 0) * (r['need'] as int),
            ),
          ),
        },
    ];
    final csvRows = <List<Object?>>[
      if (only == null)
        ['Supplier', 'Part number', 'Quantity', 'Description']
      else
        ['Part number', 'Quantity', 'Description'],
      for (final g in out)
        for (final i in g['items'] as List)
          [
            if (only == null) g['supplier'],
            (i as Map)['supplierPart'],
            i['count'],
            i['name'],
          ],
    ];
    return {
      'id': s.project.id,
      'groups': out,
      'csv': _csv(csvRows),
      'stillNeeded': _money(
        out.fold<double>(0, (n, g) => n + (g['total'] as double)),
      ),
    };
  }

  /// `{id, kinds?}`: marks what the project still needs (or only [kinds])
  /// as bought: each count goes onto My parts.
  Future<Map<String, Object?>> bought(Map<String, Object?> args) =>
      _edit(args, (s) async {
        final only = args['kinds'] is List
            ? {for (final k in args['kinds'] as List) '$k'}
            : null;
        final added = <Map<String, Object?>>[];
        for (final r in await _partRows(s.project)) {
          final need = r['need'] as int;
          final kind = r['kind'] as String;
          if (need <= 0 || (only != null && !only.contains(kind))) continue;
          final item = await parts.store.get(kind) ?? StockItem(kind: kind);
          item.count += need;
          if (kind.startsWith(customPartPrefix)) {
            item.name ??= r['name'] as String?;
          }
          item.price ??= (r['price'] as num?)?.toDouble();
          item.supplier ??= r['supplier'] as String?;
          item.supplierPart ??= r['supplierPart'] as String?;
          await parts.store.put(item);
          added.add({'kind': kind, 'added': need});
        }
        if (added.isNotEmpty) {
          _core.emit({'event': 'parts.changed'});
        }
        return {'added': added};
      });

  // ------------------------------------------------------------------ code

  /// `{id, version?}`: every code version, oldest first, with which one
  /// passed the checks and which one is on the real board, and the source
  /// of [version], the latest by default.
  Future<Map<String, Object?>> code(Map<String, Object?> args) async {
    final s = await _load(_id(args));
    final p = s.project;
    final versions = await store.versions(p.id);
    final asked = optIntArg(args, 'version');
    final chosen = asked == null
        ? versions.lastOrNull
        : versions.where((v) => v.number == asked).firstOrNull;
    if (asked != null && chosen == null) {
      throw ApiError('not_found', '${p.name} has no code version $asked');
    }
    return {
      'id': p.id,
      'versions': [
        for (final v in versions)
          {
            ...v.toJson(),
            if (v.number == p.passedVersion) 'passed': true,
            if (v.number == p.boardVersion) 'onBoard': true,
          },
      ],
      'version': ?chosen?.toJson(withSource: true),
    };
  }

  Future<CodeVersion> _save(
    Project p, {
    required String source,
    required String reason,
    String? label,
    String? note,
  }) async {
    final last = (await store.versions(p.id)).lastOrNull;
    if (last != null && last.source == source) return last;
    final v = await store.addVersion(
      p.id,
      source: source,
      reason: reason,
      label: label,
      note: note,
    );
    p.log.add(
      LogEntry(
        id: p.nextId('l'),
        at: _now(),
        text:
            'Saved code version ${v.number}${label == null ? '' : ': $label'}',
        milestone: 'version',
      ),
    );
    return v;
  }

  /// Puts [source] on the project's circuit as its program, with the
  /// lesson's compiled program while it is still the lesson's code.
  Future<void> _useOnCircuit(Project p, String source, String label) async {
    final circuit = p.circuit;
    if (circuit == null) return;
    final l = _lessonOf(p);
    if (l != null && sameCode(source, l.sketch)) {
      await call('sim.program', {
        'id': circuit,
        'lesson': l.id,
        'label': label,
      });
    } else {
      await call('sim.program', {
        'id': circuit,
        'sketch': source,
        'label': label,
      });
    }
  }

  /// `{id, source?, label?, note?}`: saves the next code version: [source],
  /// or the circuit's program as the bench has it. Saving the same code as
  /// the latest version gives that version back, and no version is ever
  /// written over.
  Future<Map<String, Object?>> codeSave(Map<String, Object?> args) =>
      _edit(args, (s) async {
        final p = s.project;
        var source = optStringArg(args, 'source');
        if (source == null) {
          final c = await _circuit(p);
          final shown = p.circuit == null
              ? null
              : await call('sim.show', {'id': p.circuit});
          source =
              ((shown?['circuit'] as Map?)?['program'] as Map?)?['sketch']
                  as String?;
          if (c == null || source == null) {
            throw ApiError(
              'invalid',
              'source is required: the bench has no code',
            );
          }
        }
        if (source.trim().isEmpty) throw ApiError('invalid', 'source is empty');
        final before = (await store.versions(p.id)).lastOrNull?.number;
        final v = await _save(
          p,
          source: source,
          reason: 'saved',
          label: optStringArg(args, 'label'),
          note: optStringArg(args, 'note'),
        );
        await _useOnCircuit(p, v.source, 'Version ${v.number}');
        return {'version': v.toJson(), 'same': before == v.number};
      });

  /// `{id, version}`: puts a code version on the project's circuit, so the
  /// workbench runs it.
  Future<Map<String, Object?>> codeUse(Map<String, Object?> args) => _edit(
    args,
    (s) async {
      final n = optIntArg(args, 'version');
      if (n == null) throw ApiError('invalid', 'version is required');
      final v = await store.version(s.project.id, n);
      if (v == null) {
        throw ApiError('not_found', '${s.project.name} has no code version $n');
      }
      await _useOnCircuit(s.project, v.source, 'Version ${v.number}');
      return {'version': v.toJson()};
    },
  );

  /// `{id, port, version?, hex?}`: writes code version [version] (the
  /// latest by default) to the board on [port] and marks it as the one on
  /// the board. The program is [hex] when given (compiled elsewhere), or
  /// the lesson's own while the code is still the lesson's.
  Future<Map<String, Object?>> flash(Map<String, Object?> args) {
    final id = _id(args);
    return _locked(id, () async {
      final s = await _load(id);
      final p = s.project;
      if (!s.trusted) {
        throw ApiError(
          'needs_user',
          '${p.name} came from a file or an agent: trust it before its code '
              'goes on a board',
        );
      }
      final port = stringArg(args, 'port');
      final board = p.boards.firstOrNull ?? 'uno';
      if (board != 'uno' && board != 'nano') {
        throw ApiError(
          'unsupported',
          '${boardById(board)?.name ?? board} has no flasher here yet: build '
              'and flash it from the sample tools until the maker engine '
              'builds every board',
        );
      }
      final (source, shipped, number) = await _programFor(p, args);
      final hex = optStringArg(args, 'hex') ?? shipped;
      if (hex == null) {
        throw ApiError(
          'unsupported',
          'this code needs compiling first: compile version '
              '${number ?? 'the bench code'} and give its HEX',
        );
      }
      final r = await flashHex(port, hex);
      final v = number == null
          ? await _save(p, source: source, reason: 'flash')
          : await store.version(p.id, number);
      final now = _now();
      p.boardVersion = v?.number;
      _milestone(p, 'flash', now);
      p.log.add(
        LogEntry(
          id: p.nextId('l'),
          at: now,
          text: 'Flashed code version ${v?.number} to the board on $port',
          milestone: 'flash_version',
        ),
      );
      await store.put(p);
      _changed(id);
      return {...r, 'version': v?.number, 'project': await _view(s)};
    });
  }

  // ----------------------------------------------------------------- tasks

  ProjectTask _task(Project p, Map<String, Object?> args) {
    final tid = stringArg(args, 'task');
    final t = p.task(tid);
    if (t == null) throw ApiError('not_found', '${p.id} has no task $tid');
    return t;
  }

  String _stageArg(Map<String, Object?> args, {String fallback = 'plan'}) {
    final stage = optStringArg(args, 'stage') ?? fallback;
    if (!projectStages.containsKey(stage)) {
      throw ApiError('invalid', 'stage is ${projectStages.keys.join(', ')}');
    }
    return stage;
  }

  /// `{id, text, stage?}`: a task of the maker's own, at [stage].
  Future<Map<String, Object?>> taskAdd(Map<String, Object?> args) =>
      _edit(args, (s) {
        final t = ProjectTask(
          id: s.project.nextId('t'),
          text: stringArg(args, 'text').trim(),
          stage: _stageArg(args),
        );
        s.project.tasks.add(t);
        return {'task': t.id};
      });

  /// `{id, task, done?, text?, stage?}`: ticks or unticks a task, or
  /// changes its words or stage.
  Future<Map<String, Object?>> taskSet(Map<String, Object?> args) =>
      _edit(args, (s) {
        final t = _task(s.project, args);
        if (args['done'] case final bool done) t.done = done ? _now() : null;
        if (optStringArg(args, 'text') case final text?) {
          if (text.trim().isEmpty) throw ApiError('invalid', 'text is empty');
          t.text = text.trim();
        }
        if (args['stage'] != null) t.stage = _stageArg(args);
        return {'task': t.id};
      });

  /// `{id, task}`.
  Future<Map<String, Object?>> taskRemove(Map<String, Object?> args) =>
      _edit(args, (s) {
        final t = _task(s.project, args);
        s.project.tasks.remove(t);
        return {'removed': t.id};
      });

  // ------------------------------------------------------------- build log

  LogEntry _entry(Project p, Map<String, Object?> args) {
    final eid = stringArg(args, 'entry');
    final e = p.entry(eid);
    if (e == null) throw ApiError('not_found', '${p.id} has no log entry $eid');
    return e;
  }

  /// `{id, text}`: a dated note in the build log.
  Future<Map<String, Object?>> logAdd(Map<String, Object?> args) =>
      _edit(args, (s) {
        final e = LogEntry(
          id: s.project.nextId('l'),
          at: _now(),
          text: stringArg(args, 'text').trim(),
        );
        s.project.log.add(e);
        return {'entry': e.id};
      });

  /// `{id, entry, text}`.
  Future<Map<String, Object?>> logSet(Map<String, Object?> args) =>
      _edit(args, (s) {
        final e = _entry(s.project, args);
        e.text = stringArg(args, 'text').trim();
        return {'entry': e.id};
      });

  /// `{id, entry}`: removes a log entry and its photos.
  Future<Map<String, Object?>> logRemove(Map<String, Object?> args) =>
      _edit(args, (s) async {
        final e = _entry(s.project, args);
        for (final ph in e.photos) {
          await _deletePhoto(s.project.id, ph);
        }
        s.project.log.remove(e);
        return {'removed': e.id};
      });

  /// `{id, entry, path | data, caption?}`: adds a photo to a log entry,
  /// from a file at [path] or base64 [data]. It is turned upright, shrunk
  /// to a long side of [photoLongSide] pixels and stripped of its EXIF,
  /// location included, then kept as a file beside the database and in the
  /// home's backup.
  Future<Map<String, Object?>> photoAdd(Map<String, Object?> args) =>
      _edit(args, (s) async {
        final e = _entry(s.project, args);
        final List<int> bytes;
        final path = optStringArg(args, 'path');
        final data = optStringArg(args, 'data');
        if ((path == null) == (data == null)) {
          throw ApiError('invalid', 'give path or data');
        }
        if (path != null) {
          final f = File(path);
          if (!await f.exists()) throw ApiError('not_found', 'no file $path');
          if (await f.length() > projectPhotoMaxBytes) {
            throw ApiError('invalid', 'a photo is up to 20 MB');
          }
          bytes = await f.readAsBytes();
        } else {
          try {
            bytes = base64Decode(data!);
          } on FormatException {
            throw ApiError('invalid', 'data is base64');
          }
          if (bytes.length > projectPhotoMaxBytes) {
            throw ApiError('invalid', 'a photo is up to 20 MB');
          }
        }
        final KeptPhoto kept;
        try {
          kept = await keepPhotoIsolated(bytes);
        } on PhotoException catch (err) {
          throw ApiError('invalid', err.message);
        }
        final pid = s.project.nextId('ph');
        final file = '$pid.${kept.type}';
        final dir = _photoDir(s.project.id);
        try {
          await dir.create(recursive: true);
          await File('${dir.path}/$file').writeAsBytes(kept.bytes, flush: true);
        } on FileSystemException catch (err) {
          throw ApiError(
            'invalid',
            'Could not keep the photo: ${fileProblem(err)}',
          );
        }
        e.photos.add(
          ProjectPhoto(
            id: pid,
            file: file,
            bytes: kept.bytes.length,
            caption: optStringArg(args, 'caption')?.trim(),
          ),
        );
        return {'photo': pid};
      });

  ({LogEntry entry, ProjectPhoto photo}) _photoOf(Project p, String pid) {
    for (final e in p.log) {
      for (final ph in e.photos) {
        if (ph.id == pid) return (entry: e, photo: ph);
      }
    }
    throw ApiError('not_found', '${p.id} has no photo $pid');
  }

  /// `{id, photo, data?}`: a photo's file, and its bytes as base64 unless
  /// [data] is false.
  Future<Map<String, Object?>> photo(Map<String, Object?> args) async {
    final s = await _load(_id(args));
    final found = _photoOf(s.project, stringArg(args, 'photo'));
    final f = File('${_photoDir(s.project.id).path}/${found.photo.file}');
    if (!await f.exists()) {
      throw ApiError('not_found', 'the photo file is gone');
    }
    return {
      ...found.photo.toJson(),
      'entry': found.entry.id,
      'path': f.path,
      if (args['data'] != false) 'data': base64Encode(await f.readAsBytes()),
    };
  }

  Future<void> _deletePhoto(String id, ProjectPhoto ph) async {
    final f = File('${_photoDir(id).path}/${ph.file}');
    if (await f.exists()) await f.delete();
  }

  /// `{id, photo}`.
  Future<Map<String, Object?>> photoRemove(Map<String, Object?> args) =>
      _edit(args, (s) async {
        final found = _photoOf(s.project, stringArg(args, 'photo'));
        await _deletePhoto(s.project.id, found.photo);
        found.entry.photos.remove(found.photo);
        return {'removed': found.photo.id};
      });

  // --------------------------------------------------------------- circuit

  /// `{id, name, note?}`: keeps a named copy of the circuit as it is now.
  Future<Map<String, Object?>> circuitSave(Map<String, Object?> args) => _edit(
    args,
    (s) async {
      final p = s.project;
      final text = await _circuitText(p);
      if (text == null) throw ApiError('not_found', '${p.name} has no circuit');
      final v = CircuitVersion(
        number: (p.circuitVersions.lastOrNull?.number ?? 0) + 1,
        name: stringArg(args, 'name').trim(),
        at: _now(),
        text: text,
        note: optStringArg(args, 'note')?.trim(),
      );
      p.circuitVersions.add(v);
      p.log.add(
        LogEntry(
          id: p.nextId('l'),
          at: v.at,
          text: 'Saved the circuit as version ${v.number}: ${v.name}',
          milestone: 'circuit_version',
        ),
      );
      return {'circuitVersion': v.number};
    },
  );

  /// `{id, version}`: puts a circuit version back. The circuit as it is
  /// now is saved as a version first, so nothing is lost.
  Future<Map<String, Object?>> circuitRestore(Map<String, Object?> args) =>
      _edit(args, (s) async {
        final p = s.project;
        final n = optIntArg(args, 'version');
        final v = p.circuitVersions.where((c) => c.number == n).firstOrNull;
        if (v == null) {
          throw ApiError('not_found', '${p.name} has no circuit version $n');
        }
        final now = await _circuitText(p);
        final old = p.circuit;
        if (now != null) {
          p.circuitVersions.add(
            CircuitVersion(
              number: p.circuitVersions.last.number + 1,
              name: 'Before going back to version ${v.number}',
              at: _now(),
              text: now,
            ),
          );
        }
        final shown = old == null ? null : await call('sim.show', {'id': old});
        final program = ((shown?['circuit'] as Map?)?['program'] as Map?)
            ?.cast<String, Object?>();
        final made = await _run('sim.new', {
          'circuit': v.text,
          'name': p.name,
          'from': 'project ${p.id}',
          if (program != null &&
              (program['sketch'] != null || program['hex'] != null))
            'program': {
              'label': ?program['label'],
              'sketch': ?program['sketch'],
              'hex': ?program['hex'],
            },
        });
        p.circuit = (made['circuit'] as Map)['id'] as String;
        if (old != null) await call('sim.remove', {'id': old});
        p.log.add(
          LogEntry(
            id: p.nextId('l'),
            at: _now(),
            text: 'Went back to circuit version ${v.number}: ${v.name}',
            milestone: 'circuit_version',
          ),
        );
        return {'circuit': p.circuit};
      });

  // ------------------------------------------------------------------ home

  /// `{id}`: how the finished board joins the home with the Omni Den
  /// firmware: each part the circuit has that the firmware runs, on the
  /// board pin it is wired to, as `board.pins` takes them, and the parts
  /// it cannot set up by itself.
  Future<Map<String, Object?>> homePlan(Map<String, Object?> args) async {
    final s = await _load(_id(args));
    final c = await _circuit(s.project);
    if (c == null) {
      throw ApiError('not_found', '${s.project.name} has no circuit');
    }
    final plan = homePlanOf(c);
    final device = s.project.homeDevice;
    return {
      'id': s.project.id,
      'device': ?device,
      ...plan.toJson(),
      'suggestions': device == null
          ? const <Object?>[]
          : await _homeSuggestions(s.project, plan, device),
    };
  }

  /// Each behaviour requirement of [p] as a rule for [device], in the
  /// shape `suggest.list` gives a habit, so the app offers it the same way:
  /// from its check where it presses or sets an input of the board and
  /// expects a level on an output (`ruleOfCheck`), else from its words
  /// through `rule.parse`. One already put away with Not now, or whose step
  /// an automation of the home already runs, is left out.
  Future<List<Map<String, Object?>>> _homeSuggestions(
    Project p,
    HomePlan plan,
    String device,
  ) async {
    final covered = await suggestions.coveredSteps();
    final out = <Map<String, Object?>>[];
    for (final r in p.requirements) {
      Map<String, Object?>? spec;
      var from = 'check';
      if (r.check case final raw?) {
        final check = readCheck(raw, 'check', []);
        if (check != null) {
          spec = ruleOfCheck(check, plan, device, name: r.text);
        }
      }
      if (spec == null) {
        final parsed = await call('rule.parse', {'text': r.text});
        final made = parsed['spec'];
        if (parsed['ok'] == true &&
            parsed['problem'] == null &&
            made is Map &&
            (made['when'] as List? ?? const []).isNotEmpty &&
            (made['then'] as List? ?? const []).isNotEmpty) {
          spec = {...made.cast<String, Object?>(), 'name': r.text};
          from = 'words';
        }
      }
      if (spec == null) continue;
      final steps = {
        for (final step in spec['then'] as List)
          if (step is Map && step['do'] is String) step['do'] as String,
      };
      if (steps.isNotEmpty && steps.every(covered.contains)) continue;
      final id =
          'sg_${sha256Hex(canonicalJson({'project': p.id, 'requirement': r.id, 'spec': spec})).substring(0, 12)}';
      if (await suggestions.isDismissed(id)) continue;
      final words = await call('rule.words', {'rule': spec});
      out.add({
        'id': id,
        'kind': 'project',
        'words': 'From ${p.name}: ${r.text}',
        'requirement': r.id,
        'from': from,
        'spec': spec,
        'sentence': words['sentence'] ?? const <Object?>[],
      });
    }
    return out;
  }

  /// `{id, device}`: records the Omni Den board in the home the project
  /// became.
  Future<Map<String, Object?>> homeLink(Map<String, Object?> args) => _edit(
    args,
    (s) async {
      final device = stringArg(args, 'device');
      final r = await _run('device.get', {'id': device});
      final d = (r['device'] as Map?)?.cast<String, Object?>() ?? const {};
      s.project.homeDevice = device;
      _milestone(s.project, 'home', _now(), extra: ': ${d['name'] ?? device}');
      return {'device': device};
    },
  );

  /// `{id, device}`: sets the board [device] up with the circuit's parts on
  /// the pins the circuit uses, beside the pins it has already, and links
  /// it to the project. The reply offers each behaviour requirement as a
  /// suggested automation for the board, which `project.home` keeps
  /// offering until it is made or put away.
  Future<Map<String, Object?>> homeApply(Map<String, Object?> args) => _edit(
    args,
    (s) async {
      final device = stringArg(args, 'device');
      final c = await _circuit(s.project);
      if (c == null) {
        throw ApiError('not_found', '${s.project.name} has no circuit');
      }
      final plan = homePlanOf(c);
      if (plan.pins.isEmpty) {
        throw ApiError(
          'invalid',
          'the circuit has no part the firmware sets up on a pin',
        );
      }
      final got = await _run('device.get', {'id': device});
      final d = (got['device'] as Map).cast<String, Object?>();
      final settings = (d['settings'] as Map?)?.cast<String, Object?>() ?? {};
      final pins = {
        ...?(settings['pins'] as Map?)?.cast<String, Object?>(),
        ...plan.pinsJson(),
      };
      final r = await _run('board.pins', {'id': device, 'pins': pins});
      s.project.homeDevice = device;
      _milestone(s.project, 'home', _now(), extra: ': ${d['name'] ?? device}');
      return {
        'device': device,
        'pins': plan.pinsJson(),
        'warnings': r['warnings'] ?? const [],
        'suggestions': await _homeSuggestions(s.project, plan, device),
      };
    },
  );

  // -------------------------------------------------------- export, import

  /// Everything a project file holds, keyed by the path inside the zip.
  Future<ProjectFiles> _files(StoredProject s) async {
    final p = s.project;
    final circuit = p.circuit == null
        ? null
        : await call('sim.export', {'id': p.circuit, 'format': 'circuit'});
    final diagram = p.circuit == null
        ? null
        : await call('sim.export', {'id': p.circuit, 'format': 'diagram'});
    final photos = <String, List<int>>{};
    for (final e in p.log) {
      for (final ph in e.photos) {
        final f = File('${_photoDir(p.id).path}/${ph.file}');
        if (await f.exists()) photos[ph.file] = await f.readAsBytes();
      }
    }
    final rows = await _partRows(p);
    final order = await this.order({'id': p.id});
    return ProjectFiles(
      project: p,
      versions: await store.versions(p.id),
      circuitText: circuit?['ok'] == true ? circuit!['text'] as String? : null,
      diagramText: diagram?['ok'] == true ? diagram!['text'] as String? : null,
      photos: photos,
      partsCsv: _csv([
        [
          'Kind',
          'Name',
          'Count',
          'Have',
          'Need',
          'Price',
          'Supplier',
          'Part number',
          'Note',
        ],
        for (final r in rows)
          [
            r['kind'],
            r['name'],
            r['count'],
            r['have'],
            r['need'],
            r['price'],
            r['supplier'],
            r['supplierPart'],
            r['note'],
          ],
      ]),
      orderCsv: order['csv'] as String,
      checkWords: {
        for (final r in p.requirements)
          if (_requirementJson(r)['words'] case final String w) r.id: w,
      },
      stageTitle: projectStages[p.stage]!,
    );
  }

  /// `{id, to?}`: the project as one zip: the project file, the circuit,
  /// a diagram.json, each code version as a numbered sketch folder, the
  /// build log as markdown with its photos, the parts and order lists as
  /// CSV, and a README written from the goal, requirements and log. Into
  /// the folder [to] when given (never over a file there), else as base64.
  Future<Map<String, Object?>> export(Map<String, Object?> args) async {
    final s = await _load(_id(args));
    final files = await _files(s);
    final bytes = files.zip();
    final name = '${files.folderName}.zip';
    final to = optStringArg(args, 'to');
    if (to == null) {
      return {'name': name, 'bytes': bytes.length, 'data': base64Encode(bytes)};
    }
    final dir = Directory(to);
    if (!await dir.exists()) throw ApiError('not_found', 'no folder $to');
    final file = File('${dir.path}/$name');
    if (await file.exists()) {
      throw ApiError(
        'exists',
        '${file.path} is there already, and an export never writes over a file',
      );
    }
    try {
      await file.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (err) {
      throw ApiError(
        'invalid',
        'Could not write the project into $to: ${fileProblem(err)}. Pick a '
            'folder you can write to',
      );
    }
    return {'name': name, 'bytes': bytes.length, 'file': file.path};
  }

  /// `{path | data}`: a project file (a zip [export] wrote) as a new
  /// project. It opens untrusted, as an automation from an agent does: its
  /// code is not flashed and its checks do not run until the maker trusts
  /// it.
  Future<Map<String, Object?>> import(Map<String, Object?> args) async {
    final path = optStringArg(args, 'path');
    final data = optStringArg(args, 'data');
    if ((path == null) == (data == null)) {
      throw ApiError('invalid', 'give path or data');
    }
    final List<int> bytes;
    if (path != null) {
      final f = File(path);
      if (!await f.exists()) throw ApiError('not_found', 'no file $path');
      if (await f.length() > projectImportMaxBytes) {
        throw ApiError('invalid', 'a project file is up to 200 MB');
      }
      bytes = await f.readAsBytes();
    } else {
      try {
        bytes = base64Decode(data!);
      } on FormatException {
        throw ApiError('invalid', 'data is base64');
      }
    }
    final ProjectFiles files;
    try {
      files = ProjectFiles.unzip(bytes);
    } on FormatException catch (e) {
      throw ApiError('invalid', 'that is not a project file: ${e.message}');
    }
    final id = await store.newId();
    final p = Project.fromJson({...files.project.toJson(), 'id': id});
    p.circuit = null;
    if (files.circuitText case final text?) {
      final made = await _run('sim.import', {
        'text': text,
        'format': 'circuit',
      });
      p.circuit = (made['circuit'] as Map)['id'] as String;
    } else if (files.diagramText case final text?) {
      final made = await _run('sim.import', {
        'text': text,
        'format': 'diagram',
      });
      p.circuit = (made['circuit'] as Map)['id'] as String;
    }
    // The photos the file brought, kept as a photo added here is: upright,
    // shrunk and with no EXIF, since a file from someone else may carry
    // where it was taken. One no decoder reads is left out.
    final dir = _photoDir(id);
    for (final e in p.log) {
      final brought = [...e.photos];
      e.photos.clear();
      for (final ph in brought) {
        final bytes = files.photos[ph.file];
        if (bytes == null) continue;
        final KeptPhoto kept;
        try {
          kept = await keepPhotoIsolated(bytes);
        } on PhotoException {
          continue;
        }
        final file = '${ph.id}.${kept.type}';
        await dir.create(recursive: true);
        await File('${dir.path}/$file').writeAsBytes(kept.bytes, flush: true);
        e.photos.add(
          ProjectPhoto(
            id: ph.id,
            file: file,
            bytes: kept.bytes.length,
            caption: ph.caption,
          ),
        );
      }
    }
    await store.put(p, trusted: false);
    for (final v in files.versions) {
      await store.insertVersion(id, v);
    }
    if (files.versions.lastOrNull case final v?) {
      await _useOnCircuit(p, v.source, 'Version ${v.number}');
    }
    _changed(id);
    return {'project': await _view((await store.get(id))!)};
  }

  // ---------------------------------------------------------------- backup

  /// The circuits the projects draw, so the workbench lists only the rest.
  Future<Set<String>> circuitIds() => store.circuitIds();

  /// What a backup keeps: every project with its code versions, and each
  /// photo as base64 unless [photos] is false.
  Future<List<Map<String, Object?>>> backupJson({bool photos = true}) async {
    final out = <Map<String, Object?>>[];
    final all = (await store.all())
      ..sort((a, b) => a.project.id.compareTo(b.project.id));
    for (final s in all) {
      final p = s.project;
      final files = <String, String>{};
      if (photos) {
        for (final e in p.log) {
          for (final ph in e.photos) {
            final f = File('${_photoDir(p.id).path}/${ph.file}');
            if (await f.exists()) {
              files[ph.file] = base64Encode(await f.readAsBytes());
            }
          }
        }
      }
      out.add({
        'project': p.toJson(),
        'trusted': s.trusted,
        'created': s.created?.toIso8601String(),
        'updated': s.updated?.toIso8601String(),
        'circuitFile': await _circuitText(p),
        'code': [
          for (final v in await store.versions(p.id))
            {...v.toJson(withSource: true)}..remove('lines'),
        ],
        if (photos) 'photos': files,
      });
    }
    return out;
  }

  /// Why [json] is not the projects of a backup, or null when it is.
  static String? backupProblem(Object? json) {
    if (json is! List) return 'projects in a backup is a list of projects';
    for (final (i, e) in json.indexed) {
      if (e is! Map ||
          e['project'] is! Map ||
          (e['project'] as Map)['id'] is! String) {
        return 'projects[$i] needs a project with an id';
      }
      if (e['code'] != null && e['code'] is! List) {
        return 'projects[$i].code is a list of versions';
      }
      for (final v in (e['code'] as List? ?? const [])) {
        if (v is! Map || v['number'] is! int || v['source'] is! String) {
          return 'projects[$i].code needs a number and the source of each version';
        }
      }
    }
    return null;
  }

  /// The photos a restore brought, written once the import is committed.
  final _pendingPhotos = <String, Map<String, String>>{};
  bool _replacePhotos = false;

  /// Takes a backup's projects back: each over the one with its id here,
  /// keeping every code version either has, or, with [replace], exactly
  /// the backup's. A project's circuit is matched by its file, so a
  /// circuit the restore gave a new id is still found.
  Future<int> restore(Object? json, {required bool replace}) async {
    final why = backupProblem(json);
    if (why != null) throw ApiError('invalid', why);
    if (replace) await store.clear();
    _pendingPhotos.clear();
    _replacePhotos = replace;
    final list = json! as List;
    for (final raw in list) {
      final e = (raw as Map).cast<String, Object?>();
      final doc = (e['project'] as Map).cast<String, Object?>();
      final created = DateTime.tryParse('${e['created']}');
      // Ids count up in each home, so another home's p1 is not this home's
      // p1: a project made at another time keeps both, the backup's under a
      // new id, as circuits do.
      final here = replace ? null : await store.get('${doc['id']}');
      final p =
          here != null &&
              (created == null || !here.created!.isAtSameMomentAs(created))
          ? Project.fromJson({...doc, 'id': await store.newId()})
          : Project.fromJson(doc);
      if (e['circuitFile'] case final String text) {
        p.circuit = await _matchCircuit(p.circuit, text, p);
      }
      await store.put(
        p,
        trusted: e['trusted'] != false,
        created: created,
        updated: DateTime.tryParse('${e['updated']}'),
      );
      for (final v in (e['code'] as List? ?? const [])) {
        await store.insertVersion(
          p.id,
          CodeVersion.fromJson((v as Map).cast<String, Object?>()),
        );
      }
      if (e['photos'] case final Map files) {
        _pendingPhotos[p.id] = {
          for (final MapEntry(:key, :value) in files.entries) '$key': '$value',
        };
      }
    }
    return list.length;
  }

  /// The circuit here that is [text]: the one with the project's own id
  /// when it still is, else any circuit that is, else a new one from it.
  Future<String> _matchCircuit(String? id, String text, Project p) async {
    if (id != null) {
      final r = await call('sim.save', {'id': id});
      if (r['ok'] == true && r['text'] == text) return id;
    }
    final listed = await call('sim.list', {'all': true});
    for (final c in (listed['circuits'] as List? ?? const [])) {
      final cid = '${(c as Map)['id']}';
      final r = await call('sim.save', {'id': cid});
      if (r['ok'] == true && r['text'] == text) return cid;
    }
    final made = await _run('sim.new', {
      'circuit': text,
      'name': p.name,
      'from': 'project ${p.id}',
    });
    return (made['circuit'] as Map)['id'] as String;
  }

  /// Writes the photos the last restore brought, once it is committed.
  /// A replace drops every photo folder the backup did not bring.
  Future<void> restorePhotos() async {
    final root = Directory('${home().path}/projects');
    if (_replacePhotos && await root.exists()) {
      final keep = (await store.all()).map((s) => s.project.id).toSet();
      await for (final d in root.list()) {
        final name = d.uri.pathSegments.where((x) => x.isNotEmpty).last;
        if (d is Directory && !keep.contains(name)) {
          await d.delete(recursive: true);
        }
      }
    }
    for (final MapEntry(key: id, value: files) in _pendingPhotos.entries) {
      final dir = _photoDir(id);
      await dir.create(recursive: true);
      for (final MapEntry(key: name, value: data) in files.entries) {
        if (name.contains('/') || name.contains('\\') || name.startsWith('.')) {
          continue;
        }
        await File('${dir.path}/$name')
            .writeAsBytes(base64Decode(data), flush: true);
      }
    }
    _pendingPhotos.clear();
  }
}
