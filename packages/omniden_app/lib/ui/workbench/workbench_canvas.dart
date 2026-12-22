/// The workbench's drawing, and every gesture on it, the same by touch and
/// by mouse. Every change to the circuit is something the person meant,
/// and they see it before it lands:
///
/// - two fingers pan and pinch zooms, and never edit; a wheel or a
///   trackpad pans, and with Ctrl or Command zooms;
/// - the Move tool: a tap selects a part, a wire or the board, a drag on a
///   part moves it (the board too) once the finger passes a small dead
///   zone, and a drag anywhere else pans. A selected wire shows a handle on
///   each end and each bend: a drag on a handle moves that end or bend,
///   with the hole or pin it would land on lit and what it would join
///   said, and it lands on lift, or goes back when lifted on nothing. A
///   drag along a selected wire moves the whole wire;
/// - the Wire tool: a tap on a pin or a free hole starts a wire, taps
///   between add bends, a tap on the last bend takes it away, and a tap on
///   a pin or hole ends it, with what it joins shown while the finger is
///   down; a drag pans; back or Escape cancels;
/// - a long press opens a part's, a pin's or a wire's menu, and on empty
///   space starts a box that selects every part in it;
/// - every pin, hole and handle answers within 48 dp, and when the holes
///   are closer than that a magnifier above the finger shows which one is
///   lit.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../design/design.dart';
import '../simulator/breadboard_layout.dart';
import '../simulator/breadboard_painter.dart';
import '../simulator/circuit_view.dart' show describeCircuit;
import '../design/canvas/sim_colors.dart';
import '../simulator/part_names.dart';
import '../simulator/sim_controller.dart';
import '../simulator/sim_labels.dart';
import 'edit_words.dart';
import 'workbench_controller.dart';

/// The smallest a pin's, hole's or handle's touch area is, across, in
/// logical pixels.
const minTarget = 48.0;

/// How close, in logical pixels, a finger must be to a wire's line for the
/// wire to win over the part under it: on the drawn stroke, so a part a
/// wire runs across stays easy to pick beside it.
const wireLineReach = 4.0;

/// How far a finger moves before a press becomes a drag.
const dragDeadZone = 10.0;

/// How long a press is held before it opens a menu.
const longPress = Duration(milliseconds: 500);

/// What a press landed on.
sealed class CanvasHit {
  const CanvasHit();
}

class PartHit extends CanvasHit {
  const PartHit(this.id);
  final String id;
}

class EndHit extends CanvasHit {
  const EndHit(this.end, this.at);
  final WireEnd end;
  final Offset at;
}

class WireHit extends CanvasHit {
  const WireHit(this.id, [this.at]);
  final String id;

  /// Where on the drawing the wire was pressed.
  final Offset? at;
}

/// A handle of the selected wire: an end (0 its start, 1 its end), or a
/// bend by its index when [bend].
class HandleHit extends CanvasHit {
  const HandleHit(this.wire, this.index, this.at, {this.bend = false});
  final String wire;
  final int index;
  final Offset at;
  final bool bend;
}

class BoardHit extends CanvasHit {
  const BoardHit();
}

class EmptyHit extends CanvasHit {
  const EmptyHit();
}

enum _Mode {
  none,
  pending,
  press,
  dragPart,
  dragEnd,
  dragBend,
  dragWire,
  pan,
  boxArmed,
  box,
  pinch,
}

/// What a finger down, or a drag, would do when it lifts: the pin or hole
/// lit, and what it would join, in words.
class DragNote {
  const DragNote(this.text, {this.short = false, this.warning = false});
  final String text;

  /// It would join a supply to ground, or two supplies.
  final bool short;

  /// It would do something that is likely a mistake.
  final bool warning;
}

class WorkbenchCanvas extends StatefulWidget {
  const WorkbenchCanvas({
    super.key,
    required this.controller,
    required this.onMenu,
    this.onAnnounce,
    this.onMessage,
    this.probing = false,
  });

  final WorkbenchController controller;

  /// The meter is on: a tap reads the wire, pin or part under it instead
  /// of selecting or wiring.
  final bool probing;

  /// Opens the menu for what a long press or a right click landed on, at
  /// [global] on the screen.
  final void Function(CanvasHit hit, Offset global) onMenu;

  /// Says [text] to a screen reader.
  final void Function(String text)? onAnnounce;

  /// Shows [text] on screen with Undo, for an edit that landed and is
  /// likely a mistake (a short).
  final void Function(String text)? onMessage;

  @override
  State<WorkbenchCanvas> createState() => WorkbenchCanvasState();
}

/// The view's zoom and pan. The bench's layers follow it as it changes, so
/// a pan or a pinch builds nothing again and repaints only the marks.
class BenchView extends ChangeNotifier {
  double _scale = 1;
  Offset _offset = Offset.zero;

  double get scale => _scale;
  Offset get offset => _offset;

  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    notifyListeners();
  }

  set offset(Offset value) {
    if (value == _offset) return;
    _offset = value;
    notifyListeners();
  }

  /// The drawing to the view: the pan, then the zoom.
  Matrix4 get matrix => Matrix4.identity()
    ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
    ..scaleByDouble(_scale, _scale, 1, 1);
}

class WorkbenchCanvasState extends State<WorkbenchCanvas> {
  /// The zoom and the pan, which the layers listen to.
  final view = BenchView();

  double get scale => view.scale;
  set scale(double value) => view.scale = value;
  Offset get offset => view.offset;
  set offset(Offset value) => view.offset = value;

  /// How many times the bench's layers were built, for the test that a pan
  /// builds none of them.
  @visibleForTesting
  static int layerBuilds = 0;

  bool _fitted = false;
  Size _viewport = Size.zero;

  final Map<int, Offset> _pointers = {};
  final Set<int> _mice = {};
  _Mode _mode = _Mode.none;
  Offset _downAt = Offset.zero;
  CanvasHit _downHit = const EmptyHit();
  Timer? _long;
  String? _pressed;
  Rect? _box;
  Offset? _hover;

  // The pinch at its start.
  double _pinchDistance = 1;
  double _pinchScale = 1;
  Offset _pinchOffset = Offset.zero;
  Offset _pinchFocal = Offset.zero;

  /// The finger, and the end it would take, for the magnifier.
  Offset? _magnifyAt;
  EndHit? _magnified;

  /// The holes joined to what a finger or the pointer is on.
  Set<String> _touched = const {};

  /// The wire a handle drag or a whole-wire drag reshapes, as it was.
  BenchWire? _shaping;

  /// The pin or hole the finger would land on, in drawing units, and what
  /// landing there would do.
  EndHit? _target;
  DragNote? note;

  /// While a wire end is dragged over nothing, the line from where it is
  /// held to the finger, in drawing units.
  (Offset, Offset)? _rubber;

  /// A whole-wire drag that would put an end where it cannot go.
  bool _shapeBad = false;

  /// Each net's holes for Show connections, kept while the document is
  /// the same.
  BenchDoc? _tintsOf;
  Map<String, int> _tints = const {};

