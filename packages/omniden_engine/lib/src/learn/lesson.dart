/// The lessons: tracks, lessons, exercises, quizzes and checks, read from
/// the files `lessons/FORMAT.md` describes.
library;

import 'package:yaml/yaml.dart';

/// The seven sections of every lesson, in order.
const lessonSections = [
  'Learn',
  'Wire',
  'Code',
  'Simulate',
  'Build',
  'Try it',
  'Done',
];

/// The kinds of check a lesson or an exercise can have.
const checkKinds = [
  'serial',
  'plot',
  'meter',
  'pin',
  'web',
  'mqtt',
  'display',
  'manual',
];

/// One problem found while reading or validating lessons.
class LessonIssue {
  const LessonIssue(this.path, this.message);

  /// The file, and where in it: `uno/06-button-led/lesson.md: check.steps[0]`.
  final String path;
  final String message;

  Map<String, Object?> toJson() => {'path': path, 'message': message};

  @override
  String toString() => '$path: $message';
}

/// A track: lessons in a fixed order, on one family of boards.
class LessonTrack {
  const LessonTrack({
    required this.id,
    required this.title,
    required this.summary,
    required this.boards,
    this.after = const [],
  });

  final String id;
  final String title;
  final String summary;

  /// The board ids its lessons run on. The first is the one the circuits use.
  final List<String> boards;

  /// The tracks a learner does first.
  final List<String> after;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'summary': summary,
    'boards': boards,
    if (after.isNotEmpty) 'after': after,
  };
}

/// A part the lesson uses, for the "have or missing" list.
class LessonPart {
  const LessonPart(this.name, {this.kind, this.count = 1});

  final String name;

  /// The simulator part kind, when it has one.
  final String? kind;
  final int count;

  Map<String, Object?> toJson() => {
    'name': name,
    'kind': ?kind,
    'count': count,
  };
}

/// One question of a lesson's quiz.
class QuizQuestion {
  const QuizQuestion(this.question, this.choices, this.answer, this.why);

  final String question;
  final List<String> choices;

  /// The index of the right choice.
  final int answer;

  /// Why that choice is right, shown after answering.
  final String why;

  Map<String, Object?> toJson({bool answers = false}) => {
    'question': question,
    'choices': choices,
    if (answers) 'answer': answer,
    if (answers) 'why': why,
  };
}

/// Something the check does to the circuit at a simulated time: press or
/// release a button, type on the serial monitor, move a control, or reset
/// the board.
class CheckStep {
  const CheckStep({
    required this.atMs,
    required this.action,
    this.part,
    this.control,
    this.value,
    this.text,
  });

  final int atMs;

  /// `press`, `release`, `send`, `set`, `reset`, `fetch` (the browser
  /// fetches [text] from the board) or `publish` (the lesson publishes
  /// [text] on topic [part] to the MQTT broker).
  final String action;
  final String? part;
  final String? control;
  final Object? value;
  final String? text;

  /// What a person does on the real board for this step.
  String get words => switch (action) {
    'press' => 'press $part',
    'release' => 'let go of $part',
    'send' => 'type ${_quoted(text ?? '')} in the serial monitor',
    'set' => 'set $part $control to $value',
    'fetch' => 'open ${text ?? '/'} in a browser',
    'publish' => 'publish ${_quoted(text ?? '')} to $part',
    _ => 'press the reset button',
  };

  static String _quoted(String text) =>
      '"${text.replaceAll('\n', '').replaceAll('\r', '')}"';

  Map<String, Object?> toJson() => {
    'at_ms': atMs,
    'action': action,
    'part': ?part,
    'control': ?control,
    'value': ?value,
    'text': ?text,
  };
}

/// One thing a pin check expects of a pin: its level at a time, or, over a
/// window, how many rising edges, what share of the time it is high, or
/// how fast it toggles.
class PinExpect {
  const PinExpect({
    required this.pin,
    this.atMs,
    this.level,
    this.fromMs,
    this.toMs,
    this.edges,
    this.duty,
    this.hz,
  });

  /// The board pin, as the board prints it: `D13`, `A0`.
  final String pin;
  final int? atMs;
  final bool? level;
  final int? fromMs;
  final int? toMs;
  final (num, num)? edges;
  final (num, num)? duty;
  final (num, num)? hz;

  Map<String, Object?> toJson() => {
    'pin': pin,
    'at_ms': ?atMs,
    if (level != null) 'level': level! ? 'high' : 'low',
    'from_ms': ?fromMs,
    'to_ms': ?toMs,
    if (edges case (final a, final b)) 'edges': {'min': a, 'max': b},
    if (duty case (final a, final b)) 'duty': {'min': a, 'max': b},
    if (hz case (final a, final b)) 'hz': {'min': a, 'max': b},
  };
}

