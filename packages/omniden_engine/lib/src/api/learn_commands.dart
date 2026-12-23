import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart'
    show MakerCap, TargetKind, builtInCatalog;
import 'package:omniden_sim/omniden_sim.dart'
    show boardById, loadCircuit, Severity, partKindById;

import 'api_error.dart';
import 'command_args.dart';
import 'engine_core.dart';
import 'error_of.dart' show fileProblem;
import '../learn/lesson.dart';
import '../learn/lesson_check.dart';
import '../learn/lesson_files.dart';
import '../learn/lesson_progress.dart';
import '../learn/lesson_validate.dart';
import '../learn/scenes.dart';
import '../learn/wire_steps.dart';
import '../maker/session/session_commands.dart' show runCheckOnSession;
import '../maker/session/session_runner.dart' show runOnSessionIsolate;
import '../maker/session/session_spec.dart';
import '../maker/wiring_check.dart';
import '../maker/support.dart';

/// Writes a compiled Uno or Nano program to the board on a port, through
/// the engine's flasher.
typedef FlashHex = Future<Map<String, Object?>> Function(
  String port,
  String hex,
);

/// Sends a core API command, for the serial port and the flasher.
typedef CallCommand = Future<Map<String, Object?>> Function(
  String command,
  Map<String, Object?> args,
);

/// The arduino-cli core the shipped programs were built with.
const lessonAvrCore = 'arduino:avr';
const lessonAvrCoreVersion = '1.8.8';

/// How long a board takes to start its program after the port opens and
/// resets it, before a check on the real board starts its clock.
const boardStartMs = 2000;

/// `learn.*`: the lessons built into the engine, the learner's progress,
/// running a lesson's check in the simulator or on the real board, writing
/// a lesson to a board, and moving sketches in and out of a folder.
class LearnCommands {
  LearnCommands(
    this._core, {
    required this.call,
    required this.flashHex,
    LessonSet? lessons,
    MakerSupport Function()? support,
  }) : lessons = lessons ?? builtInLessons,
       _support = support ?? MakerSupport.new;

  final EngineCore _core;
  final CallCommand call;
  final FlashHex flashHex;

  /// What the lesson's board, a real board as the target and this device
  /// can do, for the Build step.
  final MakerSupport Function() _support;
  final LessonSet lessons;

  late final _store = LessonProgressStore(_core.db);

  Map<String, CommandHandler> get commands => {
    'learn.list': list,
    'learn.show': show,
    'learn.wiring': wiring,
    'learn.flash': flash,
    'learn.verify': verify,
    'learn.done': done,
    'learn.kit': kit,
    'learn.sketch': sketch,
    'learn.next': next,
    'learn.export': export,
    'learn.import': import,
    'learn.doctor': doctor,
    'learn.scene': scene,
    'learn.trace': trace,
  };

  static String _now() => DateTime.now().toUtc().toIso8601String();

  Lesson _lesson(Map<String, Object?> args) {
    final ref = args['id'];
    if (ref is! String && ref is! int) {
      throw ApiError('invalid', 'id names a lesson, such as uno-06');
    }
    final lesson = lessons.find('$ref');
    if (lesson == null) {
      throw ApiError(
        'not_found',
        'no lesson $ref. Name it by id (uno-06) or by track and number '
            '(uno 6)',
      );
    }
    return lesson;
  }

  Exercise? _exercise(Lesson l, Map<String, Object?> args) {
    final n = optIntArg(args, 'exercise');
    if (n == null) return null;
    final e = l.exercises.where((e) => e.number == n).firstOrNull;
    if (e == null) {
      throw ApiError(
        'not_found',
        '${l.id} has exercises 1 to ${l.exercises.length}, not $n',
      );
    }
    return e;
  }