  /// A finger, a pen or a mouse button is drawing a wire, or the Wire tool
  /// is on.
  bool get _wiring => _c.tool == BenchTool.wire || _c.draft != null;

  /// Lights every hole joined to what is under the view point [at]: a pin,
  /// a hole, a board pin or a wire.
  void _touch(Offset at) {
    final doc = _c.doc;
    if (doc == null) return;
    final p = toDrawing(at);
    final hit = hitAt(p, forWire: _wiring);
    final next = switch (hit) {
      EndHit(:final end) => doc.holesJoinedTo(end),
      WireHit(:final id) || HandleHit(wire: final id) => switch (doc.wire(id)) {
        final w? => doc.holesJoinedTo(w.from),
        null => const <String>{},
      },
      _ => switch (nearestEnd(p)) {
        final e? => doc.holesJoinedTo(e.end),
        null => const <String>{},
      },
    };
    if (!_sameSet(next, _touched)) setState(() => _touched = next);
  }

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  /// The strips the legs of the parts selected or being moved land in, so
  /// a part placed or dragged shows what it joins.
  Set<String> _legStrips() {
    final doc = _c.doc;
    final l = _l;
    if (doc == null || l == null || !doc.bb.present) return const {};
    final ids = _c.dragging ?? _c.selected;
    if (ids.isEmpty || ids.length > 4) return const {};
    final out = <String>{};
    for (final p in l.parts) {
      if (!ids.contains(p.id)) continue;
      for (final at in p.pins.values) {
        final hole = doc.bb.holeAt(l.snap(at));
        if (hole != null) out.addAll(doc.bb.holesOf(doc.bb.stripOf(hole)));
      }
    }
    return out;
  }

  WorkbenchController get _c => widget.controller;
  BreadboardLayout? get _l => _c.layout;

  @override
  void dispose() {
    _long?.cancel();
    view.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ geometry

  /// The drawing point under the screen point [at].
  Offset toDrawing(Offset at) => (at - offset) / scale;
  Offset toScreen(Offset at) => at * scale + offset;

  /// How far, in drawing units, a pin, hole or handle answers a touch.
  double get reach => max(minTarget / 2 / scale, pitch * 0.5);

  /// The grid point at the middle of the view, where a tapped part lands.
  GridPoint get viewCentre =>
      _l?.snap(toDrawing(_viewport.center(Offset.zero))) ?? GridPoint.zero;

  /// Fits the board and the breadboard in the view.
  void fit() {
    final l = _l;
    if (l == null || _viewport.isEmpty) return;
    var r = l.boardRect;
    if (l.breadboard case final b?) r = r.expandToInclude(b);
    for (final p in l.parts) {
      r = r.expandToInclude(p.body);
    }
    r = r.inflate(16);
    scale = min(
      _viewport.width / r.width,
      _viewport.height / r.height,
    ).clamp(0.25, 3.0).toDouble();
    offset = _viewport.center(Offset.zero) - r.center * scale;
  }

  /// Brings item [id] (a part, a wire, `board` or `breadboard`) into the
  /// middle of the view, zooming out only when it would not fit.
  void frameItem(String id) {
    final l = _l;
    if (l == null || _viewport.isEmpty) return;
    Rect? r = switch (id) {
      'board' => l.boardRect,
      'breadboard' => l.breadboard,
      _ => l.parts.where((p) => p.id == id).firstOrNull?.body,
    };
    if (r == null) {
      final w = l.wires.where((w) => w.id == id).firstOrNull;
      if (w != null) {
        r = Rect.fromPoints(w.points.first, w.points.first);
        for (final p in w.points) {
          r = r!.expandToInclude(Rect.fromCircle(center: p, radius: 1));
        }
      }
    }
    if (r == null) return;
    final fits = min(_viewport.width / r.width, _viewport.height / r.height);
    if (scale > fits * 0.9) scale = (fits * 0.9).clamp(0.25, 6.0).toDouble();
    offset = _viewport.center(Offset.zero) - r.center * scale;
  }

  void zoomBy(double factor, {Offset? around}) {
    final focal = around ?? _viewport.center(Offset.zero);
    final at = toDrawing(focal);
    scale = (scale * factor).clamp(0.25, 6.0);
    offset = focal - at * scale;
  }

  /// What is under the drawing point [at].
  ///
  /// For wiring ([forWire]), only a pin, a board pin or a free hole within
  /// reach counts. Otherwise, in order: a handle of the selected wire, a
  /// wire right under the finger, a part's body, a pin or board pin within
  /// reach, a wire nearby, the board, or nothing. Free holes are not hits
  /// there, so a tap or a drag on the breadboard never starts a wire.
  CanvasHit hitAt(Offset at, {bool forWire = false}) {
    final l = _l;
    final doc = _c.doc;
    if (l == null || doc == null) return const EmptyHit();
    if (forWire) {
      return nearestEnd(at, except: _c.draft?.from) ?? const EmptyHit();
    }
    // A handle wins within a finger's reach, except over a part's body,
    // where only the drawn handle itself does, so the part stays easy to
    // pick and drag beside a selected wire's end.
    if (handleAt(at) case final h?) {
      final onPart = l.partAt(at, reach: 0) != null;
      final drawn = WorkbenchPainter.handleRadius * 1.5 / scale;
      if (!onPart || (h.at - at).distance <= drawn) return h;
    }
    bool shown(String? id) => id != null && doc.layerOf(id)?.hidden != true;
    final line = l.wireAt(at, reach: wireLineReach / scale);
    if (line?.id case final id? when shown(id)) {
      // Near a pin the wire is on, the pin's part wins, so the part stays
      // easy to pick.
      final w = doc.wire(id);
      final onPin =
          w != null &&
          [
            for (final (i, e) in w.ends.indexed)
              if (e is! HoleEnd)
                i == 0 ? line!.points.first : line!.points.last,
          ].any((p) => (p - at).distance < reach);
      if (!onPin) return WireHit(id, at);
    }
    final part = l.partAt(at, reach: 0);
    if (part != null && shown(part.id)) return PartHit(part.id);
    if (nearestEnd(at, pinsOnly: true) case final end?
        when end.end is! PinEnd || shown((end.end as PinEnd).part)) {
      return end;
    }
    final wire = l.wireAt(at, reach: max(6, reach * 0.5));
    if (wire?.id case final id? when shown(id)) return WireHit(id, at);
    if (l.boardRect.contains(at)) return const BoardHit();
    return const EmptyHit();
  }

  /// The handle of the selected wire nearest [at] within [reach]: its two
  /// ends first, then its bends.
  HandleHit? handleAt(Offset at) {
    final id = _c.selectedWire;
    final l = _l;
    if (id == null || l == null || _wiring || _c.isLocked(id)) return null;
    final w = _c.doc?.wire(id);
    final run = l.wires.where((r) => r.id == id).firstOrNull;
    if (w == null || run == null) return null;
    HandleHit? best;
    var bestD = reach;
    void consider(HandleHit h) {
      final d = (h.at - at).distance;
      if (d <= bestD) {
        bestD = d;
        best = h;
      }
    }

    consider(HandleHit(id, 0, run.points.first));
    consider(HandleHit(id, 1, run.points.last));
    if (best != null) return best;
    for (final (i, b) in w.bends.indexed) {
      consider(HandleHit(id, i, l.px(b), bend: true));
    }
    return best;
  }

  /// The nearest pin, board pin or free hole to [at] within [reach]. A
  /// hole held by wire [freeFor] counts as free, as that wire is moving.
  /// With [pinsOnly], holes are left out.
  EndHit? nearestEnd(
    Offset at, {
    WireEnd? except,
    String? freeFor,
    bool pinsOnly = false,
  }) {
    final l = _l;
    final doc = _c.doc;
    if (l == null || doc == null) return null;
    EndHit? best;
    var bestD = reach;
    void consider(WireEnd e, Offset p) {
      if (e == except) return;
      final d = (p - at).distance;
      if (d <= bestD) {
        bestD = d;
        best = EndHit(e, p);
      }
    }

    for (final p in l.parts) {
      for (final MapEntry(key: pin, value: pos) in p.pins.entries) {
        consider(PinEnd(p.id, pin), pos);
      }
    }
    for (final pad in l.header) {
      final label = pad.pin.label.startsWith('pin ')
          ? 'D${pad.pin.label.substring(4)}'
          : pad.pin.label;
      if (doc.boardSpec.resolve(label) == null) continue;
      consider(BoardEnd(label), pad.at);
    }
    final bb = doc.bb;
    if (bb.present && !pinsOnly) {
      final holders = doc.holeUse.holders;
      final (gx, gy) = l.gridAt(at);
      final r = (reach / pitch).ceil();
      for (var x = gx.floor() - r; x <= gx.ceil() + r; x++) {
        for (var y = gy.floor() - r; y <= gy.ceil() + r; y++) {
          final hole = bb.holeAt(GridPoint(x, y));
          if (hole == null) continue;
          final holder = holders[hole];
          if (holder != null &&
              (freeFor == null || !holder.startsWith('$freeFor.'))) {
            continue;
          }
          consider(HoleEnd(hole), l.px(GridPoint(x, y)));
        }
      }
    }
    return best;
  }

  /// The holes are closer on screen than a finger's target.
  bool get _crowded => pitch * scale < minTarget;

  // ------------------------------------------------------------ pointers

  void _down(PointerDownEvent e) {
    if (e.kind == PointerDeviceKind.mouse) _mice.add(e.pointer);
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      _startPinch();
      return;
    }
    if (_pointers.length > 2) return;
    _downAt = e.localPosition;
    // A wire being drawn runs to where the finger is, not where it was.
    _hover = e.localPosition;
    final at = toDrawing(e.localPosition);
    _downHit = hitAt(at, forWire: _wiring);
    if (e.kind == PointerDeviceKind.mouse && e.buttons == kSecondaryButton) {
      _mode = _Mode.none;
      _menuFor(hitAt(at), e.position);
      return;
    }
    // While it runs, holding a button presses it.
    final sim = _c.sim;
    if (!_wiring && sim != null && sim.wantsRun) {
      if (_downHit case PartHit(:final id)) {
        final kind = _c.doc?.part(id)?.partKind;
        if (kind != null && kind.controls.any((c) => c.name == 'pressed')) {
          _pressed = id;
          _mode = _Mode.press;
          sim.control(id, 'pressed', true);
          return;
        }
      }
    }
    _mode = _Mode.pending;
    _long?.cancel();
    _long = Timer(longPress, () => _longPress(e.position));
    if (e.kind != PointerDeviceKind.mouse && _wiring) {
      _magnify(e.localPosition);
    }
    if (_wiring) _aim(at);
    _touch(e.localPosition);
  }