/// How a lesson or exercise proves it works. `FORMAT.md` lists every key.
class LessonCheck {
  const LessonCheck({
    required this.kind,
    this.runMs = 3000,
    this.baud = 9600,
    this.steps = const [],
    this.lines = const [],
    this.value,
    this.min,
    this.max,
    this.samples = 1,
    this.measure,
    this.between,
    this.through,
    this.atMs,
    this.pins = const [],
    this.prompt,
    this.allowProblems = const [],
    this.url,
    this.status = 200,
    this.contains = const [],
    this.topic,
    this.part,
  });

  final String kind;

  /// web: the address the browser fetches from the board at [atMs], such
  /// as `/` or `http://garden.local/api`.
  final String? url;

  /// web: the HTTP status the board must answer with.
  final int status;

  /// web: text the page must hold. mqtt: the payloads the board must
  /// publish, in order. display: text the display must show. Each is plain
  /// text or a `/pattern/`.
  final List<String> contains;

  /// mqtt: the topic the board publishes on, `+` and `#` allowed.
  final String? topic;

  /// display: the OLED or LCD that must show [contains].
  final String? part;

  /// How long the simulator runs, in simulated milliseconds.
  final int runMs;

  /// The serial speed the sketch uses, for a run on the real board.
  final int baud;
  final List<CheckStep> steps;

  /// serial: the lines expected, in order.
  final List<String> lines;

  /// plot: the name of the value (`volts` in `volts: 3.3`), or its place
  /// (`1`) in a line of plain numbers.
  final String? value;

  /// plot and meter: the range the value must be in.
  final num? min;
  final num? max;

  /// plot: how many values must arrive, all in range.
  final int samples;

  /// meter: `volts` or `current_ma`.
  final String? measure;

  /// meter volts: the two pins the probes touch, red first.
  final List<String>? between;

  /// meter current_ma: the part the current flows through.
  final String? through;

  /// meter: when the simulator reads the meter. The end of the run when
  /// left out.
  final int? atMs;

  /// pin: what each pin must do.
  final List<PinExpect> pins;

  /// What a person checks on the real board, and the whole check for
  /// manual.
  final String? prompt;

  /// Wiring problem codes this circuit is meant to show. Any other danger
  /// fails the check.
  final List<String> allowProblems;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'run_ms': runMs,
    'baud': baud,
    if (steps.isNotEmpty) 'steps': [for (final s in steps) s.toJson()],
    if (lines.isNotEmpty) 'lines': lines,
    'value': ?value,
    'min': ?min,
    'max': ?max,
    if (kind == 'plot') 'samples': samples,
    'measure': ?measure,
    'between': ?between,
    'through': ?through,
    'at_ms': ?atMs,
    if (pins.isNotEmpty) 'expect': [for (final p in pins) p.toJson()],
    'prompt': ?prompt,
    if (allowProblems.isNotEmpty) 'allow_problems': allowProblems,
    'url': ?url,
    if (kind == 'web') 'status': status,
    if (contains.isNotEmpty) 'contains': contains,
    'topic': ?topic,
    'part': ?part,
  };
}

/// Whether [a] and [b] are the same program once comments and spaces are
/// left out, so an exercise that only changes the wiring is told from one
/// that changes the code.
bool sameCode(String a, String b) {
  String bare(String s) => s
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .replaceAll(RegExp(r'//[^\n]*'), '')
      .replaceAll(RegExp(r'\s+'), '');
  return bare(a) == bare(b);
}

/// One exercise of a lesson's Try it section.
class Exercise {
  const Exercise({
    required this.number,
    required this.slug,
    required this.title,
    required this.task,
    required this.hint,
    required this.check,
    required this.answer,
    this.answerHex,
    this.circuit,
  });

  final int number;
  final String slug;
  final String title;
  final String task;
  final String hint;
  final LessonCheck check;

  /// The answer sketch's source.
  final String answer;

  /// The answer compiled for the lesson's board, as Intel HEX.
  final String? answerHex;

  /// The circuit the exercise uses, when it is not the lesson's.
  final String? circuit;

  Map<String, Object?> toJson({bool answers = false}) => {
    'number': number,
    'slug': slug,
    'title': title,
    'task': task,
    'hint': hint,
    'check': check.toJson(),
    if (circuit != null) 'circuit': circuit,
    if (answers) 'answer': answer,
  };
}

/// A lesson: its header, its seven sections, its circuit, its sketch and
/// its exercises.
class Lesson {
  const Lesson({
    required this.id,
    required this.track,
    required this.number,
    required this.slug,
    required this.title,
    required this.board,
    required this.goal,
    required this.parts,
    required this.check,
    required this.quiz,
    required this.sections,
    required this.circuit,
    required this.sketch,
    required this.exercises,
    required this.folder,
    this.plan,
    this.safety,
    this.needs = const [],
    this.datasheet,
    this.hex,
    this.next,
  });