  /// `{track?}`: every track and its lessons, each with its state, and the
  /// lesson to do next.
  Future<Map<String, Object?>> list(Map<String, Object?> args) async {
    final only = optStringArg(args, 'track');
    if (only != null && lessons.track(only) == null) {
      throw ApiError(
        'not_found',
        'no track $only. Tracks: ${lessons.tracks.map((t) => t.id).join(', ')}',
      );
    }
    final progress = await _store.all();
    final tracks = [
      for (final t in lessons.tracks)
        if (only == null || t.id == only)
          () {
            final mine = [
              for (final l in lessons.lessons)
                if (l.track == t.id) l,
            ];
            return {
              ...t.toJson(),
              'done': mine.where((l) => progress[l.id]?.done != null).length,
              'of': mine.length,
              'lessons': [
                for (final l in mine)
                  {...l.summaryJson(), 'state': progress[l.id]?.state ?? 'new'},
              ],
            };
          }(),
    ];
    return {'tracks': tracks, 'next': _nextOf(progress, only)?.id};
  }

  Lesson? _nextOf(Map<String, LessonProgress> progress, String? track) =>
      lessons.lessons
          .where((l) => track == null || l.track == track)
          .where((l) => progress[l.id]?.done == null)
          .firstOrNull;

  /// `{id, answers?, program?}`: a whole lesson: its header, sections,
  /// circuit, sketch, exercises and quiz, with the learner's progress, and
  /// each part marked as had or missing. `answers` adds the exercise
  /// answers and the quiz answers; `program` adds the compiled program
  /// (`hex`) the simulator runs.
  Future<Map<String, Object?>> show(Map<String, Object?> args) async {
    final l = _lesson(args);
    final have = (await _store.kit()).toSet();
    final lesson = l.toJson(answers: args['answers'] == true);
    if (args['program'] == true) lesson['hex'] = l.hex;
    lesson['install'] = install(l).toJson();
    lesson['parts'] = [
      for (final p in l.parts)
        {...p.toJson(), if (p.kind != null) 'have': have.contains(p.kind)},
    ];
    return {
      'lesson': lesson,
      'track': lessons.track(l.track)?.toJson(),
      'progress': (await _store.get(l.id)).toJson(),
      'after': _after(l, await _store.all())?.id,
    };
  }

  /// Whether `learn.flash` can put [l] (or its exercise [e]) on the real
  /// board from this device: the board must have a flasher, this device
  /// must reach it, and the lesson must carry a program built for STK500,
  /// as the engine builds no sketch yet. A no from the lesson itself says
  /// `layer: lesson`.
  LayeredSupport install(Lesson l, [Exercise? e]) {
    final flash = _support().answer(
      l.board,
      MakerCap.flash,
      target: TargetKind.board,
    );
    if (!flash.ok) return flash;
    final board = builtInCatalog.board(l.board);
    final hex = e == null ? l.hex : e.answerHex;
    if (hex == null || board.flashBy('stk500') == null) {
      return LayeredSupport.no(
        'This lesson has no program built for the ${board.name} yet, so the '
        'app cannot put it on the board. Upload the sketch from a computer, '
        'as the steps above say.',
        SupportLayer.lesson,
      );
    }
    return const LayeredSupport.yes();
  }

  /// The lesson to go on to from [l]: its `next` when it names one, else
  /// the first lesson after it in track order not done yet, else the first
  /// one not done anywhere.
  Lesson? _after(Lesson l, Map<String, LessonProgress> progress) {
    if (l.next case final id?) return lessons.byId[id];
    final i = lessons.lessons.indexOf(l);
    bool open(Lesson x) => x != l && progress[x.id]?.done == null;
    return lessons.lessons.skip(i + 1).where(open).firstOrNull ??
        lessons.lessons.where(open).firstOrNull;
  }

  /// `{id, exercise?}`: the circuit as connections in plain words, the
  /// same as wiring steps (one run of wire each, with the pins it joins, so
  /// a drawing can light it), the circuit itself as JSON, and any wiring
  /// problem it has before a program runs.
  Future<Map<String, Object?>> wiring(Map<String, Object?> args) async {
    final l = _lesson(args);
    final e = _exercise(l, args);
    final text = e?.circuit ?? l.circuit;
    final load = loadCircuit(text);
    final circuit = load.orThrow;
    String name(String owner, String pin) {
      if (owner == 'board') return 'pin $pin';
      final part = circuit.part(owner);
      final kind = part == null ? null : partKindById[part.kind];
      final label = part?.label;
      final who = label == null ? owner : '$owner ($label)';
      return '$who ${kind?.pin(pin)?.name ?? pin}';
    }

    final problems = circuitProblems(circuit);
    return {
      'lesson': l.id,
      'exercise': ?e?.number,
      'board': circuit.board,
      'connections': [
        for (final n in circuit.nets)
          [for (final p in n.pins) name(p.owner, p.pin)].join(' -> '),
      ],
      'steps': [for (final s in wireSteps(circuit)) s.toJson()],
      'circuit': circuit.toJson(),
      'problems': [
        for (final p in problems)
          if (p.severity == Severity.danger) p.toJson(),
      ],
      if (l.needs.isNotEmpty) 'needs': l.needs,
    };
  }