  void _magnify(Offset at, {EndHit? hit}) {
    if (!_crowded) {
      _magnifyAt = null;
      _magnified = null;
      return;
    }
    final end = hit ?? nearestEnd(toDrawing(at), except: _c.draft?.from);
    setState(() {
      _magnifyAt = end == null ? null : at;
      _magnified = end;
    });
  }

  /// In the Wire tool: lights the pin or hole under [at] and says what a
  /// tap there would do, while the finger is still down.
  void _aim(Offset at) {
    final hit = nearestEnd(at, except: _c.draft?.from);
    final d = _c.draft;
    DragNote? next;
    if (hit != null) {
      if (d == null) {
        next = DragNote('Lift to start a wire at ${endName(hit.end, _c.doc)}.');
      } else {
        next = _noteFor(_c.previewOf(d.from, hit.end));
      }
    }
    setState(() {
      _target = hit;
      note = next;
    });
  }

  DragNote? _noteFor(WirePreview? p) {
    final doc = _c.doc;
    if (p == null || doc == null) return null;
    return DragNote(
      joinWords(p, doc),
      short: p.short,
      warning: p.warning != null,
    );
  }

  void _clearAim() {
    if (_target == null && note == null && _rubber == null) return;
    setState(() {
      _target = null;
      note = null;
      _rubber = null;
      _shapeBad = false;
    });
  }

  void _longPress(Offset global) {
    if (_mode != _Mode.pending) return;
    // In the Wire tool a held finger still lands as a tap: it shows what
    // it would do for as long as it is held, and lifting does it.
    if (_wiring) return;
    unawaited(HapticFeedback.mediumImpact());
    _clearAim();
    final hit = hitAt(toDrawing(_downAt));
    switch (hit) {
      // A part, a pin or a wire has a menu; anywhere else a box starts.
      case EmptyHit() || BoardHit() || EndHit(end: HoleEnd() || BoardEnd()):
        setState(() {
          _mode = _Mode.boxArmed;
          _box = Rect.fromPoints(_downAt, _downAt);
          _magnifyAt = null;
        });
      case HandleHit(:final wire):
        _mode = _Mode.none;
        setState(() => _magnifyAt = null);
        _menuFor(WireHit(wire, toDrawing(_downAt)), global);
      case final hit:
        _mode = _Mode.none;
        setState(() => _magnifyAt = null);
        _menuFor(hit, global);
    }
  }

  void _menuFor(CanvasHit hit, Offset global) {
    switch (hit) {
      case PartHit(:final id):
        if (!_c.selected.contains(id)) _c.select(id);
      case WireHit(:final id):
        _c.selectWire(id);
      case HandleHit(:final wire):
        _c.selectWire(wire);
        widget.onMenu(WireHit(wire, hit.at), global);
        return;
      case EndHit(:final end) when end is PinEnd:
        if (!_c.selected.contains(end.part)) _c.select(end.part);
      case BoardHit() || EmptyHit() || EndHit():
        return;
    }
    widget.onMenu(hit, global);
  }