  /// `<track>-<nn>`, such as `uno-06`.
  final String id;
  final String track;
  final int number;
  final String slug;
  final String title;
  final String board;
  final String goal;

  /// The lesson's number in the learner's own learning plan, which an
  /// import of their sketch folders matches on.
  final int? plan;
  final List<LessonPart> parts;

  /// A safety note shown in front, or null.
  final String? safety;

  /// Part kinds the simulator does not model yet. While any is listed, the
  /// Simulate section runs the circuit without them and the check is not
  /// run in the simulator.
  final List<String> needs;

  /// The datasheet section to read.
  final String? datasheet;
  final LessonCheck check;
  final List<QuizQuestion> quiz;

  /// The markdown of each section, by name, in [lessonSections] order.
  final Map<String, String> sections;

  /// The circuit, in the simulator's format.
  final String circuit;
  final String sketch;

  /// The sketch compiled for [board], as Intel HEX.
  final String? hex;
  final List<Exercise> exercises;

  /// The lesson's folder under `lessons/`: `uno/06-button-led`.
  final String folder;

  /// The lesson after this one, when it is not the next by number.
  final String? next;

  bool get simulates => needs.isEmpty;

  /// The parts the simulator lacks, by the names the lesson gives them:
  /// "HC-SR501 motion sensor" for `pir`.
  List<String> get lacks => [
    for (final kind in needs)
      parts.where((p) => p.kind == kind).firstOrNull?.name ?? kind,
  ];

  /// The folder name an export writes: `06_button_led`.
  String get sketchName =>
      '${number.toString().padLeft(2, '0')}_${slug.replaceAll('-', '_')}';

  Map<String, Object?> summaryJson() => {
    'id': id,
    'track': track,
    'number': number,
    'title': title,
    'board': board,
    'goal': goal,
    'plan': ?plan,
    'check': check.kind,
    'simulates': simulates,
    if (needs.isNotEmpty) 'needs': needs,
    if (needs.isNotEmpty) 'lacks': lacks,
    if (safety != null) 'safety': true,
  };

  Map<String, Object?> toJson({bool answers = false}) => {
    ...summaryJson(),
    'slug': slug,
    'parts': [for (final p in parts) p.toJson()],
    'safety': ?safety,
    'datasheet': ?datasheet,
    'sections': [
      for (final MapEntry(:key, :value) in sections.entries)
        {'title': key, 'markdown': value},
    ],
    'circuit': circuit,
    'sketch': sketch,
    'checkDetail': check.toJson(),
    'exercises': [
      for (final e in exercises)
        {
          ...e.toJson(answers: answers),
          'changesCode': !sameCode(e.answer, sketch),
        },
    ],
    'quiz': [for (final q in quiz) q.toJson(answers: answers)],
    'next': ?next,
  };
}

/// The lesson files, keyed by their path under `lessons/`, read into
/// tracks and lessons. Every problem is collected in [issues], and a lesson
/// with a problem in its header is left out.
class LessonSet {
  LessonSet._(this.tracks, this.lessons, this.issues);

  factory LessonSet.read(Map<String, String> files) {
    final issues = <LessonIssue>[];
    final tracks = _readTracks(files, issues);
    final folders = <String>{};
    for (final path in files.keys) {
      final parts = path.split('/');
      if (parts.length >= 3 && parts[2] == 'lesson.md') {
        folders.add('${parts[0]}/${parts[1]}');
      }
    }
    final lessons = <Lesson>[];
    for (final folder in folders.toList()..sort()) {
      final lesson = _LessonReader(folder, files, issues).read();
      if (lesson != null) lessons.add(lesson);
    }
    final order = {for (final (i, t) in tracks.indexed) t.id: i};
    lessons.sort((a, b) {
      final t = (order[a.track] ?? 999).compareTo(order[b.track] ?? 999);
      return t != 0 ? t : a.number.compareTo(b.number);
    });
    return LessonSet._(tracks, lessons, issues);
  }

  final List<LessonTrack> tracks;

  /// Every lesson, in track order and then by number.
  final List<Lesson> lessons;
  final List<LessonIssue> issues;

  late final Map<String, Lesson> byId = {for (final l in lessons) l.id: l};

  LessonTrack? track(String id) => tracks.where((t) => t.id == id).firstOrNull;

