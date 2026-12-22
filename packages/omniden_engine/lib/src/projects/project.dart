/// A maker's project: everything around one workbench circuit. What it is
/// for, what it must do and the checks that prove it, the parts, the
/// tasks, the build log and the Omni Den device it becomes. Code versions
/// are kept apart, a row each, so none is ever written over.
library;

/// The stages a project goes through, in order, with the words for each.
/// A stage never locks the next one.
const projectStages = {
  'plan': 'Plan',
  'breadboard': 'Breadboard',
  'code': 'Code',
  'simulate': 'Simulate',
  'board': 'Real board',
  'final': 'Final build',
  'done': 'Done',
};

/// The milestones that tick a task by themselves, with the log line each
/// writes the first time it happens.
const projectMilestones = {
  'sim_pass': 'Every check passed in the simulator',
  'flash': 'Flashed the real board',
  'board_pass': 'Every check passed on the real board',
  'home': 'Added to the home',
};

/// The tasks a new project starts with, one or two per stage, each by its
/// stage and the milestone that ticks it, if any.
const projectStartTasks = [
  ('plan', 'Write the goal and what it must do', null),
  ('plan', 'List the parts', null),
  ('breadboard', 'Wire the circuit on the bench', null),
  ('code', 'Write the code', null),
  ('simulate', 'Checks pass in the simulator', 'sim_pass'),
  ('board', 'Flash the real board', 'flash'),
  ('board', 'Checks pass on the real board', 'board_pass'),
  ('final', 'Make it permanent on a board that does not fall apart', null),
  ('done', 'Add it to your home', 'home'),
];

/// The licences Share offers. None is chosen until the maker picks one.
const projectLicences = {
  'open_hardware': 'An open hardware licence',
  'share_alike': 'A share-alike licence',
  'public_domain': 'Public domain',
};

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

int? _int(Object? v) => v is num ? v.toInt() : null;

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};

List<Map<String, Object?>> _maps(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) e.cast<String, Object?>(),
];

/// The last run of one requirement's check, in the simulator or on the
/// real board.
class TestRun {
  TestRun({
    required this.passed,
    required this.at,
    this.version,
    this.why,
    this.result,
  });

  factory TestRun.fromJson(Map<String, Object?> json) => TestRun(
    passed: json['passed'] as bool?,
    at: '${json['at']}',
    version: _int(json['version']),
    why: _text(json['why']),
    result: json['result'] is Map ? _map(json['result']) : null,
  );

  /// True, false, or null when it could not run or waits on the maker.
  final bool? passed;
  final String at;

  /// The code version it ran, when it ran one.
  final int? version;

  /// One line on what failed, or what to do, when it did not pass.
  final String? why;

  /// The check's whole result, as `CheckResult.toJson()`.
  final Map<String, Object?>? result;

  Map<String, Object?> toJson() => {
    'passed': passed,
    'at': at,
    'version': ?version,
    'why': ?why,
    'result': ?result,
  };
}

/// One thing the project must do, with the check that proves it.
class Requirement {
  Requirement({
    required this.id,
    required this.text,
    this.check,
    this.sim,
    this.board,
  });

  factory Requirement.fromJson(Map<String, Object?> json) => Requirement(
    id: '${json['id']}',
    text: '${json['text'] ?? ''}',
    check: json['check'] is Map ? _map(json['check']) : null,
    sim: json['sim'] is Map ? TestRun.fromJson(_map(json['sim'])) : null,
    board: json['board'] is Map ? TestRun.fromJson(_map(json['board'])) : null,
  );

  final String id;
  String text;

  /// The check in the lesson format (`lessons/FORMAT.md`, Checks), or null
  /// while the requirement is not checked yet.
  Map<String, Object?>? check;
  TestRun? sim;
  TestRun? board;

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    'check': ?check,
    'sim': ?sim?.toJson(),
    'board': ?board?.toJson(),
  };
}

/// A part the project lists by hand, on top of what its circuit holds:
/// one not placed yet, or a count, price or supplier of its own.
class ProjectPart {
  ProjectPart({
    required this.kind,
    this.count = 1,
    this.name,
    this.price,
    this.supplier,
    this.supplierPart,
    this.note,
  });

  factory ProjectPart.fromJson(Map<String, Object?> json) => ProjectPart(
    kind: '${json['kind']}',
    count: _int(json['count']) ?? 1,
    name: _text(json['name']),
    price: (json['price'] as num?)?.toDouble(),
    supplier: _text(json['supplier']),
    supplierPart: _text(json['supplierPart']),
    note: _text(json['note']),
  );

  final String kind;
  int count;
  String? name;
  double? price;
  String? supplier;
  String? supplierPart;
  String? note;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'count': count,
    'name': ?name,
    'price': ?price,
    'supplier': ?supplier,
    'supplierPart': ?supplierPart,
    'note': ?note,
  };
}

/// One task of the checklist.
class ProjectTask {
  ProjectTask({
    required this.id,
    required this.text,
    required this.stage,
    this.done,
    this.milestone,
  });