  void _move(PointerMoveEvent e) {
    final before = _pointers[e.pointer];
    _pointers[e.pointer] = e.localPosition;
    _hover = e.localPosition;
    final at = toDrawing(e.localPosition);
    switch (_mode) {
      case _Mode.pinch:
        _updatePinch();
      case _Mode.pending:
        if (_wiring) {
          _magnify(e.localPosition);
          _aim(at);
        }
        if ((e.localPosition - _downAt).distance < dragDeadZone) return;
        _long?.cancel();
        if (_magnifyAt != null) setState(() => _magnifyAt = null);
        _clearAim();
        _startDrag(e.localPosition);
      case _Mode.dragPart:
        _dragTo(e.localPosition);
      case _Mode.dragEnd:
        _dragEnd(e.localPosition);
      case _Mode.dragBend:
        _dragBend(at);
      case _Mode.dragWire:
        _dragWire(e.localPosition);
      case _Mode.pan:
        if (before != null) offset += e.localPosition - before;
      case _Mode.boxArmed || _Mode.box:
        setState(() {
          _mode = _Mode.box;
          _box = Rect.fromPoints(_downAt, e.localPosition);
        });
      case _Mode.none || _Mode.press:
        if (_c.draft != null) setState(() {});
    }
  }

  /// A press became a drag: in the Move tool it moves what it was on, a
  /// handle, the selected wire or a part; anything else, and every drag in
  /// the Wire tool, pans.
  void _startDrag(Offset local) {
    final doc = _c.doc;
    final hit = _downHit;
    if (!_wiring && doc != null) {
      if (hit case HandleHit(:final wire, :final bend)) {
        if (_c.isLocked(wire)) {
          _lockedNote();
        } else if (doc.wire(wire) case final w?) {
          _shaping = w;
          _mode = bend ? _Mode.dragBend : _Mode.dragEnd;
          bend ? _dragBend(toDrawing(local)) : _dragEnd(local);
          return;
        }
      }
      if (hit case WireHit(:final id)
          when id == _c.selectedWire && !_c.isLocked(id)) {
        final w = doc.wire(id);
        if (w != null &&
            (w.bends.isNotEmpty || w.ends.any((e) => e is HoleEnd))) {
          _shaping = w;
          _mode = _Mode.dragWire;
          _dragWire(local);
          return;
        }
      }
      var grabbed = true;
      final grab = switch (hit) {
        PartHit(:final id) => id,
        EndHit(end: PinEnd(:final part)) => part,
        BoardHit() || EndHit(end: BoardEnd()) => 'board',
        _ => null,
      };
      if (grab != null) {
        if (!_c.selected.contains(grab)) _c.select(grab);
        if (_c.selected.any(_c.isLocked)) {
          _lockedNote();
          grabbed = false;
        }
      }
      if (grab != null && grabbed) {
        final ids = {..._c.selected};
        _c.startDrag(ids);
        _mode = _Mode.dragPart;
        _dragTo(local);
        return;
      }
    }
    _mode = _Mode.pan;
    offset += local - _downAt;
    if (_touched.isNotEmpty) setState(() => _touched = const {});
  }

  /// A drag on something locked pans, and says why it did not move.
  void _lockedNote() {
    _lockedShown = true;
    setState(
      () => note = const DragNote(
        'That is locked, so the drag looks around instead. Unlock it in '
        'Layers to move it.',
        warning: true,
      ),
    );
  }

  /// The locked note is up for this drag, and goes when it ends.
  bool _lockedShown = false;

  void _dragTo(Offset at) {
    final d = (at - _downAt) / scale;
    _c.dragTo(GridPoint((d.dx / pitch).round(), (d.dy / pitch).round()));
  }

  /// A wire end follows the finger: the pin or free hole it would land on
  /// is lit and the wire is drawn to it, with what it would join; over
  /// nothing, a line runs to the finger and lifting puts the end back.
  void _dragEnd(Offset local) {
    final w = _shaping;
    final hit = _downHit;
    if (w == null || hit is! HandleHit) return;
    final at = toDrawing(local);
    final moving = hit.index == 0 ? w.from : w.to;
    final other = hit.index == 0 ? w.to : w.from;
    final target = nearestEnd(at, except: other, freeFor: w.id);
    final run = _l?.wires.where((r) => r.id == w.id).firstOrNull;
    final held = switch ((run, hit.index)) {
      (final r?, 0) => r.points.length > 1 ? r.points[1] : r.points.first,
      (final r?, _) =>
        r.points.length > 1 ? r.points[r.points.length - 2] : r.points.last,
      _ => at,
    };
    _c.previewReshape(switch (target?.end) {
      null => null,
      final e when e == moving => null,
      final e => hit.index == 0 ? w.copyWith(from: e) : w.copyWith(to: e),
    });
    _magnify(local, hit: target);
    final doc = _c.doc;
    setState(() {
      // The strip it would land in lights, not the one it left.
      _touched = switch (target?.end) {
        HoleEnd(:final hole) when doc != null =>
          doc.bb.holesOf(doc.bb.stripOf(hole)).toSet(),
        _ => const <String>{},
      };
      _target = target;
      _rubber = target == null ? (held, at) : null;
      note = target == null
          ? const DragNote('Lift on a pin or a hole to move the end there.')
          : target.end == moving
          ? const DragNote('Lift here to leave the end where it was.')
          : _noteFor(_c.previewOf(other, target.end, replacing: w.id));
    });
  }

  /// A bend follows the finger, on the grid.
  void _dragBend(Offset at) {
    final w = _shaping;
    final hit = _downHit;
    final l = _l;
    if (w == null || hit is! HandleHit || l == null) return;
    final bends = [...w.bends]..[hit.index] = l.snap(at);
    _c.previewReshape(w.copyWith(bends: bends));
  }

  /// The whole wire follows the finger by whole holes: its ends in holes
  /// and its bends move, its ends on pins stay. Where an end has no free
  /// hole, it says so and lifting puts the wire back.
  void _dragWire(Offset local) {
    final w = _shaping;
    final doc = _c.doc;
    if (w == null || doc == null) return;
    final d = (local - _downAt) / scale;
    final step = GridPoint((d.dx / pitch).round(), (d.dy / pitch).round());
    final moved = _wireMovedBy(w, step, doc);
    if (moved == null) {
      _c.previewReshape(null);
      setState(() {
        _shapeBad = true;
        note = const DragNote(
          'An end of the wire has no free hole there. Lift to put it back.',
          warning: true,
        );
      });
      return;
    }
    _c.previewReshape(step == GridPoint.zero ? null : moved);
    setState(() {
      _shapeBad = false;
      note = step == GridPoint.zero
          ? null
          : _noteFor(_c.previewOf(moved.from, moved.to, replacing: w.id));
    });
  }

  /// [w] moved by [step], or null when an end in a hole would land off the
  /// breadboard or in a hole something else holds.
  static BenchWire? _wireMovedBy(BenchWire w, GridPoint step, BenchDoc doc) {
    final bb = doc.bb;
    final holders = doc.holeUse.holders;
    WireEnd? move(WireEnd e) {
      if (e is! HoleEnd) return e;
      final at = bb.point(e.hole);
      final hole = at == null ? null : bb.holeAt(at + step);
      if (hole == null) return null;
      final holder = holders[hole];
      if (holder != null && !holder.startsWith('${w.id}.')) return null;
      return HoleEnd(hole);
    }

    final from = move(w.from), to = move(w.to);
    if (from == null || to == null) return null;
    return w.copyWith(
      from: from,
      to: to,
      bends: [for (final b in w.bends) b + step],
    );
  }