  /// The lesson [ref] names: its id (`uno-06`), or a track and a number
  /// (`uno 6`, `uno/06`), or a number alone when only one track has it.
  Lesson? find(String ref) {
    final text = ref.trim().toLowerCase();
    if (byId[text] case final l?) return l;
    // The track is matched against the known ids, as a greedy pattern
    // would read "uno10" as track "uno1".
    String? track;
    var rest = text;
    for (final t
        in tracks.map((t) => t.id).toList()
          ..sort((a, b) => b.length.compareTo(a.length))) {
      if (text.startsWith(t)) {
        track = t;
        rest = text.substring(t.length);
        break;
      }
    }
    final m = RegExp(r'^[\s/-]*0*(\d+)$').firstMatch(rest);
    if (m == null) return null;
    final number = int.parse(m.group(1)!);
    final matches = [
      for (final l in lessons)
        if (l.number == number && (track == null || l.track == track)) l,
    ];
    return matches.length == 1 ? matches.single : null;
  }
}

List<LessonTrack> _readTracks(
  Map<String, String> files,
  List<LessonIssue> issues,
) {
  const path = 'tracks.yaml';
  final text = files[path];
  if (text == null) {
    issues.add(const LessonIssue(path, 'There is no tracks.yaml.'));
    return const [];
  }
  final Object? doc;
  try {
    doc = _plain(loadYaml(text));
  } on YamlException catch (e) {
    issues.add(LessonIssue(path, 'Not YAML: ${e.message}'));
    return const [];
  }
  final list = doc is Map ? doc['tracks'] : null;
  if (list is! List) {
    issues.add(const LessonIssue(path, 'Needs a list under "tracks".'));
    return const [];
  }
  final out = <LessonTrack>[];
  for (final (i, t) in list.indexed) {
    final r = _Fields(t, '$path: tracks[$i]', issues);
    final id = r.string('id');
    final title = r.string('title');
    final summary = r.string('summary');
    final boards = r.strings('boards');
    if (id == null || title == null || summary == null || boards.isEmpty) {
      continue;
    }
    out.add(
      LessonTrack(
        id: id,
        title: title,
        summary: summary,
        boards: boards,
        after: r.strings('after', required: false),
      ),
    );
  }
  return out;
}

/// YAML maps and lists as plain Dart ones.
Object? _plain(Object? y) => switch (y) {
  YamlMap m => {for (final e in m.entries) '${e.key}': _plain(e.value)},
  YamlList l => [for (final v in l) _plain(v)],
  _ => y,
};

/// Reads typed fields from one map, noting what is missing or wrong.
class _Fields {
  _Fields(Object? map, this.at, this.issues)
    : map = map is Map ? map.cast<String, Object?>() : null {
    if (map is! Map) issues.add(LessonIssue(at, 'Must be a map.'));
  }

  final Map<String, Object?>? map;
  final String at;
  final List<LessonIssue> issues;

  bool has(String key) => map?.containsKey(key) ?? false;
  Object? raw(String key) => map?[key];

  void problem(String key, String message) =>
      issues.add(LessonIssue('$at.$key', message));

  String? string(String key, {bool required = true}) {
    final v = map?[key];
    if (v == null) {
      if (required && map != null) problem(key, 'Is missing.');
      return null;
    }
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is num || v is bool) return '$v';
    problem(key, 'Must be text.');
    return null;
  }

  int? integer(String key, {bool required = true, int min = 0}) {
    final v = map?[key];
    if (v == null) {
      if (required && map != null) problem(key, 'Is missing.');
      return null;
    }
    if (v is int && v >= min) return v;
    problem(key, 'Must be a whole number of at least $min.');
    return null;
  }

  num? number(String key, {bool required = true}) {
    final v = map?[key];
    if (v == null) {
      if (required && map != null) problem(key, 'Is missing.');
      return null;
    }
    if (v is num) return v;
    problem(key, 'Must be a number.');
    return null;
  }

  List<String> strings(String key, {bool required = true}) {
    final v = map?[key];
    if (v == null) {
      if (required && map != null) problem(key, 'Is missing.');
      return const [];
    }
    if (v is String) return [v];
    if (v is List && v.every((e) => e is String || e is num)) {
      return [for (final e in v) '$e'];
    }
    problem(key, 'Must be a list of text.');
    return const [];
  }

  /// `{min, max}` as a pair, or null with a problem noted.
  (num, num)? range(String key) {
    final v = map?[key];
    if (v == null) return null;
    final r = _Fields(v, '$at.$key', issues);
    final lo = r.number('min');
    final hi = r.number('max');
    if (lo == null || hi == null) return null;
    if (lo > hi) {
      problem(key, 'min must not be above max.');
      return null;
    }
    return (lo, hi);
  }

  void onlyKeys(Set<String> keys) {
    for (final k in map?.keys ?? const <String>[]) {
      if (!keys.contains(k)) problem(k, 'Is not a key here.');
    }
  }
}

const _checkKeys = {
  'kind',
  'run_ms',
  'baud',
  'steps',
  'lines',
  'value',
  'min',
  'max',
  'samples',
  'measure',
  'between',
  'through',
  'at_ms',
  'expect',
  'prompt',
  'allow_problems',
  'url',
  'status',
  'contains',
  'topic',
  'part',
};