  /// `{}`, `{id}` or `{kind, args?, board?, values?}`: the scene kinds a
  /// lesson can place, with their parameters; every scene lesson [id]
  /// places, by section, with what each shows; or what one scene shows on
  /// [board] (the Uno by default) with the line's [args] and the learner's
  /// [values].
  Future<Map<String, Object?>> scene(Map<String, Object?> args) async {
    final kind = optStringArg(args, 'kind');
    if (kind != null) {
      if (!lessonSceneKinds.containsKey(kind)) {
        throw ApiError(
          'not_found',
          'no scene $kind. Scenes: ${lessonSceneKinds.keys.join(', ')}',
        );
      }
      final spec = LessonSceneSpec.fromJson({
        'kind': kind,
        'args': args['args'],
      });
      final board = optStringArg(args, 'board') ?? 'uno';
      if (boardById(board) == null) {
        throw ApiError('not_found', 'no board $board');
      }
      final values = args['values'] is Map
          ? objectArg(args, 'values')
          : const <String, Object?>{};
      return {'scene': lessonSceneModel(spec, board: board, values: values)};
    }
    if (args['id'] == null) {
      return {
        'kinds': [for (final k in lessonSceneKinds.values) k.toJson()],
      };
    }
    final l = _lesson(args);
    return {
      'lesson': l.id,
      'scenes': [
        for (final MapEntry(key: section, value: md) in l.sections.entries)
          for (final s in lessonScenesIn(md))
            {
              'section': section,
              'line': s.line,
              ...s.toJson(),
              'scene': lessonSceneKinds[s.kind]?.needsLesson ?? true
                  ? null
                  : lessonSceneModel(s, board: l.board, circuit: l.circuit),
            },
      ],
    };
  }

  /// `{id, pins, exercise?, from_ms?, to_ms?, from_us?, to_us?, spi?,
  /// frames?}`: the level changes on board [pins] (a list, or one pin)
  /// while the lesson's program, or an exercise's answer, runs the way its
  /// check runs, from the simulator's pin history: what a timing scene
  /// draws. `from_us` and `to_us` give a window under a millisecond, `spi`
  /// zooms on that byte the SPI hardware sends from `from_ms` on, and
  /// `frames` adds the frames of LED colours sent in the window, and `ble`
  /// the board's GATT table at the end of the run.
  Future<Map<String, Object?>> trace(Map<String, Object?> args) async {
    final l = _lesson(args);
    final e = _exercise(l, args);
    final raw = args['pins'];
    final pins = switch (raw) {
      final String one => [one],
      final List many => [for (final p in many) '$p'],
      _ => throw ApiError('invalid', 'pins names board pins, such as [D9]'),
    };
    final frames = args['frames'] == true;
    final ble = args['ble'] == true;
    if (pins.isEmpty && !frames && !ble) {
      throw ApiError('invalid', 'pins names at least one pin');
    }
    if (!l.simulates) {
      throw ApiError(
        'unsupported',
        'the simulator has no ${l.lacks.join(' or ')} yet, so ${l.id} '
            'does not run here',
      );
    }
    final board = boardById(l.board)!;
    for (final p in pins) {
      if (board.resolve(p)?.gpio == null) {
        throw ApiError('invalid', '${board.name} has no pin $p');
      }
    }
    final fromMs = optIntArg(args, 'from_ms') ?? 0;
    final toMs = optIntArg(args, 'to_ms') ?? 2000;
    if (fromMs < 0 || toMs <= fromMs || toMs > 90000) {
      throw ApiError('invalid', 'from_ms and to_ms are a window up to 90000');
    }
    final fromUs = optIntArg(args, 'from_us');
    final toUs = optIntArg(args, 'to_us');
    if (fromUs != null || toUs != null) {
      if (fromUs == null || toUs == null) {
        throw ApiError('invalid', 'from_us and to_us go together');
      }
      if (fromUs < 0 || toUs <= fromUs || toUs > 90000000) {
        throw ApiError(
          'invalid',
          'from_us and to_us are a window up to 90000000',
        );
      }
    }
    final spi = optIntArg(args, 'spi');
    if (spi != null && spi < 1) {
      throw ApiError('invalid', 'spi counts the bytes from 1');
    }
    final check = e?.check ?? l.check;
    final circuit = e?.circuit ?? l.circuit;
    final hex = e == null ? l.hex : e.answerHex;
    final source = e?.answer ?? l.sketch;
    final out = await runOnSessionIsolate(
      () => traceLessonPins(
        check,
        circuit: circuit,
        hex: hex,
        source: source,
        pins: pins,
        fromMs: fromMs,
        toMs: toMs,
        fromUs: fromUs,
        toUs: toUs,
        spi: spi,
        frames: frames,
        ble: ble,
      ),
      within: null,
      what: 'The trace',
    );
    return {'lesson': l.id, 'exercise': ?e?.number, ...out};
  }