  /// Lands a handle or whole-wire drag, or puts the wire back.
  void _landShape() {
    final w = _shaping;
    final next = _c.reshape;
    final hit = _downHit;
    _shaping = null;
    final bad = _shapeBad;
    final short = note?.short ?? false;
    _clearAim();
    if (w == null) return;
    if (next == null || bad || '${next.toState()}' == '${w.toState()}') {
      _c.previewReshape(null);
      if (_mode == _Mode.dragEnd || bad) {
        widget.onAnnounce?.call('The wire went back where it was.');
      }
      return;
    }
    final doc = _c.doc;
    final words = switch (hit) {
      HandleHit(bend: false) =>
        'Moved the wire end to ${endName(hit.index == 0 ? next.from : next.to, doc)}.',
      HandleHit() => 'Moved the bend.',
      _ => 'Moved the wire.',
    };
    unawaited(
      _c
          .reroute(
            w.id,
            from: next.from == w.from ? null : next.from,
            to: next.to == w.to ? null : next.to,
            bends: '${next.bends}' == '${w.bends}' ? null : next.bends,
          )
          .then((ok) {
            if (!ok) return;
            if (short) {
              widget.onMessage?.call('$words That makes a short.');
            } else {
              widget.onAnnounce?.call(words);
            }
          }),
    );
  }

  void _cancelShape() {
    if (_shaping == null) return;
    _shaping = null;
    _c.previewReshape(null);
    _clearAim();
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    _mice.remove(e.pointer);
    _long?.cancel();
    final mode = _mode;
    if (_pointers.isNotEmpty) {
      // A finger lifted from a pinch: the two still down carry it on, and
      // with one left it waits for the last one.
      if (mode == _Mode.pinch) {
        if (_pointers.length >= 2) {
          _startPinch();
        } else {
          _mode = _Mode.none;
        }
      }
      return;
    }
    final untouch = e.kind != PointerDeviceKind.mouse && _touched.isNotEmpty;
    if (_magnifyAt != null || untouch) {
      setState(() {
        _magnifyAt = null;
        if (untouch) _touched = const {};
      });
    }
    switch (mode) {
      case _Mode.press:
        if (_pressed case final id?) _c.sim?.control(id, 'pressed', false);
        _pressed = null;
      case _Mode.pending:
        _clearAim();
        if (e is PointerUpEvent) _tap(toDrawing(e.localPosition));
      case _Mode.dragPart:
        unawaited(_c.endDrag());
      case _Mode.dragEnd || _Mode.dragBend || _Mode.dragWire:
        _landShape();
      case _Mode.box:
        _selectBox();
      case _Mode.boxArmed:
        setState(() => _box = null);
      case _Mode.none || _Mode.pan || _Mode.pinch:
        break;
    }
    if (_lockedShown) {
      _lockedShown = false;
      _clearAim();
    }
    _mode = _Mode.none;
  }

  void _cancel(PointerCancelEvent e) {
    if (_mode == _Mode.dragPart) _c.cancelDrag();
    _cancelShape();
    if (_pressed case final id?) _c.sim?.control(id, 'pressed', false);
    _pressed = null;
    _pointers.remove(e.pointer);
    _long?.cancel();
    _mode = _Mode.none;
    setState(() {
      _box = null;
      _magnifyAt = null;
      _touched = const {};
    });
  }

  void _selectBox() {
    final box = _box;
    final l = _l;
    setState(() => _box = null);
    if (box == null || l == null) return;
    final area = Rect.fromPoints(
      toDrawing(box.topLeft),
      toDrawing(box.bottomRight),
    );
    _c.selectAll([
      for (final p in l.parts)
        if (area.overlaps(p.body) || p.pins.values.any(area.contains)) p.id,
    ]);
    final n = _c.selected.length;
    widget.onAnnounce?.call('$n ${n == 1 ? 'part' : 'parts'} selected');
  }

  /// A tap. In the Wire tool it starts a wire on a pin or a free hole,
  /// bends one being drawn, or ends it on a pin or hole. In the Move tool
  /// it selects a part, a wire or the board, or lets go on empty space.
  void _tap(Offset at) {
    final shift =
        HardwareKeyboard.instance.isShiftPressed ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final l = _l;
    if (l == null) return;
    if (widget.probing && _c.draft == null) {
      if (_c.sim case final sim?) {
        if (l.netAt(at, reach: reach) case final net?) {
          sim.setProbe(NetProbe(net));
        } else if (l.partAt(at, reach: 0) case final part?) {
          sim.setProbe(PartProbe(part.id));
        }
      }
      return;
    }
    if (_wiring) {
      final hit = hitAt(at, forWire: true);
      final d = _c.draft;
      if (d == null) {
        if (hit case EndHit(:final end)) {
          _c.startWire(end);
          widget.onAnnounce?.call(
            'Wire from ${endName(end, _c.doc)}. Tap where it goes.',
          );
        }
        return;
      }
      switch (hit) {
        case EndHit(:final end):
          final from = d.from;
          final short = _c.previewOf(from, end)?.short ?? false;
          unawaited(
            _c.finishWire(end).then((ok) {
              if (!ok) return;
              final words =
                  'Wired ${endName(from, _c.doc)} to ${endName(end, _c.doc)}.';
              if (short) {
                widget.onMessage?.call('$words That makes a short.');
              } else {
                widget.onAnnounce?.call(words);
              }
            }),
          );
        case _:
          _c.bendAt(l.snap(at));
      }
      return;
    }
    switch (hitAt(at)) {
      case HandleHit():
        break;
      case PartHit(:final id):
        _c.select(id, add: shift);
      case EndHit(end: PinEnd(:final part)):
        _c.select(part, add: shift);
      case EndHit():
        _c.select('board');
      case WireHit(:final id):
        _c.selectWire(id);
      case BoardHit():
        _c.select('board');
      case EmptyHit():
        _c.clearSelection();
    }
  }

  /// Two fingers: pan and zoom only. Whatever one finger was doing (a
  /// drag, a held button, a wire end) is put back first.
  void _startPinch() {
    _long?.cancel();
    if (_mode == _Mode.dragPart) _c.cancelDrag();
    _cancelShape();
    if (_pressed case final id?) _c.sim?.control(id, 'pressed', false);
    _pressed = null;
    _mode = _Mode.pinch;
    final [a, b] = _pointers.values.take(2).toList();
    _pinchDistance = max((a - b).distance, 1);
    _pinchScale = scale;
    _pinchOffset = offset;
    _pinchFocal = (a + b) / 2;
    setState(() {
      _box = null;
      _magnifyAt = null;
      _target = null;
      note = null;
    });
  }

  void _updatePinch() {
    if (_pointers.length < 2) return;
    final [a, b] = _pointers.values.take(2).toList();
    final focal = (a + b) / 2;
    final next = (_pinchScale * (a - b).distance / _pinchDistance).clamp(
      0.25,
      6.0,
    );
    final at = (_pinchFocal - _pinchOffset) / _pinchScale;
    scale = next;
    offset = focal - at * next;
  }

