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
import '../simulator/sim_core.dart';
import '../simulator/sim_host.dart';
import '../simulator/part_names.dart';

/// Where grid point (0, 0) is drawn in the editor, so the drawing never
/// shifts as parts move out past its edges.
const editorOrigin = Offset(560, 420);

/// A wire being drawn: where it starts and the bends tapped so far.
class WireDraft {
  WireDraft(this.from);

  final WireEnd from;
  final List<GridPoint> bends = [];
}

/// What the program for the circuit is: compiled HEX, or a sketch for the
/// interpreter, and what to call it.
///
/// The code pane (phase W2) edits [sketch] and sets it here; the run then
/// takes it as it takes a sample's program now.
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

  /// Where the simulator runs; tests pass [LocalSimHost.new].
  final SimHostFactory? host;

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
    final c = d.toCircuit();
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
    if (moving == null || dragDelta == GridPoint.zero) return null;
    final copy = doc!.copy();
    try {
      BenchCommands.move(copy, moving.toList(), dragDelta.x, dragDelta.y);
    } on BenchError {
      return null;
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
    sim = SimController(
      SimSource(
        circuit: c.toJsonString(),
        hex: program.hex,
        sketch: program.hex == null ? program.sketch : null,
      ),
      host: host,
    );
    if (wasRunning && sim!.canRun) sim!.run();
    simChanged.value++;
    if (old != null) {
      // After the next frame, once nothing draws the old one.
      SchedulerBinding.instance
        ..addPostFrameCallback((_) => old.dispose())
        ..scheduleFrame();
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
    if (add && selected.contains(id)) {
      selected.remove(id);
    } else {
      selected.add(id);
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
  /// strip of its own when [at] is over the breadboard, else at [at].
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
    if (!over || offBoardKinds.contains(kind)) return (at: at, rot: 90);
    final holders = d.holeUse.holders;
    final strips = {for (final h in holders.keys) bb.stripOf(h)};
    ({GridPoint at, int rot})? best;
    var bestD = 1 << 30;
    final rows = bb.columns;
    for (var y = max(0, at.y - near); y <= min(rows - 1, at.y + near); y++) {
      for (final x in [7, 10, 3, 14]) {
        final p = part.copyWith(at: GridPoint(x, y));
        final holes = [for (final g in p.pins.values) bb.holeAt(g)];
        if (holes.any((h) => h == null)) continue;
        final used = {for (final h in holes) bb.stripOf(h!)};
        if (used.length != holes.length || used.any(strips.contains)) {
          continue;
        }
        final dist = GridPoint(x, y).distanceSquared(at);
        if (dist < bestD) {
          bestD = dist;
          best = (at: GridPoint(x, y), rot: 90);
        }
      }
    }
    return best ?? (at: at, rot: 90);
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

  Future<void> undo() => edit(SimCalls.undo, const {});
  Future<void> redo() => edit(SimCalls.redo, const {});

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

  /// Sets the program the circuit runs.
  Future<bool> setProgram({String? hex, String? lesson, String? label}) async {
    final r = await client.call(
      SimCalls.program,
      SimCalls.programArgs(id, hex: hex, lesson: lesson, label: label),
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
    }
    _notify();
    return true;
  }

  // ------------------------------------------------------------ wiring

  void startWire(WireEnd from) {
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