  /// `{id, port, exercise?}`: writes the lesson's program, or an exercise's
  /// answer, to the board on the USB [port], through the engine's flasher.
  Future<Map<String, Object?>> flash(Map<String, Object?> args) async {
    final l = _lesson(args);
    final e = _exercise(l, args);
    final port = stringArg(args, 'port');
    final can = install(l, e);
    if (!can.ok) throw ApiError('unsupported', can.why!);
    final hex = (e == null ? l.hex : e.answerHex)!;
    final r = await flashHex(port, hex);
    return {
      'lesson': l.id,
      'exercise': ?e?.number,
      ...r,
      'next':
          'Run omni learn verify ${l.id} --port $port to check it on the board',
    };
  }

  /// `{id, exercise?, hex?, source?, port?, baud?, seconds?, reading?,
  /// seen?, record?}`: runs the check. With no [port], [reading] or [seen] it runs in
  /// the simulator, on the lesson's program, on [hex] (an edited sketch
  /// compiled elsewhere), or on [source] (an edited sketch run on the
  /// offline interpreter, where no compiler is reachable). With [port] it reads what the real board prints
  /// for the check's run time plus [boardStartMs], or [seconds], and types
  /// the check's serial steps at their times. A meter check on the board
  /// takes [reading]; a pin or manual check takes [seen]. A pass is saved
  /// to the lesson's progress, unless [record] is false. An exercise in the
  /// simulator with no [source] or [hex] runs its answer and saves nothing.
  Future<Map<String, Object?>> verify(Map<String, Object?> args) async {
    final l = _lesson(args);
    final e = _exercise(l, args);
    final check = e?.check ?? l.check;
    final port = optStringArg(args, 'port');
    final reading = optNumArg(args, 'reading');
    final seen = args['seen'] is bool ? args['seen'] as bool : null;
    final onBoard = port != null || reading != null || seen != null;
    final CheckResult result;
    if (onBoard) {
      var serial = '';
      if (port != null && (check.kind == 'serial' || check.kind == 'plot')) {
        serial = await _readBoard(port, check, args);
      }
      result = checkOnBoard(
        check,
        serial: serial,
        reading: reading,
        seen: seen,
      );
    } else if (!l.simulates) {
      result = CheckResult(
        kind: check.kind,
        passed: null,
        where: 'simulator',
        skipped:
            'The simulator has no ${l.lacks.join(' or ')} yet, so this check '
            'runs only on the real board: give a port',
      );
    } else if (optStringArg(args, 'source') case final source?
        when _shippedHex(l, e, source) == null) {
      final circuit = e?.circuit ?? l.circuit;
      result = await runCheckOnSession(
        check,
        SessionSpec(
          circuit: circuit,
          target: SessionTarget.interp,
          sketch: source,
        ),
      );
    } else if (optStringArg(args, 'hex') == null &&
        !(boardById(l.board)?.hasChipModel ?? true)) {
      // A board with no chip model runs its lessons from their source, as
      // lesson_check does: the lesson's sketch, or the exercise's answer.
      final circuit = e?.circuit ?? l.circuit;
      final source = optStringArg(args, 'source') ?? e?.answer ?? l.sketch;
      result = await runCheckOnSession(
        check,
        SessionSpec(
          circuit: circuit,
          target: SessionTarget.interp,
          sketch: source,
        ),
      );
    } else {
      final hex =
          optStringArg(args, 'hex') ??
          _shippedHex(l, e, optStringArg(args, 'source')) ??
          (e == null ? l.hex : e.answerHex);
      if (hex == null) {
        throw ApiError(
          'not_found',
          '${l.id} has no compiled program in this engine',
        );
      }
      final circuit = e?.circuit ?? l.circuit;
      // A program that is not Intel HEX fails as the session loads it.
      result = await runCheckOnSession(
        check,
        SessionSpec(circuit: circuit, target: SessionTarget.chip, hex: hex),
      );
    }
    final progress = await _store.get(l.id);
    // An exercise in the simulator passes only from the learner's own code:
    // with none, the check runs the exercise's answer to show it works.
    final answerOnly =
        e != null && !onBoard && args['source'] == null && args['hex'] == null;
    final record = args['record'] != false;
    if (record) {
      final now = _now();
      progress.started ??= now;
      if (result.passed == true) {
        if (e != null) {
          if (!answerOnly) progress.exercises[e.number] ??= now;
        } else if (result.where == 'board') {
          progress.boardPassed ??= now;
        } else if (args['hex'] == null &&
            (args['source'] == null ||
                sameCode(args['source']! as String, l.sketch))) {
          progress.simPassed ??= now;
        }
      }
      await _store.put(l.id, progress);
    }
    return {
      'lesson': l.id,
      'exercise': ?e?.number,
      'result': result.toJson(),
      'progress': progress.toJson(),
      'recorded': record,
      if (answerOnly)
        'note':
            'Ran the exercise\'s answer. Give your own code as source (omni '
            'learn verify ${l.id} --exercise ${e.number} --sketch FILE) to '
            'pass the exercise',
    };
  }

