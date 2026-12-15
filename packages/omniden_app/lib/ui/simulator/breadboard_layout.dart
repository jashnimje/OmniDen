/// Where everything goes in the breadboard view, worked out from the
/// workbench document: the board drawn from its board map where the
/// document puts it, the breadboard, each part with its pins in their holes
/// and its body beside or between them, and each wire. A lesson's circuit,
/// which gives only nets, is laid out into a document first, so a lesson
/// and the workbench draw the same way. In drawing units; the painter
/// scales them to fit.
library;

import 'dart:math';
import 'dart:ui';

import 'package:omniden_sim/omniden_sim.dart';

import '../boards/board_maps.dart' as maps;

/// The distance between two breadboard holes, in drawing units.
const pitch = 14.0;

/// The app's drawing of [board], or null when it has none.
maps.BoardMap? simBoardMap(String board) =>
    maps.boardMapFor(board) ??
    switch (board) {
      'nano' => maps.arduinoNano,
      'pico2_w' => maps.pico2W,
      'esp32c3' => maps.esp32C3DevKitM1,
      'd1_mini' => maps.d1Mini,
      _ => null,
    };

/// One header pin of the board in the drawing.
class BoardPad {
  const BoardPad(this.pin, this.side, this.at, this.grid);

  final maps.HeaderPin pin;
  final maps.HeaderSide side;
  final Offset at;

  /// Where it is on the workbench grid.
  final GridPoint grid;
}

/// One part in the drawing.
class PartPlace {
  PartPlace({
    required this.spec,
    required this.kind,
    required this.onBreadboard,
    required this.pins,
    required this.body,
    this.part,
    this.seated = const {},
  });

  final PartSpec spec;
  final PartKind kind;

  /// Every pin is seated in a hole.
  final bool onBreadboard;

  /// Each pin, by its name in the part kind, where its leg ends.
  final Map<String, Offset> pins;

  /// The pins in holes, by name.
  final Map<String, bool> seated;

  /// The part's body, for drawing and for taps.
  final Rect body;

  /// The workbench part it draws.
  final BenchPart? part;

  String get id => spec.id;

  /// The direction from the first pin to the last, in radians.
  double get angle {
    final p = pins.values.toList();
    if (p.length < 2) return 0;
    final d = p.last - p.first;
    return atan2(d.dy, d.dx);
  }
}

/// One wire: a run of points, on net [net] (-1 when it joins nothing).
class WireRun {
  const WireRun(
    this.points,
    this.net, {
    this.color,
    this.jumper = false,
    this.id,
  });

  final List<Offset> points;
  final int net;

  /// The wire's colour name.
  final String? color;

  /// A short straight jumper between two holes, drawn flat.
  final bool jumper;

  /// The workbench wire it draws.
  final String? id;
}

/// A tappable point on a net: a pin, a hole a wire lands in, a header pin.
class NetSpot {
  const NetSpot(this.at, this.net);
  final Offset at;
  final int net;
}

class BreadboardLayout {
  BreadboardLayout._(this.doc, this.circuit, this.wiring, this.map);

  /// The document drawn.
  final BenchDoc doc;
  final Circuit circuit;
  final Wiring wiring;
  final maps.BoardMap? map;

  Size size = Size.zero;
  Rect boardRect = Rect.zero;

  /// The breadboard, or null when the circuit has nothing on one.
  Rect? breadboard;
  int columns = 30;
  final List<BoardPad> header = [];
  final List<PartPlace> parts = [];
  final List<WireRun> wires = [];
  final List<NetSpot> spots = [];

  /// Board pins the wires use, by their label in the sim ("board.D2").
  final Map<String, BoardPad> usedPads = {};

  /// Where grid point (0, 0) is drawn.
  Offset origin = Offset.zero;

  /// A lesson's or a sample's circuit, laid out into a document first.
  static BreadboardLayout of(Circuit circuit, Wiring wiring) =>
      ofBench(benchFromCircuit(circuit), wiring, circuit: circuit);

  /// The drawing of [doc]. [wiring] is built from `doc.toCircuit()`, or
  /// from [circuit] when given, which joins the same.
  ///
  /// With [origin], grid point (0, 0) is drawn there and the drawing never
  /// shifts as parts move, as the editor needs. Without it the drawing is
  /// moved to start a margin in from the top left.
  static BreadboardLayout ofBench(
    BenchDoc doc,
    Wiring wiring, {
    Circuit? circuit,
    Offset? origin,
  }) {
    final c = circuit ?? wiring.circuit;
    var l = BreadboardLayout._(doc, c, wiring, simBoardMap(doc.board));
    if (origin != null) {
      l._build(origin);
      final b = l._bounds();
      l.size = Size(b.right + 48, b.bottom + 58);
      return l;
    }
    l._build(Offset.zero);
    // Everything drawn starts a margin in from the top left.
    final bounds = l._bounds();
    final shift = Offset(24 - bounds.left, 28 - bounds.top);
    l = BreadboardLayout._(doc, c, wiring, l.map).._build(shift);
    l.size = Size(bounds.width + 48, bounds.height + 58);
    return l;
  }

