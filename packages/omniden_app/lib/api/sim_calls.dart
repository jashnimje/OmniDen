import 'engine_calls.dart' show Json;

/// The calls for the workbench, with their argument shapes, so a change in
/// shape is made here only. Each follows the engine's handler of the same
/// name in `sim_commands.dart`, and `omni sim` sends the same. Every edit
/// is saved by the engine as it is made, and replies with the circuit as
/// it now is (`{circuit: {id, name, doc, nets, pins, canUndo, canRedo}}`).
abstract final class SimCalls {
  /// `{}`: the saved circuits, newest first.
  static const list = 'sim.list';

  /// `{name?, board?, breadboard?, circuit?, lesson?, exercise?, from?,
  /// program?}`: a new circuit, empty or a copy of a lesson or a file.
  static const create = 'sim.new';

  /// `{id}`: opens a circuit for editing, with a fresh undo history, and
  /// its program.
  static const open = 'sim.open';

  /// `{id}`: the circuit and its program, leaving the history as it is.
  static const show = 'sim.show';

  /// `{id}`: the circuit file as text.
  static const save = 'sim.save';
  static const rename = 'sim.rename';
  static const remove = 'sim.remove';

  /// The edits. Each takes `{id}` and its own arguments.
  static const place = 'sim.place';
  static const move = 'sim.move';
  static const rotate = 'sim.rotate';
  static const flip = 'sim.flip';
  static const delete = 'sim.delete';

  /// `{id, from, to, bends?, color?}`: a new wire. With `wire` instead, that
  /// wire moves: `{id, wire, from?, to?, bends?}`.
  static const wire = 'sim.wire';
  static const unwire = 'sim.unwire';
  static const bend = 'sim.bend';
  static const colour = 'sim.colour';
  static const set = 'sim.set';
  static const seat = 'sim.seat';
  static const paste = 'sim.paste';

  /// Layers, each `{id, items}`: how parts, wires, `board` and
  /// `breadboard` are drawn and whether they take part. A group's name
  /// stands for its members.
  static const hide = 'sim.hide';
  static const unhide = 'sim.unhide';
  static const lock = 'sim.lock';
  static const unlock = 'sim.unlock';
  static const disable = 'sim.disable';
  static const enable = 'sim.enable';

  /// `{id, items, name?}`: puts parts and wires in a group.
  static const group = 'sim.group';
  static const ungroup = 'sim.ungroup';

  /// `{id, item, to}`: where a part or wire is drawn, `front`, `back`,
  /// `up`, `down` or an index.
  static const order = 'sim.order';

  /// `{id, parts}`: the clip that [paste] takes.
  static const copy = 'sim.copy';
  static const undo = 'sim.undo';
  static const redo = 'sim.redo';

  /// `{id}`: the wiring checks: the simulator's problems, and pins left
  /// open, two leads in one hole and wires that join nothing.
  static const check = 'sim.check';

  /// `{id}`: what the drawing joins, in plain words.
  static const nets = 'sim.nets';

  /// `{id, hex?, sketch?, label?, lesson?, exercise?}`: the program the
  /// circuit runs.
  static const program = 'sim.program';

  /// `{id, hex?, sketch?, ms?, events?}`: runs the circuit for a while,
  /// with serial lines, fetched pages, published messages and the phone's
  /// Bluetooth LE part way (`events`, each `{at, do, ...}`), and says what
  /// it printed, its problems, how its pins moved and its network.
  static const run = 'sim.run';

  static Json placeArgs(
    String id,
    String kind, {
    List<int>? at,
    int? rot,
    String? hole,
  }) => {'id': id, 'kind': kind, 'at': ?at, 'rot': ?rot, 'hole': ?hole};

  static Json moveArgs(String id, List<String> parts, int dx, int dy) => {
    'id': id,
    'parts': parts,
    'dx': dx,
    'dy': dy,
  };

  static Json wireArgs(
    String id,
    String from,
    String to, {
    List<List<int>> bends = const [],
    String? color,
  }) => {
    'id': id,
    'from': from,
    'to': to,
    if (bends.isNotEmpty) 'bends': bends,
    'color': ?color,
  };

  /// [wire] moved: its ends to [from] and [to] and its bends to [bends],
  /// each kept when not given, in one edit with one undo.
  static Json rerouteArgs(
    String id,
    String wire, {
    String? from,
    String? to,
    List<List<int>>? bends,
  }) => {'id': id, 'wire': wire, 'from': ?from, 'to': ?to, 'bends': ?bends};

  static Json setArgs(String id, String part, String name, Object? value) => {
    'id': id,
    'part': part,
    'name': name,
    'value': value,
  };

  static Json programArgs(
    String id, {
    String? hex,
    String? sketch,
    String? label,
    String? lesson,
  }) => {
    'id': id,
    'hex': ?hex,
    'sketch': ?sketch,
    'label': ?label,
    'lesson': ?lesson,
  };
}
