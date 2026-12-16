/// The workbench's drawing, and every gesture on it, the same by touch and
/// by mouse:
///
/// - two fingers pan, pinch zooms and a twist turns the selection; a
///   wheel or a trackpad pans, and with Ctrl or Command zooms;
/// - a tap on a part selects it; a drag moves it, the board too, once the
///   finger passes a small dead zone, so a tap is never a move;
/// - a tap on a pin or a free hole starts a wire, taps between add bends,
///   a tap on the last bend takes it away, and a tap on a pin or hole ends
///   it; back or Escape cancels;
/// - a long press opens a part's or a wire's menu, and on empty space
///   starts a box that selects every part in it;
/// - every pin and hole answers within 48 dp, and when the holes are closer
///   than that a magnifier above the finger shows which one is lit.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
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
import 'workbench_controller.dart';

/// Parts that stand up off the breadboard over the holes beside them.
const _standing = {'led', 'light_sensor'};

/// The smallest a pin's or hole's touch area is, across, in logical pixels.
const minTarget = 48.0;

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
  const WireHit(this.id);
  final String id;
}

class BoardHit extends CanvasHit {
  const BoardHit();
}

class EmptyHit extends CanvasHit {
  const EmptyHit();
}

enum _Mode { none, pending, press, dragPart, pan, boxArmed, box, pinch }