  factory ProjectTask.fromJson(Map<String, Object?> json) => ProjectTask(
    id: '${json['id']}',
    text: '${json['text'] ?? ''}',
    stage: projectStages.containsKey(json['stage'])
        ? json['stage'] as String
        : 'plan',
    done: _text(json['done']),
    milestone: _text(json['milestone']),
  );

  final String id;
  String text;
  String stage;

  /// When it was ticked, or null.
  String? done;

  /// The milestone in [projectMilestones] that ticks it by itself.
  final String? milestone;

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    'stage': stage,
    'done': ?done,
    'milestone': ?milestone,
  };
}

/// One photo of a log entry, kept as a file beside the database.
class ProjectPhoto {
  ProjectPhoto({
    required this.id,
    required this.file,
    required this.bytes,
    this.caption,
  });

  factory ProjectPhoto.fromJson(Map<String, Object?> json) => ProjectPhoto(
    id: '${json['id']}',
    file: '${json['file']}',
    bytes: _int(json['bytes']) ?? 0,
    caption: _text(json['caption']),
  );

  final String id;

  /// The file's name in the project's photo folder.
  final String file;
  final int bytes;
  String? caption;

  Map<String, Object?> toJson() => {
    'id': id,
    'file': file,
    'bytes': bytes,
    'caption': ?caption,
  };
}

/// One dated entry of the build log.
class LogEntry {
  LogEntry({
    required this.id,
    required this.at,
    required this.text,
    this.milestone,
    List<ProjectPhoto>? photos,
  }) : photos = photos ?? [];

  factory LogEntry.fromJson(Map<String, Object?> json) => LogEntry(
    id: '${json['id']}',
    at: '${json['at']}',
    text: '${json['text'] ?? ''}',
    milestone: _text(json['milestone']),
    photos: [for (final p in _maps(json['photos'])) ProjectPhoto.fromJson(p)],
  );

  final String id;
  final String at;
  String text;

  /// What the app wrote it for, by itself (`sim_pass`, `flash`, `version`,
  /// `circuit_version`), or null for the maker's own.
  final String? milestone;
  final List<ProjectPhoto> photos;

  Map<String, Object?> toJson() => {
    'id': id,
    'at': at,
    'text': text,
    'milestone': ?milestone,
    if (photos.isNotEmpty) 'photos': [for (final p in photos) p.toJson()],
  };
}

/// A named copy of the circuit at one moment.
class CircuitVersion {
  CircuitVersion({
    required this.number,
    required this.name,
    required this.at,
    required this.text,
    this.note,
  });

  factory CircuitVersion.fromJson(Map<String, Object?> json) => CircuitVersion(
    number: _int(json['number']) ?? 0,
    name: '${json['name'] ?? ''}',
    at: '${json['at']}',
    text: '${json['text'] ?? ''}',
    note: _text(json['note']),
  );

  final int number;
  final String name;
  final String at;

  /// The circuit file, as `sim.save` writes it.
  final String text;
  final String? note;

  Map<String, Object?> toJson({bool withText = true}) => {
    'number': number,
    'name': name,
    'at': at,
    'note': ?note,
    if (withText) 'text': text,
  };
}

/// The project document, as the engine keeps it in `ProjectRecords`.
class Project {
  Project({
    required this.id,
    required this.name,
    this.goal = '',
    this.circuit,
    List<String>? boards,
    List<String>? targets,
    this.from,
    this.lesson,
    this.passedVersion,
    this.boardVersion,
    this.homeDevice,
    this.licence,
    this.licenceAsked = false,
    List<Requirement>? requirements,
    List<ProjectPart>? parts,
    List<ProjectTask>? tasks,
    List<LogEntry>? log,
    List<CircuitVersion>? circuitVersions,
    Map<String, int>? counters,
  }) : boards = boards ?? [],
       targets = targets ?? [],
       requirements = requirements ?? [],
       parts = parts ?? [],
       tasks = tasks ?? [],
       log = log ?? [],
       circuitVersions = circuitVersions ?? [],
       counters = counters ?? {};

  factory Project.fromJson(Map<String, Object?> json) => Project(
    id: '${json['id']}',
    name: '${json['name'] ?? ''}',
    goal: '${json['goal'] ?? ''}',
    circuit: _text(json['circuit']),
    boards: [
      if (json['boards'] is List)
        for (final b in json['boards'] as List) '$b',
    ],
    targets: [
      if (json['targets'] is List)
        for (final t in json['targets'] as List) '$t',
    ],
    from: _text(json['from']),
    lesson: _text(json['lesson']),
    passedVersion: _int(json['passedVersion']),
    boardVersion: _int(json['boardVersion']),
    homeDevice: _text(json['homeDevice']),
    licence: projectLicences.containsKey(json['licence'])
        ? json['licence'] as String
        : null,
    licenceAsked: json['licenceAsked'] == true,
    requirements: [
      for (final r in _maps(json['requirements'])) Requirement.fromJson(r),
    ],
    parts: [for (final p in _maps(json['parts'])) ProjectPart.fromJson(p)],
    tasks: [for (final t in _maps(json['tasks'])) ProjectTask.fromJson(t)],
    log: [for (final e in _maps(json['log'])) LogEntry.fromJson(e)],
    circuitVersions: [
      for (final v in _maps(json['circuitVersions']))
        CircuitVersion.fromJson(v),
    ],
    counters: {
      for (final MapEntry(:key, :value) in _map(json['counters']).entries)
        if (value is int) key: value,
    },
  );