/// Reads a check map; the result is null when it is not well formed.
LessonCheck? readCheck(Object? raw, String at, List<LessonIssue> issues) {
  final before = issues.length;
  final r = _Fields(raw, at, issues);
  if (r.map == null) return null;
  r.onlyKeys(_checkKeys);
  final kind = r.string('kind');
  if (kind != null && !checkKinds.contains(kind)) {
    r.problem('kind', 'Must be one of ${checkKinds.join(', ')}.');
  }
  final runMs = r.integer('run_ms', required: false, min: 1) ?? 3000;
  if (runMs > maxRunMs) {
    r.problem('run_ms', 'Keep a check to $maxRunMs ms or less.');
  }
  final baud = r.integer('baud', required: false, min: 300) ?? 9600;
  final steps = <CheckStep>[];
  final rawSteps = r.raw('steps');
  if (rawSteps != null && rawSteps is! List) {
    r.problem('steps', 'Must be a list.');
  }
  for (final (i, s) in (rawSteps is List ? rawSteps : const []).indexed) {
    final step = _readStep(s, '$at.steps[$i]', issues);
    if (step != null) steps.add(step);
  }
  for (var i = 1; i < steps.length; i++) {
    if (steps[i].atMs < steps[i - 1].atMs) {
      r.problem('steps', 'Steps must be in time order.');
      break;
    }
  }
  if (steps.isNotEmpty && steps.last.atMs >= runMs) {
    r.problem('steps', 'A step at ${steps.last.atMs} ms is after run_ms.');
  }
  final prompt = r.string('prompt', required: kind == 'manual');
  final allow = r.strings('allow_problems', required: false);

  var lines = const <String>[];
  String? value, measure, through;
  num? min, max;
  var samples = 1;
  List<String>? between;
  int? atMs;
  final pins = <PinExpect>[];
  String? url, topic, part;
  var status = 200;
  var contains = const <String>[];
  void readContains({required bool required}) {
    contains = r.strings('contains', required: required);
    for (final (i, l) in contains.indexed) {
      if (_isPattern(l)) {
        try {
          RegExp(l.substring(1, l.length - 1));
        } on FormatException catch (e) {
          r.problem('contains[$i]', 'Not a pattern: ${e.message}.');
        }
      }
    }
  }

  switch (kind) {
    case 'web':
      url = r.string('url');
      status = r.integer('status', required: false, min: 100) ?? 200;
      atMs = r.integer('at_ms', required: false) ?? runMs ~/ 2;
      if (atMs >= runMs) r.problem('at_ms', 'Is after run_ms.');
      readContains(required: false);
    case 'mqtt':
      topic = r.string('topic');
      samples = r.integer('samples', required: false, min: 1) ?? 1;
      readContains(required: false);
    case 'display':
      part = r.string('part');
      atMs = r.integer('at_ms', required: false);
      readContains(required: true);
    case 'serial':
      lines = r.strings('lines');
      if (r.has('lines') && lines.isEmpty) {
        r.problem('lines', 'Needs at least one line.');
      }
      for (final (i, l) in lines.indexed) {
        if (_isPattern(l)) {
          try {
            RegExp(l.substring(1, l.length - 1));
          } on FormatException catch (e) {
            r.problem('lines[$i]', 'Not a pattern: ${e.message}.');
          }
        }
      }
    case 'plot':
      value = r.string('value');
      min = r.number('min');
      max = r.number('max');
      samples = r.integer('samples', required: false, min: 1) ?? 1;
    case 'meter':
      measure = r.string('measure');
      if (measure != null && measure != 'volts' && measure != 'current_ma') {
        r.problem('measure', 'Must be volts or current_ma.');
      }
      min = r.number('min');
      max = r.number('max');
      atMs = r.integer('at_ms', required: false);
      if (measure == 'volts') {
        between = r.strings('between');
        if (between.length != 2) {
          r.problem('between', 'Names two pins, red probe first.');
        }
      } else if (measure == 'current_ma') {
        through = r.string('through');
      }
      if (prompt == null) {
        r.problem('prompt', 'Says what to measure on the real board.');
      }
    case 'pin':
      final list = r.raw('expect');
      if (list is! List || list.isEmpty) {
        r.problem('expect', 'Needs a list of what the pins do.');
      } else {
        for (final (i, e) in list.indexed) {
          final p = _readPinExpect(e, '$at.expect[$i]', runMs, issues);
          if (p != null) pins.add(p);
        }
      }
      if (prompt == null) {
        r.problem('prompt', 'Says what to look for on the real board.');
      }
  }
  if (min != null && max != null && min > max) {
    r.problem('min', 'min must not be above max.');
  }
  if (kind == null || issues.length > before) return null;
  return LessonCheck(
    kind: kind,
    runMs: runMs,
    baud: baud,
    steps: steps,
    lines: lines,
    value: value,
    min: min,
    max: max,
    samples: samples,
    measure: measure,
    between: between,
    through: through,
    atMs: atMs,
    pins: pins,
    prompt: prompt,
    allowProblems: allow,
    url: url,
    status: status,
    contains: contains,
    topic: topic,
    part: part,
  );
}