  Rect _bounds() {
    var r = boardRect;
    if (breadboard case final b?) r = r.expandToInclude(b);
    for (final p in parts) {
      r = r.expandToInclude(p.body);
      for (final at in p.pins.values) {
        r = r.expandToInclude(Rect.fromCircle(center: at, radius: 4));
      }
    }
    for (final w in wires) {
      for (final at in w.points) {
        r = r.expandToInclude(Rect.fromCircle(center: at, radius: 4));
      }
    }
    return r;
  }

  /// Where grid point [g] is drawn.
  Offset px(GridPoint g) =>
      Offset(origin.dx + g.x * pitch, origin.dy + g.y * pitch);

  /// The grid position under [at], in fractional steps.
  (double, double) gridAt(Offset at) =>
      ((at.dx - origin.dx) / pitch, (at.dy - origin.dy) / pitch);

  /// The nearest grid point to [at].
  GridPoint snap(Offset at) {
    final (x, y) = gridAt(at);
    return GridPoint(x.round(), y.round());
  }

  Offset hole(String row, int col) =>
      px(GridPoint(Breadboard.rowX[row]!, col - 1));

  /// Where hole [name] is drawn, or null when it is not on the breadboard.
  Offset? holeAt(String name) => switch (doc.bb.point(name)) {
    final p? => px(p),
    null => null,
  };

  /// Whether [row] is a power rail.
  static bool isRail(String row) => Breadboard.isRail(row);

