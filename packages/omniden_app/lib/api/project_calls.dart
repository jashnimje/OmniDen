import 'engine_calls.dart' show Json;

/// The calls for projects, with their argument shapes, so a change in shape
/// is made here only. Each follows the engine's handler of the same name in
/// `project_commands.dart`, and `omni project` sends the same. Every edit
/// replies with the project as it now is (`{project: {...}}`).
abstract final class ProjectCalls {
  /// `{}`: every project, the one touched last first, and `last`.
  static const list = 'project.list';

  /// `{id}`: one project in full.
  static const show = 'project.show';

  /// `{name?, goal?, board?, lesson?, circuit?, text?, sample?, sketch?}`.
  static const create = 'project.new';

  /// `{id, name?, goal?, boards?, targets?, licence?}`.
  static const update = 'project.update';
  static const remove = 'project.remove';

  /// `{id}`: lets a project from a file run its checks.
  static const trust = 'project.trust';

  /// `{id, text, check?}`, `{id, req, text?, check?}`, `{id, req}`.
  static const requireAdd = 'project.require.add';
  static const requireSet = 'project.require.set';
  static const requireRemove = 'project.require.remove';

  /// `{id, req?, version?, port?, reading?, seen?}`: runs the checks.
  static const test = 'project.test';

  /// `{id, kind | name, count?, price?, supplier?, supplierPart?, note?}`.
  static const partSet = 'project.part.set';
  static const partRemove = 'project.part.remove';

  /// `{id}`: the parts with Have and Need and the cost.
  static const parts = 'project.parts';

  /// `{id, supplier?}`: what is still needed, by supplier, with its CSV.
  static const order = 'project.order';

  /// `{id, kinds?}`: what is still needed goes onto My parts.
  static const bought = 'project.bought';

  /// `{id, version?}`, `{id, source?, label?, note?}`, `{id, version}`.
  static const code = 'project.code';
  static const codeSave = 'project.code.save';
  static const codeUse = 'project.code.use';

  /// `{id, port, version?, hex?}`.
  static const flash = 'project.flash';

  /// `{id, text, stage?}`, `{id, task, done?, text?, stage?}`, `{id, task}`.
  static const taskAdd = 'project.task.add';
  static const taskSet = 'project.task.set';
  static const taskRemove = 'project.task.remove';

  /// `{id, text}`, `{id, entry, text}`, `{id, entry}`.
  static const logAdd = 'project.log.add';
  static const logSet = 'project.log.set';
  static const logRemove = 'project.log.remove';

  /// `{id, entry, data | path, caption?}`, `{id, photo}`, `{id, photo}`.
  static const photoAdd = 'project.photo.add';
  static const photo = 'project.photo';
  static const photoRemove = 'project.photo.remove';

  /// `{id, name, note?}`, `{id, version}`.
  static const circuitSave = 'project.circuit.save';
  static const circuitRestore = 'project.circuit.restore';

  /// `{id}`, `{id, device}`, `{id, device}`: joining the home.
  static const home = 'project.home';
  static const homeLink = 'project.home.link';
  static const homeApply = 'project.home.apply';

  /// `{id, to?}`, `{data | path}`.
  static const export = 'project.export';
  static const import = 'project.import';

  static Json id(String id) => {'id': id};

  static Json testArgs(
    String id, {
    String? req,
    int? version,
    String? port,
    num? reading,
    bool? seen,
  }) => {
    'id': id,
    'req': ?req,
    'version': ?version,
    'port': ?port,
    'reading': ?reading,
    'seen': ?seen,
  };

  static Json taskArgs(String id, String task, {bool? done, String? text}) => {
    'id': id,
    'task': task,
    'done': ?done,
    'text': ?text,
  };
}

/// The calls for My parts, the one list of parts the home has on hand.
abstract final class PartsCalls {
  /// `{}`: every part with its count, price and supplier.
  static const list = 'parts.list';

  /// `{}`: every part kind a list can name.
  static const kinds = 'parts.kinds';

  /// `{kind | name, count?, add?, price?, supplier?, supplierPart?, note?}`.
  static const set = 'parts.set';
  static const remove = 'parts.remove';
}