  /// The compiled program of the shipped code [source] is, when it is the
  /// lesson's sketch or [e]'s answer with only comments or spaces changed,
  /// so it runs exactly, as compiled, rather than on the interpreter.
  static String? _shippedHex(Lesson l, Exercise? e, String? source) {
    if (source == null) return null;
    if (e != null && sameCode(source, e.answer)) return e.answerHex;
    if (sameCode(source, l.sketch)) return l.hex;
    return null;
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
    final r = await call('serial.send', {
      'port': port,
      'baud': optIntArg(args, 'baud') ?? check.baud,
      'waitMs': listenMs.clamp(0, 60000),
      'steps': [
        for (final s in check.steps)
          if (s.action == 'send')
            {'atMs': boardStartMs + s.atMs, 'text': s.text},
      ],
    });
    if (r['ok'] != true) {
      final error = r['error'];
      throw ApiError(
        error is Map ? '${error['type']}' : 'unreachable',
        error is Map ? '${error['message']}' : 'could not read $port',
      );
    }
    return '${r['text'] ?? ''}';
  }

  /// `{id, quiz?}`: marks the lesson done. [quiz] is the learner's answer
  /// to each question, by choice index, and the reply says which were
  /// right and why.
  Future<Map<String, Object?>> done(Map<String, Object?> args) async {
    final l = _lesson(args);
    final progress = await _store.get(l.id);
    final now = _now();
    Map<String, Object?>? quiz;
    final answers = args['quiz'];
    if (answers != null) {
      if (answers is! List ||
          answers.length != l.quiz.length ||
          answers.any((a) => a is! int)) {
        throw ApiError(
          'invalid',
          'quiz is ${l.quiz.length} answers, each the index of a choice',
        );
      }
      final marks = [
        for (final (i, q) in l.quiz.indexed)
          {
            'question': q.question,
            'right': answers[i] == q.answer,
            'answer': q.choices[q.answer],
            'why': q.why,
          },
      ];
      progress
        ..quizRight = marks.where((m) => m['right'] == true).length
        ..quizOf = marks.length;
      quiz = {
        'right': progress.quizRight,
        'of': progress.quizOf,
        'marks': marks,
      };
    }
    progress
      ..started ??= now
      ..done ??= now
      ..how ??= 'done';
    await _store.put(l.id, progress);
    final following = _after(l, await _store.all());
    return {
      'lesson': l.id,
      'progress': progress.toJson(),
      'quiz': ?quiz,
      'next': following?.id,
      if (progress.simPassed == null &&
          progress.boardPassed == null &&
          l.check.kind != 'manual')
        'note': 'Marked done without its check passing',
    };
  }