class WorkbenchCanvas extends StatefulWidget {
  const WorkbenchCanvas({
    super.key,
    required this.controller,
    required this.onMenu,
    this.onAnnounce,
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

  @override
  State<WorkbenchCanvas> createState() => WorkbenchCanvasState();
}

class WorkbenchCanvasState extends State<WorkbenchCanvas> {
  double scale = 1;
  Offset offset = Offset.zero;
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
  double _pinchAngle = 0;
  double _pinchScale = 1;
  Offset _pinchOffset = Offset.zero;
  Offset _pinchFocal = Offset.zero;

  /// The finger, and the end it would take, for the magnifier.
  Offset? _magnifyAt;
  EndHit? _magnified;

  /// The holes joined to what a finger or the pointer is on.
  Set<String> _touched = const {};

  /// Each net's holes for Show connections, kept while the document is
  /// the same.
  BenchDoc? _tintsOf;
  Map<String, int> _tints = const {};

  /// Lights every hole joined to what is under the view point [at]: a pin,
  /// a hole, a board pin or a wire.
  void _touch(Offset at) {
    final doc = _c.doc;
    if (doc == null) return;
    final next = switch (hitAt(toDrawing(at), forWire: _c.draft != null)) {
      EndHit(:final end) => doc.holesJoinedTo(end),
      WireHit(:final id) => switch (doc.wire(id)) {
        final w? => doc.holesJoinedTo(w.from),
        null => const <String>{},
      },
      _ => const <String>{},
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
    super.dispose();
  }

  // ------------------------------------------------------------ geometry

  /// The drawing point under the screen point [at].
  Offset toDrawing(Offset at) => (at - offset) / scale;
  Offset toScreen(Offset at) => at * scale + offset;

  /// How far, in drawing units, a pin or hole answers a touch.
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
    setState(() {});
  }

  void zoomBy(double factor, {Offset? around}) {
    final focal = around ?? _viewport.center(Offset.zero);
    final at = toDrawing(focal);
    scale = (scale * factor).clamp(0.25, 6.0);
    offset = focal - at * scale;
    setState(() {});
  }

  /// What is under the drawing point [at]: a part's body, a pin or a free
  /// hole within reach, a wire, the board, or nothing.
  CanvasHit hitAt(Offset at, {bool forWire = false}) {
    final l = _l;
    if (l == null) return const EmptyHit();
    final end = nearestEnd(at, except: forWire ? _c.draft?.from : null);
    if (!forWire) {
      final part = l.partAt(at, reach: 0);
      // An LED's dome stands up over the next row, so a tap right on a hole
      // under it takes the hole. A part lying flat on the board, or a
      // module, covers its holes.
      final standing = part != null && _standing.contains(part.kind.id);
      if (standing && end != null && (end.at - at).distance < pitch * 0.3) {
        return end;
      }
      if (part != null) return PartHit(part.id);
    }
    if (end != null) return end;
    if (forWire) return const EmptyHit();
    final wire = l.wireAt(at, reach: max(6, reach * 0.5));
    if (wire?.id case final id?) return WireHit(id);
    if (l.boardRect.contains(at)) return const BoardHit();
    return const EmptyHit();
  }

  /// The nearest pin, board pin or free hole to [at] within [reach].
  EndHit? nearestEnd(Offset at, {WireEnd? except}) {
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
    if (bb.present) {
      final holders = doc.holeUse.holders;
      final (gx, gy) = l.gridAt(at);
      final r = (reach / pitch).ceil();
      for (var x = gx.floor() - r; x <= gx.ceil() + r; x++) {
        for (var y = gy.floor() - r; y <= gy.ceil() + r; y++) {
          final hole = bb.holeAt(GridPoint(x, y));
          if (hole == null || holders.containsKey(hole)) continue;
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
    final at = toDrawing(e.localPosition);
    _downHit = hitAt(at, forWire: _c.draft != null);
    if (e.kind == PointerDeviceKind.mouse && e.buttons == kSecondaryButton) {
      _mode = _Mode.none;
      _menuFor(hitAt(at), e.position);
      return;
    }
    // While it runs, holding a button presses it.
    final sim = _c.sim;
    if (_c.draft == null && sim != null && sim.wantsRun) {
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
    if (e.kind != PointerDeviceKind.mouse) _magnify(e.localPosition);
    _touch(e.localPosition);
  }

  void _magnify(Offset at) {
    if (!_crowded) {
      _magnifyAt = null;
      _magnified = null;
      return;
    }
    final hit = nearestEnd(toDrawing(at), except: _c.draft?.from);
    setState(() {
      _magnifyAt = hit == null ? null : at;
      _magnified = hit;
    });
  }

  void _longPress(Offset global) {
    if (_mode != _Mode.pending) return;
    unawaited(HapticFeedback.mediumImpact());
    switch (_downHit) {
      // A part, a pin or a wire has a menu; anywhere else a box starts.
      case EmptyHit() || BoardHit() || EndHit(end: HoleEnd() || BoardEnd()):
        setState(() {
          _mode = _Mode.boxArmed;
          _box = Rect.fromPoints(_downAt, _downAt);
          _magnifyAt = null;
        });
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
      case EndHit(:final end) when end is PinEnd:
        if (!_c.selected.contains(end.part)) _c.select(end.part);
        widget.onMenu(PartHit(end.part), global);
        return;
      case BoardHit() || EmptyHit() || EndHit():
        return;
    }
    widget.onMenu(hit, global);
  }

  void _move(PointerMoveEvent e) {
    final before = _pointers[e.pointer];
    _pointers[e.pointer] = e.localPosition;
    _hover = e.localPosition;
    switch (_mode) {
      case _Mode.pinch:
        _updatePinch();
      case _Mode.pending:
        _magnify(e.localPosition);
        if ((e.localPosition - _downAt).distance < dragDeadZone) return;
        _long?.cancel();
        _magnifyAt = null;
        final grab = switch (_downHit) {
          PartHit(:final id) => id,
          EndHit(end: PinEnd(:final part)) when _c.draft == null => part,
          BoardHit() when _c.draft == null => 'board',
          _ => null,
        };
        if (grab != null) {
          final ids = _c.selected.contains(grab) ? {..._c.selected} : {grab};
          if (!_c.selected.contains(grab)) _c.select(grab);
          _c.startDrag(ids);
          _mode = _Mode.dragPart;
          _dragTo(e.localPosition);
        } else {
          _mode = _Mode.pan;
          setState(() {
            offset += e.localPosition - _downAt;
            _touched = const {};
          });
        }
      case _Mode.dragPart:
        _dragTo(e.localPosition);
      case _Mode.pan:
        if (before != null) {
          setState(() => offset += e.localPosition - before);
        }
      case _Mode.boxArmed || _Mode.box:
        setState(() {
          _mode = _Mode.box;
          _box = Rect.fromPoints(_downAt, e.localPosition);
        });
      case _Mode.none || _Mode.press:
        if (_c.draft != null) setState(() {});
    }
  }

  void _dragTo(Offset at) {
    final d = (at - _downAt) / scale;
    _c.dragTo(GridPoint((d.dx / pitch).round(), (d.dy / pitch).round()));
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
    _mode = _Mode.none;
    setState(() {
      _magnifyAt = null;
      if (e.kind != PointerDeviceKind.mouse) _touched = const {};
    });
    switch (mode) {
      case _Mode.press:
        if (_pressed case final id?) _c.sim?.control(id, 'pressed', false);
        _pressed = null;
      case _Mode.pending:
        if (e is PointerUpEvent) _tap(toDrawing(e.localPosition));
      case _Mode.dragPart:
        unawaited(_c.endDrag());
      case _Mode.box:
        _selectBox();
      case _Mode.boxArmed:
        setState(() => _box = null);
      case _Mode.none || _Mode.pan || _Mode.pinch:
        break;
    }
  }

  void _cancel(PointerCancelEvent e) {
    if (_mode == _Mode.dragPart) _c.cancelDrag();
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

  /// A tap: finishes or bends a wire being drawn, selects a part or a
  /// wire, or starts a wire on a pin or a free hole.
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
    if (_c.draft != null) {
      switch (hitAt(at, forWire: true)) {
        case EndHit(:final end):
          final from = _c.draft!.from;
          unawaited(
            _c.finishWire(end).then((ok) {
              if (ok) {
                widget.onAnnounce?.call(
                  'Wired ${endName(from, _c.doc)} to ${endName(end, _c.doc)}.',
                );
              }
            }),
          );
        case _:
          _c.bendAt(l.snap(at));
      }
      return;
    }
    switch (hitAt(at)) {
      case PartHit(:final id):
        _c.select(id, add: shift);
      case EndHit(:final end):
        _c.startWire(end);
        widget.onAnnounce?.call(
          'Wire from ${endName(end, _c.doc)}. Tap where it goes.',
        );
      case WireHit(:final id):
        _c.selectWire(id);
      case BoardHit():
        _c.select('board');
      case EmptyHit():
        _c.clearSelection();
    }
  }

  void _startPinch() {
    _long?.cancel();
    if (_mode == _Mode.dragPart) _c.cancelDrag();
    if (_pressed case final id?) _c.sim?.control(id, 'pressed', false);
    _pressed = null;
    _mode = _Mode.pinch;
    final [a, b] = _pointers.values.take(2).toList();
    _pinchDistance = max((a - b).distance, 1);
    _pinchAngle = (b - a).direction;
    _pinchScale = scale;
    _pinchOffset = offset;
    _pinchFocal = (a + b) / 2;
    setState(() {
      _box = null;
      _magnifyAt = null;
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
    setState(() {
      scale = next;
      offset = focal - at * next;
    });
    // A twist past 45 degrees turns the selection a quarter.
    var turn = (b - a).direction - _pinchAngle;
    while (turn > pi) {
      turn -= 2 * pi;
    }
    while (turn < -pi) {
      turn += 2 * pi;
    }
    if (turn.abs() > pi / 4 && _c.selected.isNotEmpty) {
      _pinchAngle = (b - a).direction;
      unawaited(_c.rotateSelection(by: turn > 0 ? 90 : 270));
    }
  }

  void _signal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      final zoom =
          HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed;
      if (zoom) {
        zoomBy(e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, around: e.localPosition);
      } else {
        setState(() => offset -= e.scrollDelta);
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
    setState(() => offset += e.panDelta);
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
              builder: (context, _) => Semantics(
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
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: WorkbenchBackPainter(
                                  layout: _l!,
                                  colors: colors,
                                  text: text,
                                  textScaler: simLabelScaler(context),
                                  scale: scale,
                                  offset: offset,
                                  litNet: switch (sim?.probe) {
                                    NetProbe(:final net) => net,
                                    _ => null,
                                  },
                                  litHoles: {..._touched, ..._legStrips()},
                                  netTints: _netTints(),
                                ),
                              ),
                            ),
                          ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _l == null || sim == null
                                ? null
                                : WorkbenchPainter(
                                    back: false,
                                    layout: _l!,
                                    controller: _c,
                                    sim: sim,
                                    colors: colors,
                                    text: text,
                                    textScaler: simLabelScaler(context),
                                    scale: scale,
                                    offset: offset,
                                    hover: _hover,
                                    box: _box,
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
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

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
        'Drawing a wire from ${endName(d.from, _c.doc)}.',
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
  });

  final BreadboardLayout layout;
  final SimColors colors;
  final TextStyle text;

  /// The labels' text size ([simLabelScaler]).
  final TextScaler textScaler;
  final double scale;
  final Offset offset;
  final int? litNet;
  final Set<String> litHoles;
  final Map<String, int>? netTints;

  @override
  void paint(Canvas canvas, Size size) {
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
    ).paint(canvas, layout.size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(WorkbenchBackPainter old) =>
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
    required this.scale,
    required this.offset,
    this.hover,
    this.box,
    this.highlight,
    this.back = true,
    this.textScaler = TextScaler.noScaling,
  });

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
  final double scale;
  final Offset offset;

  /// The pointer, in view coordinates, for the wire being drawn.
  final Offset? hover;
  final Rect? box;

  /// A point to ring brightly, in drawing units: the magnifier's pick.
  final Offset? highlight;

  static const seatedColour = SimColors.pinSeated;
  static const openColour = SimColors.pinOpen;

  @override
  void paint(Canvas canvas, Size size) {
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
    BreadboardFrontPainter(
      layout,
      sim,
      colors,
      text,
      textScaler: textScaler,
    ).paint(canvas, layout.size);
    _rings(canvas);
    _selection(canvas);
    _draft(canvas);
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
      }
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
  bool shouldRepaint(WorkbenchPainter old) => true;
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
