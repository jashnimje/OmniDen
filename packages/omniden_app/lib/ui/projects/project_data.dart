/// Projects and My parts as the screens read them: every call goes through
/// the engine's `project.*` and `parts.*` commands (the same ones `omni
/// project` and `omni parts` send), and these classes only name the fields
/// of the replies.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/project_calls.dart';
import '../../state/providers.dart';

/// A reply that was not ok, in plain words.
class ProjectFailure implements Exception {
  const ProjectFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

Future<Json> _call(Ref ref, String command, Json args) async {
  final r = await ref.read(engineClientProvider).call(command, args);
  if (r['ok'] != true) throw ProjectFailure(errorMessage(r));
  return r;
}

List<Json> _maps(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) e.cast<String, Object?>(),
];

/// Every project, the one touched last first.
final projectListProvider = FutureProvider.autoDispose<ProjectList>(
  (ref) async => ProjectList(await _call(ref, ProjectCalls.list, const {})),
);

/// One project in full.
final projectProvider = FutureProvider.autoDispose.family<ProjectView, String>(
  (ref, id) async =>
      ProjectView(await _call(ref, ProjectCalls.show, ProjectCalls.id(id))),
);

/// A project's parts with Have and Need, and the order list.
final projectPartsProvider = FutureProvider.autoDispose
    .family<ProjectParts, String>((ref, id) async {
      final parts = await _call(ref, ProjectCalls.parts, ProjectCalls.id(id));
      final order = await _call(ref, ProjectCalls.order, ProjectCalls.id(id));
      return ProjectParts(parts, order);
    });

/// A project's code versions, and the source of one (the latest when
/// null).
final projectCodeProvider = FutureProvider.autoDispose
    .family<ProjectCode, ({String id, int? version})>(
      (ref, key) async => ProjectCode(
        await _call(ref, ProjectCalls.code, {
          'id': key.id,
          'version': ?key.version,
        }),
      ),
    );

/// How a project joins the home.
final projectHomeProvider = FutureProvider.autoDispose.family<Json, String>(
  (ref, id) => _call(ref, ProjectCalls.home, ProjectCalls.id(id)),
);

/// My parts.
final myPartsProvider = FutureProvider.autoDispose<List<StockView>>(
  (ref) async => [
    for (final p in _maps(
      (await _call(ref, PartsCalls.list, const {}))['parts'],
    ))
      StockView(p),
  ],
);

/// Every part kind a list can name, as `{kind, name, group}`.
final partKindsProvider = FutureProvider.autoDispose<List<Json>>(
  (ref) async => _maps((await _call(ref, PartsCalls.kinds, const {}))['kinds']),
);

/// Re-reads everything a change to project [id] can touch.
void refreshProject(WidgetRef ref, String id) =>
    refreshProjectIn(ProviderScope.containerOf(ref.context, listen: false), id);

/// [refreshProject] on a container taken before an await.
void refreshProjectIn(ProviderContainer container, String id) {
  container
    ..invalidate(projectProvider(id))
    ..invalidate(projectListProvider)
    ..invalidate(projectPartsProvider(id))
    ..invalidate(projectHomeProvider(id))
    ..invalidate(myPartsProvider);
}

/// The reply to `project.list`.
class ProjectList {
  ProjectList(this.json);

  final Json json;

  List<ProjectSummary> get projects => [
    for (final p in _maps(json['projects'])) ProjectSummary(p),
  ];

  String? get last => json['last'] as String?;

  /// The project touched last, to carry on with.
  ProjectSummary? get lastProject =>
      projects.where((p) => p.id == last).firstOrNull;

  int get photoBytes => (json['photoBytes'] as num?)?.toInt() ?? 0;
}

/// One row of `project.list`.
class ProjectSummary {
  ProjectSummary(this.json);

  final Json json;

  String get id => '${json['id']}';
  String get name => '${json['name']}';
  String get goal => '${json['goal'] ?? ''}';
  String? get board => json['board'] as String?;

  /// The workbench circuit it holds.
  String? get circuit => json['circuit'] as String?;
  String get stageTitle => '${json['stageTitle'] ?? ''}';
  String get next => '${(json['next'] as Map?)?['text'] ?? ''}';
  bool get trusted => json['trusted'] != false;
}

/// The reply to `project.show`.
class ProjectView {
  ProjectView(Json reply) : json = (reply['project']! as Map).cast();

  final Json json;

  String get id => '${json['id']}';
  String get name => '${json['name']}';
  String get goal => '${json['goal'] ?? ''}';
  String? get circuit => json['circuit'] as String?;
  List<String> get boards => [
    for (final b in json['boards'] as List? ?? const []) '$b',
  ];
  bool get trusted => json['trusted'] != false;
  String get stage => '${json['stage']}';
  String? get from => json['from'] as String?;
  String? get licence => json['licence'] as String?;