  /// `{have?, missing?}`: the part kinds the learner has, after adding
  /// [have] and taking away [missing], each a list of simulator part kinds
  /// (`led`, `button`). The lessons mark each part as had or missing.
  Future<Map<String, Object?>> kit(Map<String, Object?> args) async {
    List<String> kinds(String key) {
      final v = args[key];
      if (v == null) return const [];
      if (v is! List || v.any((k) => k is! String || k.isEmpty)) {
        throw ApiError(
          'invalid',
          '$key is a list of part kinds, such as [led]',
        );
      }
      return v.cast<String>();
    }

    final have = kinds('have');
    final missing = kinds('missing');
    final known = {
      for (final l in lessons.lessons)
        for (final p in l.parts) ?p.kind,
    };
    final unknown = [
      for (final k in [...have, ...missing])
        if (!known.contains(k)) k,
    ];
    if (unknown.isNotEmpty) {
      throw ApiError(
        'not_found',
        'no lesson uses a part called ${unknown.join(', ')}. Parts: '
            '${(known.toList()..sort()).join(', ')}',
      );
    }
    var kit = (await _store.kit()).toSet();
    if (have.isNotEmpty || missing.isNotEmpty) {
      kit = {...kit, ...have}..removeAll(missing);
      await _store.putKit(kit);
    }
    return {'have': kit.toList()..sort()};
  }

  /// `{id, exercise?, source?}`: keeps the learner's own copy of the
  /// lesson's code, or of an exercise's, so it is there when they come
  /// back. [source] the same as the lesson's own code, or left out, puts
  /// the lesson's back. The reply has the copy, or null.
  Future<Map<String, Object?>> sketch(Map<String, Object?> args) async {
    final l = _lesson(args);
    final e = _exercise(l, args);
    final source = optStringArg(args, 'source');
    final key = e == null ? LessonProgress.lessonSketch : '${e.number}';
    final progress = await _store.get(l.id);
    if (source == null || source.trim().isEmpty || source == l.sketch) {
      progress.sketches.remove(key);
    } else {
      progress.sketches[key] = source;
      progress.started ??= _now();
    }
    await _store.put(l.id, progress);
    return {
      'lesson': l.id,
      'exercise': ?e?.number,
      'source': progress.sketches[key],
      'progress': progress.toJson(),
    };
  }

  /// `{track?}`: the first lesson not done, in track order.
  Future<Map<String, Object?>> next(Map<String, Object?> args) async {
    final only = optStringArg(args, 'track');
    if (only != null && lessons.track(only) == null) {
      throw ApiError(
        'not_found',
        'no track $only. Tracks: ${lessons.tracks.map((t) => t.id).join(', ')}',
      );
    }
    final progress = await _store.all();
    final l = _nextOf(progress, only);
    if (l == null) return {'next': null, 'message': 'Every lesson is done'};
    return {
      'next': l.id,
      'lesson': l.summaryJson(),
      'progress': (progress[l.id] ?? LessonProgress()).toJson(),
    };
  }

  /// The folder name a lesson's sketch is exported as, numbered as the
  /// learner's own folders are: `05_serial_led` for a lesson in their plan,
  /// `foundations_03_ohms_law` for one that is not.
  static String folderName(Lesson l, {Exercise? exercise}) {
    final slug = l.slug.replaceAll('-', '_');
    final base = l.plan != null
        ? '${l.plan.toString().padLeft(2, '0')}_$slug'
        : '${l.track}_${l.number.toString().padLeft(2, '0')}_$slug';
    return exercise == null ? base : '${base}_exercise_${exercise.number}';
  }