  final String id;
  String name;
  String goal;

  /// The workbench circuit the project's views draw, by its `sim.*` id.
  String? circuit;

  /// The boards chosen, the circuit's own first. Several boards in a
  /// project live as several boards inside its one circuit.
  final List<String> boards;

  /// Where its program runs: `sim.chip`, `sim.interp` or `board:<port>`,
  /// the maker engine's target ids.
  final List<String> targets;

  /// What it was started from: `lesson uno-10`, `sample blink`, `file`,
  /// `circuit c3` or `blank`.
  String? from;

  /// The lesson it came from, whose compiled program runs its code exactly
  /// while the code is still the lesson's.
  String? lesson;

  /// The code version every check last passed on in the simulator, and the
  /// version on the real board.
  int? passedVersion;
  int? boardVersion;

  /// The Omni Den device the board became in the home.
  String? homeDevice;

  /// The licence Share publishes under, or null while none is picked.
  String? licence;

  /// Whether the maker has been asked for a licence, which the first Share
  /// does once when none is picked: none chosen then stays a choice.
  bool licenceAsked;
  final List<Requirement> requirements;
  final List<ProjectPart> parts;
  final List<ProjectTask> tasks;
  final List<LogEntry> log;
  final List<CircuitVersion> circuitVersions;

  /// The last number given out for each kind of id (`r`, `t`, `l`, `ph`),
  /// so a removed item's id is never given to another.
  final Map<String, int> counters;

  /// The next id of [prefix]: `r1`, `r2`.
  String nextId(String prefix) {
    final n = (counters[prefix] ?? 0) + 1;
    counters[prefix] = n;
    return '$prefix$n';
  }

  Requirement? requirement(String id) =>
      requirements.where((r) => r.id == id).firstOrNull;

  ProjectTask? task(String id) => tasks.where((t) => t.id == id).firstOrNull;

  LogEntry? entry(String id) => log.where((e) => e.id == id).firstOrNull;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'goal': goal,
    'circuit': ?circuit,
    'boards': boards,
    'targets': targets,
    'from': ?from,
    'lesson': ?lesson,
    'passedVersion': ?passedVersion,
    'boardVersion': ?boardVersion,
    'homeDevice': ?homeDevice,
    'licence': ?licence,
    if (licenceAsked) 'licenceAsked': true,
    'requirements': [for (final r in requirements) r.toJson()],
    'parts': [for (final p in parts) p.toJson()],
    'tasks': [for (final t in tasks) t.toJson()],
    'log': [for (final e in log) e.toJson()],
    'circuitVersions': [for (final v in circuitVersions) v.toJson()],
    'counters': counters,
  };

  /// Whether every task of [stage] is ticked. A stage with no tasks is
  /// done.
  bool stageDone(String stage) =>
      tasks.where((t) => t.stage == stage).every((t) => t.done != null);

  /// Each stage with its tasks ticked and in all.
  List<Map<String, Object?>> stagesJson() => [
    for (final MapEntry(key: id, value: title) in projectStages.entries)
      () {
        final mine = tasks.where((t) => t.stage == id).toList();
        return {
          'id': id,
          'title': title,
          'done': mine.where((t) => t.done != null).length,
          'of': mine.length,
          'complete': mine.every((t) => t.done != null),
        };
      }(),
  ];

  /// The stage the project is at: the first one not done, or `done`.
  String get stage =>
      projectStages.keys.where((s) => !stageDone(s)).firstOrNull ?? 'done';

  /// The one next step, in words, with the stage and the task it opens.
  Map<String, Object?> nextStep() {
    final checked = requirements.where((r) => r.check != null).toList();
    final simPassing = checked.where((r) => r.sim?.passed == true).length;
    final s = stage;
    if (goal.trim().isEmpty) {
      return {'stage': 'plan', 'text': 'Next: write what it is for'};
    }
    if (s == 'simulate' && checked.isNotEmpty && simPassing < checked.length) {
      final failing = checked.where((r) => r.sim?.passed == false).firstOrNull;
      return {
        'stage': 'simulate',
        'text': failing == null
            ? '$simPassing of ${checked.length} checks pass in the simulator: '
                  'run the tests'
            : '$simPassing of ${checked.length} checks pass in the simulator: '
                  'see why "${failing.text}" fails',
        'requirement': ?failing?.id,
      };
    }
    final order = projectStages.keys.toList();
    final open = tasks.where((t) => t.done == null).toList();
    // Stage order first, then the order they were added in.
    final task = open.isEmpty
        ? null
        : open.reduce(
            (a, b) => order.indexOf(b.stage) < order.indexOf(a.stage) ? b : a,
          );
    if (task == null) {
      return {'stage': 'done', 'text': 'Every task is done'};
    }
    return {'stage': task.stage, 'text': 'Next: ${task.text}', 'task': task.id};
  }
}
