/// What the workbench screen edits and draws: one circuit the engine keeps,
/// the selection, a wire being drawn, a drag in progress, and the simulator
/// running the circuit. Every edit goes to the engine as a `sim.*` command,
/// the same one `omni sim` sends, and the engine saves it at once; the
/// screen only previews a drag until it lands.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../../api/engine_calls.dart' show Json;
import '../../api/engine_client.dart';
import '../../api/sim_calls.dart';
import '../../state/providers.dart' show errorMessage;
import '../simulator/breadboard_layout.dart';
import '../simulator/sim_controller.dart';
import '../simulator/sim_host.dart';
import '../simulator/part_names.dart';
import 'edit_words.dart';

/// Where grid point (0, 0) is drawn in the editor, so the drawing never
/// shifts as parts move out past its edges.
const editorOrigin = Offset(560, 420);

/// What a finger does on the bench. Move selects, moves parts and pans,
/// and moves a selected wire by its handles. Wire starts a wire on a pin
/// or a hole and pans with a drag. Neither ever does the other's job.
enum BenchTool { move, wire }

/// A wire being drawn: where it starts and the bends tapped so far.
class WireDraft {
  WireDraft(this.from);

  final WireEnd from;
  final List<GridPoint> bends = [];
}

/// What the program for the circuit is: compiled HEX, or a sketch for the
/// interpreter, and what to call it.
///
/// Both can be there: a sample or a lesson keeps its source beside its
/// compiled program, and the board decides which runs. Edited code is a
/// sketch alone.
class BenchProgram {
  const BenchProgram({this.hex, this.sketch, this.label});

  final String? hex;
  final String? sketch;
  final String? label;

  bool get isEmpty => hex == null && sketch == null;
}

class WorkbenchController extends ChangeNotifier {
  WorkbenchController({required this.client, required this.id, this.host});

  final EngineClient client;
  final String id;

  /// Where the simulator runs: a session in [client]'s engine unless
  /// given. Tests pass [LocalSimHost.new].
  final SimHostFactory? host;

  SimHostFactory get _host => host ?? (s) => SessionSimHost(client, s);

  String name = '';
  BenchDoc? doc;
  Circuit? circuit;
  Wiring? wiring;
  BreadboardLayout? layout;
  Map<String, PinState> pins = const {};
  List<Json> nets = const [];
  bool canUndo = false;
  bool canRedo = false;
  BenchProgram program = const BenchProgram();
  bool loading = true;

  /// The last edit the engine refused, in plain words.
  String? error;

  /// The parts selected, and the wire selected.
  final Set<String> selected = {};
  String? selectedWire;
  WireDraft? draft;

  /// Parts being dragged and how far, in grid steps, before they land.
  Set<String>? dragging;
  GridPoint dragDelta = GridPoint.zero;

  /// What a finger on the bench does now.
  BenchTool tool = BenchTool.move;

  /// A wire as a drag would leave it, shown before the drag lands. Its id
  /// is the wire it reshapes.
  BenchWire? reshape;

  /// The run stopped because an edit changed what is joined. The bench
  /// offers Restart with changes until the run starts again.
  bool runStale = false;

  /// What Copy took, for Paste.
  Json? clip;

  /// What the wiring does that invites a mistake, worked out once per
  /// document.
  List<BenchNote> get notes {
    final d = doc;
    if (d == null) return const [];
    if (!identical(d, _notesOf)) {
      _notesOf = d;
      _notes = wiringNotes(d);
    }
    return _notes;
  }

  BenchDoc? _notesOf;
  List<BenchNote> _notes = const [];

  /// Show connections: every net on the breadboard in a colour of its own.
  bool showConnections = false;

  void toggleConnections() {
    showConnections = !showConnections;
    _notify();
  }

  /// The running circuit, built again when the wiring changes.
  SimController? sim;

  /// Told when [sim] is replaced, so views of it rebuild.
  final simChanged = ValueNotifier<int>(0);