/// The longest a check may run, in simulated milliseconds: a minute and a
/// half, so a motion sensor's warm-up of a minute fits.
const maxRunMs = 90000;

bool _isPattern(String line) =>
    line.length >= 2 && line.startsWith('/') && line.endsWith('/');

/// Whether printed [line] is the expected [want]: the same text once both
/// are trimmed, or a full match of a `/pattern/`.
bool serialLineMatches(String want, String line) {
  final got = line.trim();
  if (_isPattern(want)) {
    return RegExp('^(?:${want.substring(1, want.length - 1)})\$').hasMatch(got);
  }
  return got == want.trim();
}

const _stepActions = {
  'press',
  'release',
  'send',
  'set',
  'reset',
  'fetch',
  'publish',
};

CheckStep? _readStep(Object? raw, String at, List<LessonIssue> issues) {
  final before = issues.length;
  final r = _Fields(raw, at, issues);
  if (r.map == null) return null;
  final atMs = r.integer('at_ms');
  final actions = [
    for (final a in _stepActions)
      if (r.has(a)) a,
  ];
  if (actions.length != 1) {
    issues.add(
      LessonIssue(at, 'Needs exactly one of ${_stepActions.join(', ')}.'),
    );
    return null;
  }
  final action = actions.single;
  r.onlyKeys({'at_ms', action, 'control', 'value'});
  String? part, control, text;
  Object? value;
  switch (action) {
    case 'press' || 'release':
      part = r.string(action);
    case 'send':
      final v = r.raw('send');
      if (v is String) {
        text = v;
      } else {
        r.problem('send', 'Must be the text to type.');
      }
    case 'set':
      part = r.string('set');
      control = r.string('control');
      value = r.raw('value');
      if (value is! num && value is! bool && value is! String) {
        r.problem('value', 'Must be a number, true or false, or text.');
      }
    case 'fetch':
      text = r.string('fetch');
    case 'publish':
      part = r.string('publish');
      final v = r.raw('value');
      if (v is String) {
        text = v;
      } else {
        r.problem('value', 'Must be the text to publish.');
      }
    case 'reset':
      if (r.raw('reset') != true) r.problem('reset', 'Must be true.');
  }
  if (atMs == null || issues.length > before) return null;
  return CheckStep(
    atMs: atMs,
    action: action,
    part: part,
    control: control,
    value: value,
    text: text,
  );
}

PinExpect? _readPinExpect(
  Object? raw,
  String at,
  int runMs,
  List<LessonIssue> issues,
) {
  final before = issues.length;
  final r = _Fields(raw, at, issues);
  if (r.map == null) return null;
  r.onlyKeys({
    'pin',
    'at_ms',
    'level',
    'from_ms',
    'to_ms',
    'edges',
    'duty',
    'hz',
  });
  final pin = r.string('pin');
  final atMs = r.integer('at_ms', required: false);
  final levelText = r.string('level', required: false);
  bool? level;
  if (levelText != null) {
    level = switch (levelText) {
      'high' => true,
      'low' => false,
      _ => null,
    };
    if (level == null) r.problem('level', 'Must be high or low.');
  }
  final fromMs = r.integer('from_ms', required: false);
  final toMs = r.integer('to_ms', required: false);
  final edges = r.range('edges');
  final duty = r.range('duty');
  final hz = r.range('hz');
  final isLevel = atMs != null || levelText != null;
  final isWindow = edges != null || duty != null || hz != null;
  if (isLevel == isWindow) {
    issues.add(
      LessonIssue(
        at,
        'Give at_ms with level, or from_ms and to_ms with edges, duty or hz.',
      ),
    );
  } else if (isLevel) {
    if (atMs == null) r.problem('at_ms', 'Is missing.');
    if (levelText == null) r.problem('level', 'Is missing.');
    if (atMs != null && atMs > runMs) r.problem('at_ms', 'Is after run_ms.');
  } else {
    if (fromMs == null) r.problem('from_ms', 'Is missing.');
    if (toMs == null) r.problem('to_ms', 'Is missing.');
    if (fromMs != null && toMs != null) {
      if (toMs <= fromMs) r.problem('to_ms', 'Must be after from_ms.');
      if (toMs > runMs) r.problem('to_ms', 'Is after run_ms.');
    }
    if (duty != null && (duty.$1 < 0 || duty.$2 > 1)) {
      r.problem('duty', 'Is a share from 0 to 1.');
    }
  }
  if (pin == null || issues.length > before) return null;
  return PinExpect(
    pin: pin,
    atMs: atMs,
    level: level,
    fromMs: fromMs,
    toMs: toMs,
    edges: edges,
    duty: duty,
    hz: hz,
  );
}