  /// `{id, to, exercise?}`: writes the lesson's sketch, or an exercise's
  /// answer, as a new numbered sketch folder in [to]. It never writes over
  /// a folder that is there already.
  Future<Map<String, Object?>> export(Map<String, Object?> args) async {
    final l = _lesson(args);
    final e = _exercise(l, args);
    final to = Directory(stringArg(args, 'to'));
    if (!await to.exists()) {
      throw ApiError('not_found', 'no folder ${to.path}');
    }
    final name = folderName(l, exercise: e);
    final dir = Directory('${to.path}/$name');
    if (await dir.exists()) {
      throw ApiError(
        'exists',
        '${dir.path} is there already, and an export never writes over a '
            'sketch',
      );
    }
    final file = File('${dir.path}/$name.ino');
    try {
      await dir.create();
      await file.writeAsString(e?.answer ?? l.sketch, flush: true);
    } on FileSystemException catch (err) {
      throw ApiError(
        'invalid',
        'Could not write the sketch into ${to.path}: '
            '${fileProblem(err)}. Pick a folder you can write to',
      );
    }
    return {
      'lesson': l.id,
      'exercise': ?e?.number,
      'folder': dir.path,
      'file': file.path,
    };
  }

  /// `{from, dryRun?}`: reads the numbered sketch folders already in
  /// [from] (`05_serial_led/05_serial_led.ino`) and marks done each lesson
  /// whose plan number they carry.
  Future<Map<String, Object?>> import(Map<String, Object?> args) async {
    final from = Directory(stringArg(args, 'from'));
    if (!await from.exists()) {
      throw ApiError('not_found', 'no folder ${from.path}');
    }
    final dryRun = args['dryRun'] == true;
    final byPlan = <int, Lesson>{
      for (final l in lessons.lessons)
        if (l.plan != null) l.plan!: l,
    };
    final numbered = RegExp(r'^(\d{2})_');
    final imported = <Map<String, Object?>>[];
    final already = <Map<String, Object?>>[];
    final unmatched = <String>[];
    final taken = <String>{};
    final now = _now();
    final List<String> dirs;
    try {
      dirs = [
        for (final d in from.listSync().whereType<Directory>())
          d.uri.pathSegments.where((s) => s.isNotEmpty).last,
      ]..sort();
    } on FileSystemException catch (err) {
      throw ApiError(
        'invalid',
        'Could not read the sketch folders in ${from.path}: '
            '${fileProblem(err)}. Pick a folder you can read',
      );
    }
    for (final name in dirs) {
      final m = numbered.firstMatch(name);
      if (m == null) continue;
      final sketch = File('${from.path}/$name/$name.ino');
      final l = byPlan[int.parse(m.group(1)!)];
      if (l == null || !await sketch.exists()) {
        unmatched.add(name);
        continue;
      }
      final progress = await _store.get(l.id);
      final entry = {'folder': name, 'lesson': l.id, 'title': l.title};
      // Two folders for one lesson: the second is already done, in a dry
      // run too.
      if (progress.done != null || !taken.add(l.id)) {
        already.add(entry);
        continue;
      }
      imported.add(entry);
      if (dryRun) continue;
      progress
        ..started ??= now
        ..done = now
        ..how = 'import';
      await _store.put(l.id, progress);
    }
    return {
      'dryRun': dryRun,
      'imported': imported,
      'alreadyDone': already,
      'unmatched': unmatched,
    };
  }