  void _build(Offset shift) {
    origin = shift;
    final bb = doc.bb;
    columns = bb.columns;
    if (bb.present) {
      breadboard = Rect.fromLTRB(
        px(const GridPoint(0, 0)).dx - 12,
        px(const GridPoint(0, 0)).dy - 14,
        px(const GridPoint(17, 0)).dx + 12,
        px(GridPoint(0, bb.columns - 1)).dy + 14,
      );
    }
    final m = map;
    final rows = m == null
        ? max(8, wiring.board.gpios.length ~/ 2 + 4)
        : max(m.left.length, m.right.length);
    final topLeft = px(doc.boardAt);
    boardRect = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      benchBoardWidth * pitch,
      (benchBoardHeaderTop + rows + 1.5) * pitch,
    );
    _placeHeader();
    final seats = doc.holeUse.seated;
    for (final p in doc.parts) {
      parts.add(_place(p, seats));
    }
    for (final p in parts) {
      for (final MapEntry(key: name, value: at) in p.pins.entries) {
        spots.add(NetSpot(at, _netOfPin(p.id, name)));
      }
    }
    _wire();
  }

  int _netOfPin(String part, String pin) {
    if (!wiring.parts.containsKey(part)) return -1;
    return wiring.netOf(part, pin).index;
  }

  void _placeHeader() {
    final m = map;
    if (m == null) return;
    void side(List<maps.HeaderPin> pins, maps.HeaderSide s, int dx) {
      for (final (i, p) in pins.indexed) {
        if (p.isGap) continue;
        final g = doc.boardAt + GridPoint(dx, benchBoardHeaderTop + i);
        header.add(BoardPad(p, s, px(g), g));
      }
    }

    side(m.left, maps.HeaderSide.left, 1);
    side(m.right, maps.HeaderSide.right, benchBoardWidth - 1);
  }

  /// The header pin a circuit's board pin is drawn at.
  BoardPad? padFor(String pin) {
    final ref = wiring.board.resolve(pin);
    if (ref == null) return null;
    // The very pin named, when the header prints it.
    final named = header
        .where((h) => h.pin.label.toUpperCase() == pin.toUpperCase())
        .firstOrNull;
    if (named != null) return named;
    if (ref.gpio case final g?) {
      return header.where((h) => h.pin.gpio == g).firstOrNull;
    }
    final use = switch (ref.rail) {
      Rail.ground => maps.HeaderUse.ground,
      Rail.fiveVolt => maps.HeaderUse.fiveVolt,
      Rail.threeVolt => maps.HeaderUse.threeVolt,
      _ => null,
    };
    if (use != null) {
      return header.where((h) => h.pin.kind == use).firstOrNull;
    }
    return header
        .where((h) => const ['VIN', 'VSYS'].contains(h.pin.label.toUpperCase()))
        .firstOrNull;
  }

  /// The part's pins where the document puts them, and its body: two-pin
  /// parts between their legs, the others beside their pin row.
  PartPlace _place(BenchPart p, Map<String, String> seats) {
    final kind = p.partKind;
    final pins = {
      for (final MapEntry(:key, :value) in p.pins.entries) key: px(value),
    };
    final seated = {
      for (final pin in pins.keys) pin: seats.containsKey('${p.id}.$pin'),
    };
    final on = seated.isNotEmpty && seated.values.every((s) => s);
    final along = GridPoint(1, 0).rotated(p.rot);
    final side = GridPoint(0, -1).rotated(p.rot);
    final u = Offset(along.x.toDouble(), along.y.toDouble());
    final s = Offset(side.x.toDouble(), side.y.toDouble());
    final points = pins.values.toList();
    final mid = (points.first + points.last) / 2;
    final len = (points.last - points.first).distance;
    Rect rect(Offset centre, double alongLen, double acrossLen) {
      final a = u * (alongLen / 2), c = s * (acrossLen / 2);
      return Rect.fromPoints(centre - a - c, centre + a + c);
    }

    Rect body;
    if (on && points.length == 2) {
      // Two legs: the body between them, an LED's dome and a button's cap
      // standing up off the board beside the holes so the legs show.
      final (alongLen, acrossLen, lift) = switch (kind.id) {
        'led' => (16.0, 16.0, 12.0),
        'button' => (26.0, 26.0, 14.0),
        'buzzer' => (30.0, 30.0, 16.0),
        'light_sensor' => (14.0, 14.0, 10.0),
        _ => (max(10.0, len - 10), 10.0, 0.0),
      };
      body = rect(mid + s * lift, alongLen, acrossLen);
    } else if (on) {
      final (across, alongLen) = switch (kind.id) {
        'knob' => (40.0, 40.0),
        'hcsr04' => (54.0, 66.0),
        'dht22' => (40.0, 50.0),
        _ => (40.0, max(40.0, len + 20)),
      };
      body = rect(mid + s * (6 + across / 2), alongLen, across);
    } else {
      final fp = p.footprint;
      final (across, alongLen) = switch (kind.id) {
        'lcd1602_i2c' => (
          30.0 + 12.0 * _number(p, 'columns', 16),
          40.0 + 20.0 * _number(p, 'rows', 2),
        ),
        'servo' => (96.0, 56.0),
        'motor' => (56.0, 56.0),
        'resistor' || 'diode' => (10.0, max(16.0, len - 8)),
        'led' => (16.0, 16.0),
        'button' => (26.0, 26.0),
        'buzzer' => (30.0, 30.0),
        'light_sensor' => (14.0, 14.0),
        _ => (max(fp.across * pitch, 40.0), max(fp.along * pitch, len + pitch)),
      };
      final gap = points.length == 2 && !offBoardKinds.contains(kind.id)
          ? 10.0
          : 12.0;
      body = rect(mid + s * (gap + across / 2), alongLen, across);
    }
    return PartPlace(
      spec: PartSpec(id: p.id, kind: p.kind, props: p.props, label: p.label),
      kind: kind,
      onBreadboard: on,
      pins: pins,
      body: body,
      part: p,
      seated: seated,
    );
  }

  static double _number(BenchPart p, String name, num fallback) =>
      ((p.props[name] ?? p.partKind.prop(name)?.defaultValue ?? fallback)
              as num)
          .toDouble();

  /// Where [end] is drawn. A board pin the header has more than once (an
  /// Uno's three GND pins) is drawn at the one nearest [toward].
  Offset? endAt(WireEnd end, {Offset? toward}) => switch (end) {
    PinEnd(:final part, :final pin) =>
      parts.where((p) => p.id == part).firstOrNull?.pins[pin],
    BoardEnd(:final pin) => padNear(pin, toward)?.at,
    HoleEnd(:final hole) => holeAt(hole),
  };

  /// The header pin [pin] is drawn at: [padFor], or of several pins of the
  /// same name, the one nearest [toward].
  BoardPad? padNear(String pin, Offset? toward) {
    final first = padFor(pin);
    if (first == null || toward == null) return first;
    final same = [
      for (final h in header)
        if (h.pin.label == first.pin.label) h,
    ];
    if (same.length < 2) return first;
    return same.reduce(
      (a, b) => (a.at - toward).distance <= (b.at - toward).distance ? a : b,
    );
  }

  /// The net [end] is on, by its index in [wiring], or -1.
  int netOfEnd(WireEnd end) {
    switch (end) {
      case PinEnd(:final part, :final pin):
        return _netOfPin(part, pin);
      case BoardEnd(:final pin):
        final r = wiring.board.resolve(pin);
        if (r?.gpio != null) return wiring.pins[r!.gpio]?.net.index ?? -1;
        if (r?.rail != null) return wiring.rails[r!.rail]?.index ?? -1;
        return -1;
      case HoleEnd():
        final net = doc.netOf(end);
        if (net == null) return -1;
        for (final p in net.pins) {
          if (p.isBoard) return netOfEnd(BoardEnd(p.pin));
          return _netOfPin(p.owner, p.pin);
        }
        return -1;
    }
  }

  void _wire() {
    var lane = 0;
    for (final w in doc.wires) {
      // A board end is placed after the other end, so it can take the
      // nearest of the board's pins of that name.
      final rough = [for (final e in w.ends) e is BoardEnd ? null : endAt(e)];
      final a = endAt(w.from, toward: rough[1] ?? rough[0]);
      final b = endAt(w.to, toward: rough[0] ?? a);
      if (a == null || b == null) continue;
      final net = netOfEnd(w.from) >= 0 ? netOfEnd(w.from) : netOfEnd(w.to);
      final pads = <WireEnd, BoardPad>{};
      for (final (end, at, other) in [(w.from, a, b), (w.to, b, a)]) {
        if (end is BoardEnd) {
          if (padNear(end.pin, other) case final pad?) {
            usedPads[end.text] = pad;
            pads[end] = pad;
          }
        }
        spots.add(NetSpot(at, net));
      }
      List<Offset> points;
      var jumper = false;
      if (w.bends.isNotEmpty) {
        points = [a, for (final g in w.bends) px(g), b];
      } else if (pads[w.from] case final pad?) {
        points = _route(pad, b, lane++);
      } else if (pads[w.to] case final pad?) {
        points = _route(pad, a, lane++).reversed.toList();
      } else if (w.from is HoleEnd && w.to is HoleEnd) {
        points = [a, b];
        jumper = true;
      } else {
        points = _curve(a, b);
      }
      wires.add(WireRun(points, net, color: w.color, jumper: jumper, id: w.id));
    }
  }

  /// A wire from a header pin. Pins on the header away from the far end
  /// go up over the board first, so they do not cross it.
  List<Offset> _route(BoardPad from, Offset to, int lane) {
    final towardsRight = to.dx > boardRect.center.dx;
    final facing = (from.side == maps.HeaderSide.right) == towardsRight;
    if (facing) return _curve(from.at, to, out: towardsRight ? 1 : -1);
    final outX = from.side == maps.HeaderSide.left
        ? boardRect.left - 10 - lane % 4 * 4
        : boardRect.right + 10 + lane % 4 * 4;
    final overY = boardRect.top - 8 - lane % 5 * 5;
    final edgeX = towardsRight
        ? boardRect.right + 18 + lane % 4 * 4
        : boardRect.left - 18 - lane % 4 * 4;
    return [
      from.at,
      Offset(outX, from.at.dy),
      Offset(outX, overY),
      ..._curve(Offset(edgeX, overY), to),
    ];
  }

  /// A gentle curve from [a] to [b], as a jumper wire hangs.
  static List<Offset> _curve(Offset a, Offset b, {double out = 0}) {
    final d = b - a;
    final c1 =
        a +
        Offset(out == 0 ? d.dx / 3 : out * max(24, d.dx.abs() / 3), d.dy / 6);
    final c2 = b - Offset(d.dx / 3, d.dy / 6);
    return [for (var i = 0; i <= 12; i++) _bezier(a, c1, c2, b, i / 12)];
  }

  static Offset _bezier(Offset a, Offset b, Offset c, Offset d, double t) {
    final u = 1 - t;
    return a * (u * u * u) +
        b * (3 * u * u * t) +
        c * (3 * u * t * t) +
        d * (t * t * t);
  }

  /// The part whose body is under [at], if any.
  PartPlace? partAt(Offset at, {double reach = 4}) {
    for (final p in parts.reversed) {
      if (p.body.inflate(reach).contains(at)) return p;
    }
    return null;
  }

  /// The wire nearest [at] within [reach].
  WireRun? wireAt(Offset at, {double reach = 6}) {
    WireRun? best;
    var bestD = reach;
    for (final w in wires) {
      for (var i = 1; i < w.points.length; i++) {
        final d = segmentDistance(at, w.points[i - 1], w.points[i]);
        if (d < bestD) {
          bestD = d;
          best = w;
        }
      }
    }
    return best;
  }

  /// The net nearest [at] within [reach], from pins, holes and wires.
  int? netAt(Offset at, {double reach = 10}) {
    var best = reach;
    int? net;
    for (final s in spots) {
      final d = (s.at - at).distance;
      if (d < best && s.net >= 0) {
        best = d;
        net = s.net;
      }
    }
    for (final w in wires) {
      if (w.net < 0) continue;
      for (var i = 1; i < w.points.length; i++) {
        final d = segmentDistance(at, w.points[i - 1], w.points[i]);
        if (d < best) {
          best = d;
          net = w.net;
        }
      }
    }
    return net;
  }

  static double segmentDistance(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len = ab.distanceSquared;
    if (len == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }
}