final _folderName = RegExp(r'^(\d{2})-([a-z0-9]+(?:-[a-z0-9]+)*)$');
final _exerciseName = RegExp(r'^(\d)-([a-z0-9]+(?:-[a-z0-9]+)*)$');
final _trackId = RegExp(r'^[a-z][a-z0-9_]*$');

const _headerKeys = {
  'id',
  'track',
  'number',
  'title',
  'plan',
  'board',
  'goal',
  'parts',
  'safety',
  'needs',
  'datasheet',
  'check',
  'quiz',
  'next',
};

class _LessonReader {
  _LessonReader(this.folder, this.files, this.issues);

  final String folder;
  final Map<String, String> files;
  final List<LessonIssue> issues;

  String get _md => '$folder/lesson.md';

  void _issue(String where, String message) =>
      issues.add(LessonIssue(where, message));

  Lesson? read() {
    final before = issues.length;
    final segments = folder.split('/');
    final track = segments[0];
    final name = _folderName.firstMatch(segments[1]);
    if (!_trackId.hasMatch(track)) {
      _issue(folder, 'The track folder must be a lowercase id.');
    }
    if (name == null) {
      _issue(folder, 'The folder must be <nn>-<slug>, such as 06-button-led.');
      return null;
    }
    final text = files[_md]!.replaceAll('\r\n', '\n');
    if (!text.startsWith('---\n')) {
      _issue(_md, 'Starts with a --- line, then the front matter.');
      return null;
    }
    final end = text.indexOf('\n---\n', 3);
    if (end < 0) {
      _issue(_md, 'The front matter has no closing --- line.');
      return null;
    }
    final Object? header;
    try {
      header = _plain(loadYaml(text.substring(4, end + 1)));
    } on YamlException catch (e) {
      _issue(_md, 'The front matter is not YAML: ${e.message}');
      return null;
    }
    final r = _Fields(header, '$_md: front matter', issues);
    if (r.map == null) return null;
    r.onlyKeys(_headerKeys);
    final id = r.string('id');
    final number = r.integer('number', min: 1);
    final title = r.string('title');
    final board = r.string('board');
    final goal = r.string('goal');
    final plan = r.integer('plan', required: false, min: 1);
    final declaredTrack = r.string('track');
    final number2 = int.parse(name.group(1)!);
    final slug = name.group(2)!;
    final expectedId = '$track-${name.group(1)}';
    if (declaredTrack != null && declaredTrack != track) {
      r.problem('track', 'Is "$declaredTrack" but the folder is in $track/.');
    }
    if (number != null && number != number2) {
      r.problem('number', 'Is $number but the folder says $number2.');
    }
    if (id != null && id != expectedId) {
      r.problem('id', 'Must be $expectedId, from the folder.');
    }
    final parts = <LessonPart>[];
    final rawParts = r.raw('parts');
    if (rawParts is List) {
      for (final (i, p) in rawParts.indexed) {
        final f = _Fields(p, '$_md: front matter.parts[$i]', issues);
        f.onlyKeys({'name', 'kind', 'count'});
        final partName = f.string('name');
        if (partName == null) continue;
        parts.add(
          LessonPart(
            partName,
            kind: f.string('kind', required: false),
            count: f.integer('count', required: false, min: 1) ?? 1,
          ),
        );
      }
    } else if (rawParts != null) {
      r.problem('parts', 'Must be a list.');
    } else {
      r.problem('parts', 'Is missing. Write [] for a board alone.');
    }
    final safety = r.string('safety', required: false);
    final needs = r.strings('needs', required: false);
    final datasheet = r.string('datasheet', required: false);
    final next = r.string('next', required: false);
    final check = readCheck(r.raw('check'), '$_md: check', issues);
    final quiz = _readQuiz(r.raw('quiz'));
    final sections = _readSections(text.substring(end + 5));
    final circuit = files['$folder/circuit.yaml'];
    if (circuit == null) _issue(folder, 'There is no circuit.yaml.');
    final sketch = files['$folder/sketch/sketch.ino'];
    if (sketch == null) _issue(folder, 'There is no sketch/sketch.ino.');
    final exercises = _readExercises();
    if (issues.length > before ||
        id == null ||
        title == null ||
        board == null ||
        goal == null ||
        check == null) {
      return null;
    }
    return Lesson(
      id: id,
      track: track,
      number: number2,
      slug: slug,
      title: title,
      board: board,
      goal: goal,
      plan: plan,
      parts: parts,
      safety: safety,
      needs: needs,
      datasheet: datasheet,
      check: check,
      quiz: quiz,
      sections: sections,
      circuit: circuit!,
      sketch: sketch!,
      hex: files['$folder/sketch/sketch.hex'],
      exercises: exercises,
      folder: folder,
      next: next,
    );
  }