  String _signature = '';
  Future<void> _queue = Future.value();
  bool _disposed = false;

  bool get ready => doc != null && layout != null;

  /// Opens the circuit for editing.
  Future<void> open() async {
    final r = await client.call(SimCalls.open, {'id': id});
    // Left while it opened: no simulator is started for a closed page.
    if (_disposed) return;
    if (r['ok'] != true || r['circuit'] is! Map) {
      error = r['ok'] == true ? 'This circuit did not open.' : errorMessage(r);
      loading = false;
      _notify();
      return;
    }
    _applyView((r['circuit'] as Map).cast<String, Object?>(), program: true);
    loading = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _applyView(Json v, {bool program = false}) {
    name = '${v['name'] ?? ''}';
    final d = BenchDoc.fromState((v['doc'] as Map).cast<String, Object?>());
    doc = d;
    pins = {
      for (final MapEntry(:key, :value)
          in (v['pins'] as Map? ?? const {}).entries)
        '$key': PinState.values.byName('$value'),
    };
    nets = [
      for (final n in v['nets'] as List? ?? const [])
        (n as Map).cast<String, Object?>(),
    ];
    canUndo = v['canUndo'] == true;
    canRedo = v['canRedo'] == true;
    if (program) {
      final p = (v['program'] as Map? ?? const {}).cast<String, Object?>();
      this.program = BenchProgram(
        hex: p['hex'] as String?,
        sketch: p['sketch'] as String?,
        label: p['label'] as String?,
      );
    }
    selected.removeWhere((id) => id != 'board' && d.part(id) == null);
    if (selectedWire != null && d.wire(selectedWire!) == null) {
      selectedWire = null;
    }
    // A wire being drawn from a part an undo took away cannot finish.
    if (draft case WireDraft(from: PinEnd(:final part))
        when d.part(part) == null) {
      draft = null;
    }
    _rebuild();
  }

  /// The circuit as drawn now, and the layout, with a drag shown where it
  /// would land.
  void _rebuild() {
    final d = doc!;
    // The circuit as it runs: what is turned off takes no part.
    final c = d.toCircuit().live;
    final problems = validateCircuit(c).where((i) => i.isError).toList();
    if (problems.isNotEmpty) {
      error = 'This circuit cannot run: ${problems.first.message}';
      return;
    }
    circuit = c;
    wiring = Wiring.build(c);
    layout = BreadboardLayout.ofBench(
      _preview() ?? d,
      wiring!,
      circuit: c,
      origin: editorOrigin,
    );
    final sig = _signatureOf(c);
    final props = _propsOf(c);
    if (sig != _signature) {
      _signature = sig;
      _restartSim();
    } else {
      // The same parts and joins: a changed value goes to the run as it
      // runs, an edit's and its undo's alike, so the run carries on.
      for (final MapEntry(key: part, value: now) in props.entries) {
        final was = _props[part] ?? const {};
        for (final name in {...was.keys, ...now.keys}) {
          if (!_same(was[name], now[name])) {
            sim?.setProp(part, name, now[name]);
          }
        }
      }
    }
    _props = props;
  }

  /// Each part's properties as the run last took them.
  Map<String, Map<String, Object?>> _props = const {};

  static Map<String, Map<String, Object?>> _propsOf(Circuit c) => {
    for (final p in c.parts) p.id: {...p.props},
  };

  static bool _same(Object? a, Object? b) =>
      a is num && b is num ? a == b : '$a' == '$b';

  BenchDoc? _preview() {
    final moving = dragging;
    final wire = reshape;
    final moved = moving != null && dragDelta != GridPoint.zero;
    if (!moved && wire == null) return null;
    final copy = doc!.copy();
    if (moved) {
      try {
        BenchCommands.move(copy, moving.toList(), dragDelta.x, dragDelta.y);
      } on BenchError {
        return null;
      }
    }
    if (wire != null) {
      final i = copy.wires.indexWhere((w) => w.id == wire.id);
      if (i >= 0) copy.wires[i] = wire;
    }
    return copy;
  }

  /// What a new run depends on: the parts and what the wiring joins. A
  /// move that joins the same pins keeps the run going, and so does a new
  /// value, which the run takes as it goes.
  static String _signatureOf(Circuit c) {
    final parts = [for (final p in c.parts) '${p.id}:${p.kind}']..sort();
    final groups = [
      for (final g in connectivityOf(c)) (g.toList()..sort()).join(','),
    ]..sort();
    return '${c.board}|${parts.join(';')}|${groups.join(';')}';
  }

  /// A fresh simulator on the circuit as it is now. A run that was going
  /// carries on in the new one.
  void _restartSim() {
    if (_disposed) return;
    final old = sim;
    final wasRunning = old?.wantsRun ?? false;
    final c = circuit;
    if (c == null) return;
    // A change to what is joined stops the run rather than starting the
    // new circuit from nothing behind the learner's back.
    if (wasRunning) runStale = true;
    sim = SimController(
      SimSource(
        circuit: c.toJsonString(),
        hex: program.hex,
        // Kept beside the compiled program: a board with no chip model
        // runs the sketch.
        sketch: program.sketch,
      ),
      host: _host,
    );
    sim!.clock.addListener(_watchRun);
    simChanged.value++;
    if (old != null) {
      old.clock.removeListener(_watchRun);
      // After the next frame, once nothing draws the old one.
      SchedulerBinding.instance
        ..addPostFrameCallback((_) => old.dispose())
        ..scheduleFrame();
    }
  }

  /// A run started any way at all, Run included, is no longer stale.
  void _watchRun() {
    if (runStale && (sim?.wantsRun ?? false)) {
      runStale = false;
      _notify();
    }
  }

  /// Runs one edit on the engine, in turn with the others, and takes the
  /// circuit it replies with. False when the engine refused it, with why in
  /// [error].
  Future<bool> edit(String command, Json args) {
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      try {
        await _run(command, args, done);
      } on Object {
        // A failed edit must not stall every edit after it.
        if (!done.isCompleted) done.complete(false);
        error = 'That edit did not go through. Try it again.';
        _notify();
      }
    });
    return done.future;
  }

  Future<void> _run(String command, Json args, Completer<bool> done) async {
    final before = doc;
    final r = await client.call(command, {'id': id, ...args});
    if (_disposed) return done.complete(false);
    if (r['ok'] != true) {
      error = errorMessage(r);
      _notify();
      return done.complete(false);
    }
    error = null;
    if (r['circuit'] case final Map v) {
      _applyView(v.cast<String, Object?>());
    }
    final stepped = '${(r['edit'] as Map?)?['command'] ?? ''}';
    if ((command == SimCalls.undo || command == SimCalls.redo) &&
        before != null &&
        doc != null) {
      // In the order the edit was made, whichever way this step went.
      final undo = command == SimCalls.undo;
      lastStep = editWords(stepped, undo ? doc! : before, undo ? before : doc!);
    }
    final added = [
      for (final a in ((r['edit'] as Map?)?['added'] as List? ?? const []))
        '$a',
    ];
    if (command == SimCalls.place || command == SimCalls.paste) {
      selected
        ..clear()
        ..addAll(added.where((a) => doc?.part(a) != null));
      selectedWire = null;
    }
    _notify();
    done.complete(true);
  }

  void clearError() {
    error = null;
    _notify();
  }

  // ---------------------------------------------------------- selection

  void select(String id, {bool add = false}) {
    if (!add) selected.clear();
    // A part in a group brings its group's parts along.
    final ids = [
      for (final m in membersOf(id))
        if (m == 'board' || doc?.part(m) != null) m,
    ];
    if (add && selected.contains(id)) {
      selected.removeAll(ids);
    } else {
      selected.addAll(ids);
    }
    selectedWire = null;
    _notify();
  }

  void selectWire(String? id) {
    selected.clear();
    selectedWire = id;
    _notify();
  }

  void selectAll(Iterable<String> ids) {
    selected
      ..clear()
      ..addAll(ids);
    selectedWire = null;
    _notify();
  }

  void clearSelection() {
    selected.clear();
    selectedWire = null;
    _notify();
  }

  /// [id] with the rest of its group, or just [id].
  List<String> membersOf(String id) {
    final group = doc?.layerOf(id)?.group;
    if (group == null) return [id];
    return doc!.groupMembers(group);
  }

  // ------------------------------------------------------------- layers

  /// Hides, shows, locks, unlocks, turns off or on [ids], with one undo:
  /// [command] is one of [SimCalls.hide] and its five siblings.
  Future<bool> layer(String command, List<String> ids) =>
      ids.isEmpty ? Future.value(false) : edit(command, {'items': ids});

  /// Puts [ids] in a group of their own.
  Future<bool> group(List<String> ids) => edit(SimCalls.group, {'items': ids});

  Future<bool> ungroup(List<String> ids) =>
      edit(SimCalls.ungroup, {'items': ids});

  /// Moves [id] in the drawing order: `front`, `back`, `up`, `down` or an
  /// index in its list.
  Future<bool> order(String id, Object to) =>
      edit(SimCalls.order, {'item': id, 'to': to});

  /// Names a part or a wire; an empty name takes the name away.
  Future<bool> renameItem(String id, String label) => edit(
    SimCalls.set,
    SimCalls.setArgs(this.id, id, 'label', label.isEmpty ? null : label),
  );

  /// Whether [id] is locked, so a drag on it pans instead.
  bool isLocked(String id) => doc?.layerOf(id)?.locked ?? false;

  /// The one part selected, when only one is.
  BenchPart? get selectedPart =>
      selected.length == 1 ? doc?.part(selected.single) : null;

  List<String> get _selectedParts => [
    for (final id in selected)
      if (id != 'board') id,
  ];

  // ------------------------------------------------------------- edits

  Future<bool> place(String kind, GridPoint at) {
    final d = doc!;
    final spot = freeSpotNear(d, kind, at);
    return edit(
      SimCalls.place,
      SimCalls.placeArgs(id, kind, at: spot.at.toJson(), rot: spot.rot),
    );
  }

  /// Where a new [kind] near [at] goes: with every pin in a free hole of a
  /// strip of its own when [at] is over the breadboard, else on the open
  /// ground nearest [at].
  static ({GridPoint at, int rot}) freeSpotNear(
    BenchDoc d,
    String kind,
    GridPoint at,
  ) {
    final part = BenchPart(id: '#', kind: kind, at: at, rot: 90);
    final bb = d.bb;
    // Near the breadboard counts as on it: a part drops into the nearest
    // free strips rather than beside the board.
    const near = 12;
    final over =
        bb.present &&
        at.x >= Breadboard.left - near &&
        at.x <= Breadboard.right + near &&
        at.y >= bb.top - near &&
        at.y <= bb.bottom + near;
    // Off the breadboard a part lands on open ground near [at], never on
    // top of another part.
    ({GridPoint at, int rot}) open() =>
        (at: openGroundNear(d, part, at), rot: 90);
    if (!over || offBoardKinds.contains(kind)) return open();
    final holders = d.holeUse.holders;
    final strips = {for (final h in holders.keys) bb.stripOf(h)};
    // The ground each part's legs span, so a new part never lands across
    // one already there (a resistor's body over an LED).
    ({int l, int t, int r, int b}) span(Iterable<GridPoint> pins) => (
      l: pins.map((g) => g.x).reduce(min),
      t: pins.map((g) => g.y).reduce(min),
      r: pins.map((g) => g.x).reduce(max),
      b: pins.map((g) => g.y).reduce(max),
    );
    final taken = [
      for (final p in d.parts)
        if (p.pins.isNotEmpty) span(p.pins.values),
    ];
    bool across(({int l, int t, int r, int b}) a) =>
        taken.any((o) => a.l <= o.r && o.l <= a.r && a.t <= o.b && o.t <= a.b);
    ({GridPoint at, int rot})? best;
    var bestD = 1 << 30;
    final rows = bb.columns;
    for (var y = max(0, at.y - near); y <= min(rows - 1, at.y + near); y++) {
      for (final x in [7, 10, 3, 14]) {
        final p = part.copyWith(at: GridPoint(x, y));
        final holes = [for (final g in p.pins.values) bb.holeAt(g)];
        if (holes.any((h) => h == null)) continue;
        final used = {for (final h in holes) bb.stripOf(h!)};
        if (used.length != holes.length ||
            used.any(strips.contains) ||
            across(span(p.pins.values))) {
          continue;
        }
        final dist = GridPoint(x, y).distanceSquared(at);
        if (dist < bestD) {
          bestD = dist;
          best = (at: GridPoint(x, y), rot: 90);
        }
      }
    }
    return best ?? open();
  }

  /// Starts dragging [ids] (the board as `board`).
  void startDrag(Set<String> ids) {
    dragging = ids;
    dragDelta = GridPoint.zero;
    _rebuild();
    _notify();
  }

  void dragTo(GridPoint delta) {
    if (delta == dragDelta) return;
    dragDelta = delta;
    _rebuild();
    _notify();
  }

  /// Lands the drag: where every seated pin goes into a free hole near the
  /// drop, else where it was dropped.
  Future<void> endDrag() async {
    final ids = dragging;
    final delta = landing(ids, dragDelta);
    dragging = null;
    dragDelta = GridPoint.zero;
    _rebuild();
    _notify();
    if (ids == null || delta == GridPoint.zero) return;
    await edit(
      SimCalls.move,
      SimCalls.moveArgs(id, ids.toList(), delta.x, delta.y),
    );
  }

  void cancelDrag() {
    dragging = null;
    dragDelta = GridPoint.zero;
    _rebuild();
    _notify();
  }

  /// The move nearest [delta] that puts no pin into a hole another lead
  /// holds, trying one step either way; [delta] itself when none does.
  GridPoint landing(Set<String>? ids, GridPoint delta) {
    if (ids == null || ids.isEmpty || doc == null) return delta;
    GridPoint? best;
    for (final dy in [0, -1, 1]) {
      for (final dx in [0, -1, 1]) {
        final d = delta + GridPoint(dx, dy);
        final copy = doc!.copy();
        try {
          BenchCommands.move(copy, ids.toList(), d.x, d.y);
        } on BenchError {
          continue;
        }
        final states = copy.pinStates;
        final clash = ids.any(
          (p) => states.entries.any(
            (e) => e.key.startsWith('$p.') && e.value == PinState.clash,
          ),
        );
        if (!clash) {
          best = d;
          break;
        }
      }
      if (best != null) break;
    }
    return best ?? delta;
  }

  Future<void> rotateSelection({int by = 90}) async {
    for (final p in _selectedParts) {
      await edit(SimCalls.rotate, {'part': p, 'by': by});
    }
  }

  Future<void> flipSelection() async {
    for (final p in _selectedParts) {
      await edit(SimCalls.flip, {'part': p});
    }
  }

  /// Deletes what is selected. False when nothing was, or the engine
  /// refused.
  Future<bool> deleteSelection() async {
    final parts = _selectedParts;
    final wire = selectedWire;
    if (parts.isEmpty && wire == null) return false;
    return edit(SimCalls.delete, {
      if (parts.isNotEmpty) 'parts': parts,
      if (wire != null) 'wires': [wire],
    });
  }

  /// Copies the selected parts. False when there were none, or the engine
  /// refused, and then the clip is left as it was.
  Future<bool> copySelection() async {
    final parts = _selectedParts;
    if (parts.isEmpty) return false;
    final r = await client.call(SimCalls.copy, {'id': id, 'parts': parts});
    if (_disposed || r['ok'] != true) return false;
    clip = (r['clip'] as Map).cast<String, Object?>();
    _notify();
    return true;
  }

  Future<void> paste({int dx = 3, int dy = 3}) async {
    final c = clip;
    if (c == null) return;
    await edit(SimCalls.paste, {'clip': c, 'dx': dx, 'dy': dy});
  }

  /// Copies and pastes the selection. Nothing is pasted when nothing was
  /// copied, so an older clip never comes back.
  Future<void> duplicateSelection() async {
    if (await copySelection()) await paste();
  }

  Future<void> nudge(int dx, int dy) async {
    final ids = selected.toList();
    if (ids.isEmpty) return;
    await edit(SimCalls.move, SimCalls.moveArgs(id, ids, dx, dy));
  }

  Future<void> colourWire(String wire, String colour) =>
      edit(SimCalls.colour, {'wire': wire, 'color': colour});

  /// Sets a property, in the drawing and in the run at once.
  Future<void> setProp(String part, String name, Object? value) async {
    // The rebuild after the edit hands the new value to the run.
    await edit(SimCalls.set, SimCalls.setArgs(id, part, name, value));
  }

  /// What the last undo or redo changed, in words ("moving Resistor 1").
  String? lastStep;

  /// Undoes the last edit. What it undid, in words, or null when nothing
  /// was undone.
  Future<String?> undo() async {
    lastStep = null;
    return await edit(SimCalls.undo, const {}) ? lastStep : null;
  }

  Future<String?> redo() async {
    lastStep = null;
    return await edit(SimCalls.redo, const {}) ? lastStep : null;
  }

  /// Runs the circuit as it is now, after an edit stopped the run.
  void restartWithChanges() {
    runStale = false;
    final s = sim;
    if (s != null && s.canRun) {
      s
        ..reset()
        ..run();
    }
    _notify();
  }

  /// Picks what a finger does. Leaving Wire drops a wire half drawn, and
  /// taking Wire lets go of the selection, so the bar shows the wiring.
  void setTool(BenchTool next) {
    if (tool == next) return;
    tool = next;
    draft = null;
    reshape = null;
    if (next == BenchTool.wire) {
      selected.clear();
      selectedWire = null;
    }
    _notify();
  }

  /// Shows [wire] as a drag would leave it, or the wire as it is with null.
  void previewReshape(BenchWire? wire) {
    if (wire == null && reshape == null) return;
    reshape = wire;
    _rebuild();
    _notify();
  }

  /// Moves [wire]'s ends or bends, in one edit with one undo.
  Future<bool> reroute(
    String wire, {
    WireEnd? from,
    WireEnd? to,
    List<GridPoint>? bends,
  }) {
    reshape = null;
    _rebuild();
    _notify();
    return edit(
      SimCalls.wire,
      SimCalls.rerouteArgs(
        id,
        wire,
        from: from?.text,
        to: to?.text,
        bends: bends == null ? null : [for (final b in bends) b.toJson()],
      ),
    );
  }

  /// [wire]'s bends with one more at the grid point nearest [at], in the
  /// stretch of the wire it is on. Null when there is no such wire.
  List<GridPoint>? bendsWith(String wire, Offset at) {
    final w = doc?.wire(wire);
    final l = layout;
    if (w == null || l == null) return null;
    final a = l.endAt(w.from), b = l.endAt(w.to);
    if (a == null || b == null) return null;
    final points = [a, for (final p in w.bends) l.px(p), b];
    var best = 0;
    var bestD = double.infinity;
    for (var i = 1; i < points.length; i++) {
      final d = BreadboardLayout.segmentDistance(at, points[i - 1], points[i]);
      if (d < bestD) {
        bestD = d;
        best = i - 1;
      }
    }
    final bend = l.snap(at);
    if (w.bends.contains(bend)) return null;
    return [...w.bends]..insert(best, bend);
  }

  /// What a wire from [from] to [to] would join, [replacing] the wire of
  /// that id when it is one being moved.
  WirePreview? previewOf(WireEnd from, WireEnd to, {String? replacing}) {
    final d = doc;
    if (d == null || from == to) return null;
    try {
      return previewWire(d, from, to, replacing: replacing);
    } on BenchError {
      return null;
    }
  }

  Future<void> rename(String to) async {
    final r = await client.call(SimCalls.rename, {'id': id, 'name': to});
    if (_disposed) return;
    if (r['ok'] == true) {
      name = to;
      _notify();
    } else {
      error = errorMessage(r);
      _notify();
    }
  }

  /// Sets the program the circuit runs: compiled [hex], [sketch] source,
  /// both (the board picks), or a [lesson]'s. With [run] the new program
  /// starts at once, as Done in the code editor means run it.
  Future<bool> setProgram({
    String? hex,
    String? sketch,
    String? lesson,
    String? label,
    bool run = false,
  }) async {
    final r = await client.call(
      SimCalls.program,
      SimCalls.programArgs(
        id,
        hex: hex,
        sketch: sketch,
        lesson: lesson,
        label: label,
      ),
    );
    if (_disposed) return false;
    if (r['ok'] != true) {
      error = errorMessage(r);
      _notify();
      return false;
    }
    final shown = await client.call(SimCalls.show, {'id': id});
    if (_disposed) return false;
    if (shown['ok'] == true && shown['circuit'] is Map) {
      _applyView(
        (shown['circuit'] as Map).cast<String, Object?>(),
        program: true,
      );
      _signature = '';
      _rebuild();
      if (run) {
        runStale = false;
        sim?.run();
      }
    }
    _notify();
    return true;
  }

  // ------------------------------------------------------------ wiring

  void startWire(WireEnd from) {
    tool = BenchTool.wire;
    draft = WireDraft(from);
    clearSelection();
  }

  /// Adds a bend at [at], or takes the last one away when [at] is it.
  void bendAt(GridPoint at) {
    final d = draft;
    if (d == null) return;
    if (d.bends.isNotEmpty && d.bends.last == at) {
      d.bends.removeLast();
    } else {
      d.bends.add(at);
    }
    _notify();
  }

  void cancelWire() {
    draft = null;
    _notify();
  }

  Future<bool> finishWire(WireEnd to) async {
    final d = draft;
    if (d == null) return false;
    draft = null;
    _notify();
    return edit(
      SimCalls.wire,
      SimCalls.wireArgs(
        id,
        d.from.text,
        to.text,
        bends: [for (final b in d.bends) b.toJson()],
      ),
    );
  }

  /// Every end a wire could go to now: each part pin and board pin, and
  /// each free hole, with what to call it.
  List<(WireEnd, String)> wireTargets({WireEnd? except}) {
    final d = doc;
    final l = layout;
    if (d == null || l == null) return const [];
    final out = <(WireEnd, String)>[];
    for (final p in d.parts) {
      for (final pin in p.pins.keys) {
        final e = PinEnd(p.id, pin);
        if (e == except) continue;
        out.add((e, '${partName(p.id, kind: p.kind, label: p.label)} $pin'));
      }
    }
    final seen = <String>{};
    for (final pad in l.header) {
      final label = pad.pin.label.startsWith('pin ')
          ? 'D${pad.pin.label.substring(4)}'
          : pad.pin.label;
      if (!seen.add(label)) continue;
      if (d.boardSpec.resolve(label) == null) continue;
      final e = BoardEnd(label);
      if (e == except) continue;
      out.add((e, 'board pin $label'));
    }
    final holders = d.holeUse.holders;
    for (final h in d.bb.holes) {
      if (holders.containsKey(h)) continue;
      final e = HoleEnd(h);
      if (e == except) continue;
      out.add((e, 'hole $h'));
    }
    return out;
  }

  @override
  void dispose() {
    _disposed = true;
    sim?.dispose();
    simChanged.dispose();
    super.dispose();
  }
}