  void _signal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      final zoom =
          HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed;
      if (zoom) {
        zoomBy(e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, around: e.localPosition);
      } else {
        offset -= e.scrollDelta;
      }
    } else if (e is PointerScaleEvent) {
      zoomBy(e.scale, around: e.localPosition);
    }
  }

  double _panZoomScale = 1;

  void _panZoomStart(PointerPanZoomStartEvent e) => _panZoomScale = 1;

  void _panZoomUpdate(PointerPanZoomUpdateEvent e) {
    final factor = e.scale / _panZoomScale;
    _panZoomScale = e.scale;
    offset += e.panDelta;
    if ((factor - 1).abs() > 0.001) zoomBy(factor, around: e.localPosition);
  }

  // -------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final colors = SimColors.of(context);
    final text = OmniText.labelMedium.copyWith(
      fontFamilyFallback: const ['Roboto', 'Helvetica'],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        // A panel opening or closing beside the bench keeps the same point
        // of the drawing in the middle, so nothing slides under it.
        if (_fitted && !_viewport.isEmpty && size != _viewport) {
          offset += size.center(Offset.zero) - _viewport.center(Offset.zero);
        }
        _viewport = size;
        if (!_fitted && _l != null && !_viewport.isEmpty) {
          _fitted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) fit();
          });
        }
        return ValueListenableBuilder<int>(
          valueListenable: _c.simChanged,
          builder: (context, _, _) {
            final sim = _c.sim;
            return ListenableBuilder(
              listenable: Listenable.merge([_c, ?sim?.drawing]),
              builder: (context, _) {
                layerBuilds++;
                final litNet = switch (sim?.probe) {
                  NetProbe(:final net) => net,
                  _ => null,
                };
                return Semantics(
                  key: const ValueKey('workbench-canvas'),
                  label: _describe(sim),
                  image: true,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _down,
                    onPointerMove: _move,
                    onPointerUp: _up,
                    onPointerCancel: _cancel,
                    onPointerHover: (e) {
                      if (_c.draft != null) {
                        setState(() => _hover = e.localPosition);
                      }
                      // A pointer over a pin in the Wire tool shows what a
                      // click there would do.
                      if (_wiring) _aim(toDrawing(e.localPosition));
                      _touch(e.localPosition);
                    },
                    onPointerSignal: _signal,
                    onPointerPanZoomStart: _panZoomStart,
                    onPointerPanZoomUpdate: _panZoomUpdate,
                    child: ClipRect(
                      child: Stack(
                        children: [
                          // The breadboard and the board on a layer of their
                          // own, painted again only when the view moves or
                          // the layout changes, so a running circuit
                          // repaints just its parts.
                          if (_l != null)
                            _still(
                              WorkbenchBackPainter(
                                layout: _l!,
                                colors: colors,
                                text: text,
                                textScaler: simLabelScaler(context),
                                scale: 1,
                                offset: Offset.zero,
                                litNet: litNet,
                                litHoles: {..._touched, ..._legStrips()},
                                netTints: _netTints(),
                                wires: false,
                                doc: _c.doc,
                              ),
                            ),
                          if (_l != null && sim != null)
                            _still(
                              WorkbenchPainter(
                                back: false,
                                marks: false,
                                layout: _l!,
                                controller: _c,
                                sim: sim,
                                colors: colors,
                                text: text,
                                textScaler: simLabelScaler(context),
                                scale: 1,
                                offset: Offset.zero,
                                // Repainted when the run or the document
                                // changes, never for a pan or a pinch.
                                still: true,
                                repaint: Listenable.merge([_c, sim.drawing]),
                              ),
                            ),
                          // The wires over the parts, as jumpers run over
                          // them on a real board, on a layer painted again
                          // only when the view or the wiring changes.
                          if (_l != null)
                            _still(
                              WorkbenchBackPainter(
                                layout: _l!,
                                colors: colors,
                                text: text,
                                textScaler: simLabelScaler(context),
                                scale: 1,
                                offset: Offset.zero,
                                litNet: litNet,
                                board: false,
                                doc: _c.doc,
                              ),
                            ),
                          // The marks over it all, on a layer of their own,
                          // painted again as the view moves.
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _l == null || sim == null
                                    ? null
                                    : WorkbenchPainter(
                                        back: false,
                                        parts: false,
                                        layout: _l!,
                                        controller: _c,
                                        sim: sim,
                                        colors: colors,
                                        text: text,
                                        textScaler: simLabelScaler(context),
                                        view: view,
                                        hover: _hover,
                                        box: _box,
                                        target: _target?.at,
                                        targetShort: note?.short ?? false,
                                        rubber: _rubber,
                                        handles: !_wiring,
                                      ),
                              ),
                            ),
                          ),
                          if ((_magnifyAt, _magnified)
                              case (final at?, final hit?)
                              when _l != null && sim != null)
                            _Magnifier(
                              at: at,
                              view: _viewport,
                              hit: hit,
                              layout: _l!,
                              controller: _c,
                              sim: sim,
                              colors: colors,
                              text: text,
                              scale: scale,
                            ),
                          if (note case final n?)
                            Positioned(
                              key: const ValueKey('workbench-drag-note'),
                              top: OmniGap.inline,
                              left: OmniGap.inline,
                              right: OmniGap.inline,
                              child: IgnorePointer(
                                child: OmniBanner(
                                  kind: n.short
                                      ? BannerKind.error
                                      : n.warning
                                      ? BannerKind.warning
                                      : BannerKind.info,
                                  message: n.text,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /// A still layer drawn once in drawing units and moved by the view's
  /// pan and zoom as a whole, so a pan or a pinch neither builds nor
  /// repaints it: the layer is only placed again.
  Widget _still(CustomPainter painter) => Positioned(
    left: 0,
    top: 0,
    child: _ViewPlaced(
      view: view,
      child: CustomPaint(size: _l!.size, painter: painter),
    ),
  );

  Map<String, int>? _netTints() {
    final doc = _c.doc;
    if (!_c.showConnections || doc == null) return null;
    if (!identical(doc, _tintsOf)) {
      _tintsOf = doc;
      final nets = doc.holeNets();
      // A supply keeps the colour its wires have: red for 5 V, orange for
      // 3.3 V, black for ground, so the tints agree with the rails.
      final kinds = <int, int>{};
      for (final MapEntry(key: hole, value: n) in nets.entries) {
        kinds.putIfAbsent(n, () {
          final rails = {
            for (final p in doc.pinsJoinedTo(HoleEnd(hole)))
              if (p.isBoard) ?doc.boardSpec.resolve(p.pin)?.rail,
          };
          return switch (rails) {
            _ when rails.contains(Rail.ground) => SimColors.groundTint,
            _ when rails.contains(Rail.threeVolt) => SimColors.threeVoltTint,
            _ when rails.isNotEmpty => SimColors.supplyTint,
            _ => n,
          };
        });
      }
      _tints = {for (final e in nets.entries) e.key: kinds[e.value]!};
    }
    return _tints;
  }

  String _describe(SimController? sim) {
    final words = <String>[
      if (sim != null && sim.load.ok) describeCircuit(sim, breadboard: true),
      if (_c.selected.isNotEmpty)
        'Selected: ${_c.selected.map(_name).join(', ')}.',
      if (_c.draft case final d?)
        'Drawing a wire from ${endName(d.from, _c.doc)}.'
      else if (_c.tool == BenchTool.wire)
        'Wire tool: tap a pin or a hole to start a wire.',
    ];
    final open = [
      for (final MapEntry(:key, :value) in _c.pins.entries)
        if (value == PinState.open)
          if (PinRef.tryParse(key) case final p?) pinRefName(p, doc: _c.doc),
    ];
    if (open.isNotEmpty) words.add('Open pins: ${open.join(', ')}.');
    return words.join(' ');
  }

  String _name(String id) {
    if (id == 'board') return 'the board';
    final p = _c.doc?.part(id);
    return partName(id, kind: p?.kind, label: p?.label);
  }
}

/// The workbench's still layer: the breadboard and the board, at the
/// view's zoom and pan.
class WorkbenchBackPainter extends CustomPainter {
  WorkbenchBackPainter({
    required this.layout,
    required this.colors,
    required this.text,
    required this.scale,
    required this.offset,
    this.litNet,
    this.litHoles = const {},
    this.netTints,
    this.textScaler = TextScaler.noScaling,
    this.board = true,
    this.wires = true,
    this.doc,
  });

  final BreadboardLayout layout;
  final SimColors colors;
  final TextStyle text;

  /// The document, for what is hidden or turned off.
  final BenchDoc? doc;

  /// Which of the board and breadboard, and the wires, this layer paints.
  final bool board;
  final bool wires;

  /// The labels' text size ([simLabelScaler]).
  final TextScaler textScaler;
  final double scale;
  final Offset offset;
  final int? litNet;
  final Set<String> litHoles;
  final Map<String, int>? netTints;

  /// How many times a still layer was painted, for the test that a pan
  /// repaints none of them.
  @visibleForTesting
  static int paints = 0;

  @override
  void paint(Canvas canvas, Size size) {
    paints++;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    BreadboardBackPainter(
      layout,
      colors,
      text,
      litNet: litNet,
      litHoles: litHoles,
      netTints: netTints,
      textScaler: textScaler,
      board: board,
      wires: wires,
      faintBoard: doc?.boardLayer.hidden ?? false,
      faintBreadboard: doc?.breadboardLayer.hidden ?? false,
      faintWires: {
        for (final w in doc?.wires ?? const <BenchWire>[])
          if (w.layer.hidden) w.id,
      },
      offWires: {
        for (final w in doc?.wires ?? const <BenchWire>[])
          if (w.layer.disabled) w.id,
      },
    ).paint(canvas, layout.size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(WorkbenchBackPainter old) =>
      !identical(old.doc, doc) ||
      old.board != board ||
      old.wires != wires ||
      !identical(old.layout, layout) ||
      old.scale != scale ||
      old.offset != offset ||
      old.litNet != litNet ||
      !setEquals(old.litHoles, litHoles) ||
      !identical(old.netTints, netTints) ||
      old.colors.palette != colors.palette ||
      old.text != text ||
      old.textScaler != textScaler;
}

/// Paints the workbench: the breadboard view, then what editing adds: a
/// green ring on each seated or wired pin and a red one on each open pin,
/// the selection, the wire being drawn and the selection box.
class WorkbenchPainter extends CustomPainter {
  WorkbenchPainter({
    required this.layout,
    required this.controller,
    required this.sim,
    required this.colors,
    required this.text,
    this._scale = 1,
    this._offset = Offset.zero,
    this.view,
    this.hover,
    this.box,
    this.highlight,
    this.target,
    this.targetShort = false,
    this.rubber,
    this.handles = false,
    this.back = true,
    this.parts = true,
    this.marks = true,
    this.still = false,
    this.textScaler = TextScaler.noScaling,
    Listenable? repaint,
  }) : super(repaint: repaint ?? view);

  /// Repainted by its listenable rather than on every rebuild: the parts
  /// layer, which a pan or a pinch only moves.
  final bool still;

  /// The view to paint at, read as it paints, so a pan or a pinch repaints
  /// this layer without building it again; else [scale] and [offset] as
  /// given.
  final BenchView? view;
  final double _scale;
  final Offset _offset;
  double get scale => view?.scale ?? _scale;
  Offset get offset => view?.offset ?? _offset;

  /// Paints the parts, and what editing adds over them (the pin rings, the
  /// selection, the wire being drawn, the handles and the target). The
  /// bench puts its wires between the two.
  final bool parts;
  final bool marks;

  /// The pin or hole a drag or a press would land on, in drawing units,
  /// ringed boldly; in the danger colour when landing there makes a short.
  final Offset? target;
  final bool targetShort;

  /// A wire end dragged over nothing: the line from where the wire is held
  /// to the finger.
  final (Offset, Offset)? rubber;

  /// Draws the selected wire's handles, its ends and bends, to drag.
  final bool handles;

  /// Paints the breadboard and board too; false when
  /// [WorkbenchBackPainter] has them on a layer below.
  final bool back;

  final BreadboardLayout layout;
  final WorkbenchController controller;
  final SimController sim;
  final SimColors colors;
  final TextStyle text;

  /// The labels' text size ([simLabelScaler]).
  final TextScaler textScaler;

  /// The pointer, in view coordinates, for the wire being drawn.
  final Offset? hover;
  final Rect? box;

  /// A point to ring brightly, in drawing units: the magnifier's pick.
  final Offset? highlight;

  static const seatedColour = SimColors.pinSeated;
  static const openColour = SimColors.pinOpen;

  /// How many times the parts layer was painted, as [WorkbenchBackPainter.paints].
  @visibleForTesting
  static int stillPaints = 0;

  /// How many times the marks layer, which follows the view, was painted.
  @visibleForTesting
  static int marksPaints = 0;

  @override
  void paint(Canvas canvas, Size size) {
    if (still) stillPaints++;
    if (view != null) marksPaints++;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    if (back) {
      BreadboardBackPainter(
        layout,
        colors,
        text,
        litNet: switch (sim.probe) {
          NetProbe(:final net) => net,
          _ => null,
        },
        textScaler: textScaler,
      ).paint(canvas, layout.size);
    }
    if (parts) {
      final doc = controller.doc;
      BreadboardFrontPainter(
        layout,
        sim,
        colors,
        text,
        textScaler: textScaler,
        faintParts: {
          for (final p in doc?.parts ?? const <BenchPart>[])
            if (p.layer.hidden) p.id,
        },
        offParts: {
          for (final p in doc?.parts ?? const <BenchPart>[])
            if (p.layer.disabled) p.id,
        },
      ).paint(canvas, layout.size);
    }
    if (!marks) {
      canvas.restore();
      return;
    }
    _rings(canvas);
    _selection(canvas);
    _draft(canvas);
    _aim(canvas);
    if (highlight case final h?) {
      canvas.drawCircle(
        h,
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = colors.palette.accent,
      );
    }
    canvas.restore();
    if (box case final b?) {
      canvas.drawRect(
        b,
        Paint()..color = colors.palette.accent.withValues(alpha: 0.12),
      );
      canvas.drawRect(
        b,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = colors.palette.accent,
      );
    }
  }

  void _rings(Canvas canvas) {
    final states = controller.pins;
    for (final p in layout.parts) {
      for (final MapEntry(key: pin, value: at) in p.pins.entries) {
        final s = states['${p.id}.$pin'];
        final ok = s == PinState.seated || s == PinState.wired;
        canvas.drawCircle(
          at,
          4.6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = ok ? seatedColour : openColour,
        );
      }
    }
  }

  void _selection(Canvas canvas) {
    final accent = colors.palette.accent;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 / scale.clamp(0.5, 2)
      ..color = accent;
    for (final id in controller.selected) {
      if (id == 'board') {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            layout.boardRect.inflate(4),
            const Radius.circular(12),
          ),
          outline,
        );
        continue;
      }
      final p = layout.parts.where((p) => p.id == id).firstOrNull;
      if (p == null) continue;
      var r = p.body;
      for (final at in p.pins.values) {
        r = r.expandToInclude(Rect.fromCircle(center: at, radius: 5));
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(r.inflate(4), const Radius.circular(6)),
        outline,
      );
    }
    final wire = controller.selectedWire;
    if (wire != null) {
      final w = layout.wires.where((w) => w.id == wire).firstOrNull;
      if (w != null) {
        final path = Path()..moveTo(w.points.first.dx, w.points.first.dy);
        for (final p in w.points.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = accent.withValues(alpha: 0.4),
        );
        if (handles) _handles(canvas, w);
      }
    }
  }

  /// The handle's ring across, on screen, whatever the zoom.
  static const handleRadius = 11.0;
  static const bendRadius = 7.0;

  void _handles(Canvas canvas, WireRun w) {
    final accent = colors.palette.accent;
    final fill = Paint()..color = colors.palette.card;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5 / scale
      ..color = accent;
    for (final at in [w.points.first, w.points.last]) {
      canvas
        ..drawCircle(at, handleRadius / scale, fill)
        ..drawCircle(at, handleRadius / scale, ring)
        ..drawCircle(at, 3 / scale, Paint()..color = accent);
    }
    final bends =
        controller.reshape?.bends ??
        controller.doc?.wire(w.id ?? '')?.bends ??
        const <GridPoint>[];
    for (final b in bends) {
      final at = layout.px(b);
      canvas
        ..drawCircle(at, bendRadius / scale, fill)
        ..drawCircle(at, bendRadius / scale, ring);
    }
  }

  void _aim(Canvas canvas) {
    final accent = colors.palette.accent;
    if (rubber case (final from, final to)) {
      canvas
        ..drawLine(
          from,
          to,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 / scale
            ..strokeCap = StrokeCap.round
            ..color = accent.withValues(alpha: 0.7),
        )
        ..drawCircle(
          to,
          handleRadius / scale,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 / scale
            ..color = accent,
        );
    }
    if (target case final t?) {
      final colour = targetShort ? colors.palette.bad : accent;
      canvas
        ..drawCircle(
          t,
          handleRadius / scale,
          Paint()..color = colour.withValues(alpha: 0.25),
        )
        ..drawCircle(
          t,
          handleRadius / scale,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 / scale
            ..color = colour,
        );
    }
  }

  void _draft(Canvas canvas) {
    final d = controller.draft;
    if (d == null) return;
    final start = layout.endAt(d.from);
    if (start == null) return;
    final points = [
      start,
      for (final b in d.bends) layout.px(b),
      if (hover case final h?) (h - offset) / scale,
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = colors.palette.accent,
    );
    for (final b in d.bends) {
      canvas.drawCircle(
        layout.px(b),
        3.4,
        Paint()..color = colors.palette.accent,
      );
    }
    canvas.drawCircle(start, 6, Paint()..color = colors.palette.accent);
  }

  @override
  bool shouldRepaint(WorkbenchPainter old) =>
      !still ||
      !old.still ||
      !identical(old.layout, layout) ||
      !identical(old.sim, sim) ||
      !identical(old.controller.doc, controller.doc) ||
      old.colors.palette != colors.palette ||
      old.text != text ||
      old.textScaler != textScaler ||
      old.scale != scale ||
      old.offset != offset;
}

/// A round view above the finger, drawn three times closer, with the pin
/// or hole the finger would take ringed.
class _Magnifier extends StatelessWidget {
  const _Magnifier({
    required this.at,
    required this.view,
    required this.hit,
    required this.layout,
    required this.controller,
    required this.sim,
    required this.colors,
    required this.text,
    required this.scale,
  });

  final Offset at;

  /// The bench's size, which the magnifier stays inside.
  final Size view;
  final EndHit hit;
  final BreadboardLayout layout;
  final WorkbenchController controller;
  final SimController sim;
  final SimColors colors;
  final TextStyle text;
  final double scale;

  static const size = 104.0;

  @override
  Widget build(BuildContext context) {
    // Close enough that holes are a finger apart, with their neighbours
    // still in view.
    final zoom = max(minTarget / pitch * 0.8, scale * 2.4);
    final centre = const Offset(size / 2, size / 2);
    // Above the finger, or under it near the top edge, never cut off.
    const lift = 44.0;
    final above = at.dy - size - lift;
    final top = above >= 0 ? above : at.dy + lift;
    final left = (at.dx - size / 2)
        .clamp(0.0, max(0.0, view.width - size))
        .toDouble();
    return Positioned(
      key: const ValueKey('workbench-magnifier'),
      left: left,
      top: top,
      width: size,
      height: size,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: colors.palette.accent, width: 2),
            color: colors.palette.card,
          ),
          child: ClipOval(
            child: CustomPaint(
              size: const Size(size, size),
              painter: WorkbenchPainter(
                layout: layout,
                controller: controller,
                sim: sim,
                colors: colors,
                text: text,
                textScaler: simLabelScaler(context),
                scale: zoom,
                offset: centre - hit.at * zoom,
                highlight: hit.at,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A still layer placed by the view's pan and zoom, which it follows as
/// [view] changes: only the transform of its own composited layer moves,
/// so a pan or a pinch builds nothing and paints none of it again.
class _ViewPlaced extends SingleChildRenderObjectWidget {
  const _ViewPlaced({required this.view, required super.child});

  final BenchView view;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderViewPlaced(view);

  @override
  void updateRenderObject(BuildContext context, _RenderViewPlaced r) =>
      r.view = view;
}

class _RenderViewPlaced extends RenderProxyBox {
  _RenderViewPlaced(this._view);

  BenchView _view;

  set view(BenchView value) {
    if (identical(value, _view)) return;
    if (attached) {
      _view.removeListener(markNeedsCompositedLayerUpdate);
      value.addListener(markNeedsCompositedLayerUpdate);
    }
    _view = value;
    markNeedsCompositedLayerUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _view.addListener(markNeedsCompositedLayerUpdate);
  }

  @override
  void detach() {
    _view.removeListener(markNeedsCompositedLayerUpdate);
    super.detach();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) => (oldLayer ?? TransformLayer())..transform = _view.matrix;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_view.matrix);

  /// The drawing takes no touches itself: the bench's listener reads them.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => false;
}