  List<QuizQuestion> _readQuiz(Object? raw) {
    final at = '$_md: quiz';
    if (raw is! List) {
      _issue(at, 'Needs a list of three questions.');
      return const [];
    }
    if (raw.length != 3) _issue(at, 'Has ${raw.length} questions, not 3.');
    final out = <QuizQuestion>[];
    for (final (i, q) in raw.indexed) {
      final f = _Fields(q, '$at[$i]', issues);
      f.onlyKeys({'question', 'choices', 'answer', 'why'});
      final question = f.string('question');
      final choices = f.strings('choices');
      final answer = f.integer('answer');
      final why = f.string('why');
      if (choices.isNotEmpty && (choices.length < 2 || choices.length > 5)) {
        f.problem('choices', 'Gives 2 to 5 choices.');
      }
      if (answer != null && answer >= choices.length) {
        f.problem('answer', 'Is the index of a choice, from 0.');
      }
      if (question == null || answer == null || why == null) continue;
      out.add(QuizQuestion(question, choices, answer, why));
    }
    return out;
  }

  /// The `## ` sections, which must be the seven, in order, each with text.
  Map<String, String> _readSections(String body) {
    final out = <String, String>{};
    final heading = RegExp(r'^## (.+?)\s*$', multiLine: true);
    final found = heading.allMatches(body).toList();
    if (found.isEmpty ||
        body.substring(0, found.first.start).trim().isNotEmpty) {
      _issue(_md, 'The text after the front matter starts with ## Learn.');
    }
    for (var i = 0; i < found.length; i++) {
      final name = found[i].group(1)!;
      final end = i + 1 < found.length ? found[i + 1].start : body.length;
      out[name] = body.substring(found[i].end, end).trim();
    }
    final names = out.keys.toList();
    if (names.length != lessonSections.length ||
        !Iterable.generate(names.length)
            .every((i) => names[i] == lessonSections[i])) {
      _issue(
        _md,
        'The sections must be ${lessonSections.join(', ')}, in that order, '
        'each once. Found: ${found.map((m) => m.group(1)).join(', ')}.',
      );
    }
    for (final MapEntry(:key, :value) in out.entries) {
      if (value.isEmpty) _issue(_md, 'The $key section is empty.');
    }
    return out;
  }

  List<Exercise> _readExercises() {
    final prefix = '$folder/exercises/';
    final names = <String>{};
    for (final path in files.keys) {
      if (path.startsWith(prefix)) {
        names.add(path.substring(prefix.length).split('/').first);
      }
    }
    final out = <Exercise>[];
    for (final name in names.toList()..sort()) {
      final dir = '$prefix$name';
      final m = _exerciseName.firstMatch(name);
      if (m == null) {
        _issue(dir, 'An exercise folder is <n>-<slug>, such as 1-faster.');
        continue;
      }
      final yamlPath = '$dir/exercise.yaml';
      final text = files[yamlPath];
      if (text == null) {
        _issue(dir, 'There is no exercise.yaml.');
        continue;
      }
      final Object? doc;
      try {
        doc = _plain(loadYaml(text));
      } on YamlException catch (e) {
        _issue(yamlPath, 'Not YAML: ${e.message}');
        continue;
      }
      final f = _Fields(doc, yamlPath, issues);
      f.onlyKeys({'title', 'task', 'hint', 'check'});
      final title = f.string('title');
      final task = f.string('task');
      final hint = f.string('hint');
      final check = readCheck(f.raw('check'), '$yamlPath: check', issues);
      final answer = files['$dir/answer/answer.ino'];
      if (answer == null) _issue(dir, 'There is no answer/answer.ino.');
      if (title == null ||
          task == null ||
          hint == null ||
          check == null ||
          answer == null) {
        continue;
      }
      out.add(
        Exercise(
          number: int.parse(m.group(1)!),
          slug: m.group(2)!,
          title: title,
          task: task,
          hint: hint,
          check: check,
          answer: answer,
          answerHex: files['$dir/answer/answer.hex'],
          circuit: files['$dir/circuit.yaml'],
        ),
      );
    }
    final numbers = [for (final e in out) e.number];
    for (var i = 0; i < numbers.length; i++) {
      if (numbers[i] != i + 1) {
        _issue('${prefix}x', 'Exercises are numbered 1, 2, 3 in order.');
        break;
      }
    }
    if (out.length < 2 || out.length > 3) {
      _issue(folder, 'Has ${out.length} exercises; a lesson has 2 or 3.');
    }
    return out;
  }
}