  /// Whether the maker was asked for a licence already, by the first Share
  /// or on the Plan page.
  bool get licenceAsked => json['licenceAsked'] == true;
  String? get homeDevice => json['homeDevice'] as String?;
  int? get passedVersion => (json['passedVersion'] as num?)?.toInt();
  int? get boardVersion => (json['boardVersion'] as num?)?.toInt();
  int get photoBytes => (json['photoBytes'] as num?)?.toInt() ?? 0;

  /// The one next step: `{stage, text, task?, requirement?}`.
  Json get next => (json['next'] as Map? ?? const {}).cast();

  List<StageView> get stages => [
    for (final s in _maps(json['stages'])) StageView(s),
  ];

  List<RequirementView> get requirements => [
    for (final r in _maps(json['requirements'])) RequirementView(r),
  ];

  List<TaskView> get tasks => [
    for (final t in _maps(json['tasks'])) TaskView(t),
  ];

  List<LogEntryView> get log => [
    for (final e in _maps(json['log'])) LogEntryView(e),
  ];

  List<Json> get circuitVersions => _maps(json['circuitVersions']);

  /// `{checked, of, simPassed, boardPassed}`.
  Json get tests => (json['tests'] as Map? ?? const {}).cast();

  int get versions =>
      ((_maps(json['programs']).firstOrNull)?['versions'] as num?)?.toInt() ??
      0;

  /// The circuit as the workbench has it: `{id, name, board, parts}`.
  Json? get circuitInfo => (json['circuitInfo'] as Map?)?.cast();
}

class StageView {
  StageView(this.json);

  final Json json;

  String get id => '${json['id']}';
  String get title => '${json['title']}';
  int get done => (json['done'] as num?)?.toInt() ?? 0;
  int get of => (json['of'] as num?)?.toInt() ?? 0;
  bool get complete => json['complete'] == true;
}

class RequirementView {
  RequirementView(this.json);

  final Json json;

  String get id => '${json['id']}';
  String get text => '${json['text']}';
  Json? get check => (json['check'] as Map?)?.cast();

  /// The check as a sentence, from the engine.
  String? get words => json['words'] as String?;

  /// `not_checked`, `not_run`, `failed`, `passed_sim` or `passed`.
  String get state => '${json['state']}';
  Json? get sim => (json['sim'] as Map?)?.cast();
  Json? get board => (json['board'] as Map?)?.cast();
}

class TaskView {
  TaskView(this.json);

  final Json json;

  String get id => '${json['id']}';
  String get text => '${json['text']}';
  String get stage => '${json['stage']}';
  bool get done => json['done'] != null;
  bool get byItself => json['milestone'] != null;
}

class LogEntryView {
  LogEntryView(this.json);

  final Json json;

  String get id => '${json['id']}';
  String get at => '${json['at']}';
  String get text => '${json['text']}';
  bool get byItself => json['milestone'] != null;
  List<Json> get photos => _maps(json['photos']);

  /// The day it was written, `2026-12-22`.
  String get day => at.length >= 10 ? at.substring(0, 10) : at;
}

/// `project.parts` and `project.order` together.
class ProjectParts {
  ProjectParts(this.parts, this.order);

  final Json parts;
  final Json order;

  List<Json> get rows => _maps(parts['parts']);
  num get total => parts['total'] as num? ?? 0;
  num get stillNeeded => parts['stillNeeded'] as num? ?? 0;
  int get unpriced => (parts['unpriced'] as num?)?.toInt() ?? 0;
  List<Json> get groups => _maps(order['groups']);
  String get csv => '${order['csv'] ?? ''}';
}

/// `project.code`.
class ProjectCode {
  ProjectCode(this.json);

  final Json json;

  List<Json> get versions => _maps(json['versions']);
  Json? get version => (json['version'] as Map?)?.cast();
}

/// One row of My parts.
class StockView {
  StockView(this.json);

  final Json json;

  String get kind => '${json['kind']}';
  String get name => '${json['name']}';
  int get count => (json['count'] as num?)?.toInt() ?? 0;
  num? get price => json['price'] as num?;
  String? get supplier => json['supplier'] as String?;
  String? get supplierPart => json['supplierPart'] as String?;
  String? get note => json['note'] as String?;
}

/// [v] as money, two places: `0.10`.
String money(num v) => v.toStringAsFixed(2);

/// [bytes] in words: `340 KB`, `2.4 MB`.
String sizeWords(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