  /// `{}`: whether lessons work here: every lesson valid with its compiled
  /// program, arduino-cli with the pinned core for editing code, a serial
  /// port for the real board, and progress that names real lessons.
  Future<Map<String, Object?>> doctor(Map<String, Object?> args) async {
    final checks = <Map<String, Object?>>[];
    void add(String name, bool ok, String detail, {bool needed = true}) =>
        checks.add({
          'name': name,
          'ok': ok,
          'needed': needed,
          'detail': detail,
        });

    final issues = validateLessons(lessons);
    add(
      'lessons',
      issues.isEmpty,
      issues.isEmpty
          ? '${lessons.lessons.length} lessons in ${lessons.tracks.length} '
                'tracks, each with its program'
          : '${issues.length} problems, first: ${issues.first}',
    );
    final skipped = [
      for (final l in lessons.lessons)
        if (!l.simulates) '${l.id} (${l.needs.join(', ')})',
    ];
    add(
      'simulator',
      true,
      skipped.isEmpty
          ? 'every lesson runs in the simulator'
          : '${lessons.lessons.length - skipped.length} lessons run in the '
                'simulator; these wait for a part model: ${skipped.join(', ')}',
      needed: false,
    );
    final (compiles, compiler) = await _compiler();
    add('compiler', compiles, compiler, needed: false);
    final ports = await call('serial.ports', const {});
    final count = ports['ports'] is List ? (ports['ports'] as List).length : 0;
    add(
      'serial ports',
      count > 0,
      count == 0
          ? 'no serial port: plug the board in to flash and check it'
          : count == 1
          ? '1 serial port'
          : '$count serial ports',
      needed: false,
    );
    final unknown = [
      for (final id in (await _store.all()).keys)
        if (lessons.byId[id] == null) id,
    ];
    add(
      'progress',
      unknown.isEmpty,
      unknown.isEmpty
          ? 'progress names only lessons this engine has'
          : 'progress for lessons this engine does not have: ${unknown.join(', ')}. '
                'It is kept for a newer engine',
      needed: false,
    );
    return {
      'ok': checks.every((c) => c['ok'] == true || c['needed'] == false),
      'checks': checks,
    };
  }

  /// Whether arduino-cli is here with the core the shipped programs were
  /// built with, which editing a sketch needs.
  Future<(bool, String)> _compiler() async {
    try {
      final r = await Process.run('arduino-cli', ['core', 'list']);
      if (r.exitCode != 0) return (false, 'arduino-cli did not run');
      final line = '${r.stdout}'
          .split('\n')
          .where((l) => l.startsWith('$lessonAvrCore '))
          .firstOrNull;
      if (line == null) {
        return (
          false,
          'arduino-cli has no $lessonAvrCore core: arduino-cli core install '
              '$lessonAvrCore@$lessonAvrCoreVersion',
        );
      }
      final ok = line.split(RegExp(r'\s+')).contains(lessonAvrCoreVersion);
      return (
        ok,
        ok
            ? 'arduino-cli with $lessonAvrCore $lessonAvrCoreVersion, so edited '
                  'sketches compile as the shipped ones do'
            : 'arduino-cli has another $lessonAvrCore version; the shipped '
                  'programs use $lessonAvrCoreVersion',
      );
    } on ProcessException {
      return (
        false,
        'no arduino-cli: lessons run from their built-in programs, and editing '
            'code needs it',
      );
    }
  }

  /// What a backup keeps: every lesson's progress, by id.
  Future<Map<String, Object?>> backupJson() async => {
    'progress': {
      for (final MapEntry(:key, :value) in (await _store.all()).entries)
        key: value.toJson()..remove('state'),
    },
    'kit': await _store.kit(),
  };

  /// Why [json] is not a lessons section of a backup, or null when it is.
  static String? backupProblem(Object? json) {
    if (json is! Map || json['progress'] is! Map) {
      return 'lessons in a backup is {progress: {lesson id: progress}}';
    }
    for (final MapEntry(:key, :value) in (json['progress'] as Map).entries) {
      if (key is! String || value is! Map) {
        return 'lessons.progress.$key is not a lesson\'s progress';
      }
    }
    return null;
  }

  /// Takes a backup's progress back: merged over what is here lesson by
  /// lesson and step by step, or, with [replace], exactly the backup's.
  Future<int> restore(Object? json, {required bool replace}) async {
    final why = backupProblem(json);
    if (why != null) throw ApiError('invalid', why);
    if (replace) await _store.clear();
    final progress = (json! as Map)['progress'] as Map;
    if ((json as Map)['kit'] case final List kit) {
      final have = [for (final k in kit) '$k'];
      await _store.putKit(replace ? have : {...await _store.kit(), ...have});
    }
    final here = replace
        ? const <String, LessonProgress>{}
        : await _store.all();
    for (final MapEntry(:key, :value) in progress.entries) {
      final theirs = LessonProgress.fromJson(
        (value as Map).cast<String, Object?>(),
      );
      // Merged field by field, so a step done only here is kept.
      await _store.put(key as String, here[key]?.mergedWith(theirs) ?? theirs);
    }
    return progress.length;
  }
}
