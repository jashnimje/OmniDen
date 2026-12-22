/// The schematic view: the same circuit drawn with standard symbols, laid
/// out by a small placer. Each board pin the circuit uses gets a line out
/// to the right; the parts on it hang below toward ground or above toward
/// the supply, one after another as the current flows; parts with more
/// pins sit in a column on the right and are wired to where their nets
/// already are. Supply pins take a ground or supply symbol, not a wire.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../design/canvas/sim_colors.dart';
import 'part_names.dart';
import 'sim_controller.dart';
import 'sim_labels.dart';

const _grid = 20.0;
const _partLength = 60.0;

/// A symbol in the schematic: a part between its pins.
class SchematicPart {
  SchematicPart(this.id, this.kind, this.pins, this.body);

  final String id;
  final PartKind kind;
  final Map<String, Offset> pins;
  final Rect body;

  /// Drawn as a box with named pins, not as a symbol.
  bool get boxed => kind.pins.length > 2 && kind.id != 'knob';
}

class SchematicWire {
  const SchematicWire(this.points, this.net);
  final List<Offset> points;
  final int net;
}

/// A ground or supply symbol at a pin.
class SchematicRail {
  const SchematicRail(this.at, this.rail, {required this.up});
  final Offset at;
  final Rail rail;
  final bool up;
}

class SchematicLayout {
  SchematicLayout._(this.circuit, this.wiring);

  final Circuit circuit;
  final Wiring wiring;
  Size size = Size.zero;
  Rect boardBox = Rect.zero;

  /// The board's pins down the right side of its box, by GPIO.
  final Map<int, Offset> boardPins = {};
  final List<SchematicPart> parts = [];
  final List<SchematicWire> wires = [];
  final List<SchematicRail> rails = [];
  final List<Offset> dots = [];
  final List<(Offset, int)> spots = [];

  /// Where each net already is, for wiring the next pin to it.
  final Map<int, List<Offset>> _netPoints = {};
  final Set<String> _placed = {};

  static SchematicLayout of(Circuit circuit, Wiring wiring) =>
      SchematicLayout._(circuit, wiring).._build();

  Rail? _railOf(Net n) => n.rail;

  Net _net(String part, String pin) => wiring.netOf(part, pin);

  void _point(int net, Offset at) {
    _netPoints.putIfAbsent(net, () => []).add(at);
    spots.add((at, net));
  }

  /// The GPIOs the circuit's nets name, lowest first.
  List<int> get _gpios {
    final out = <int>{};
    for (final n in circuit.nets) {
      for (final p in n.pins) {
        if (!p.isBoard) continue;
        final r = wiring.board.resolve(p.pin);
        if (r?.gpio != null) out.add(r!.gpio!);
      }
    }
    return out.toList()..sort();
  }

  /// The two-pin parts and knobs a net carries that are not placed yet.
  List<(PartModel, String)> _onNet(Net net, {bool knobs = true}) => [
    for (final p in wiring.parts.values)
      if (!_placed.contains(p.id))
        for (final d in p.kind.pins)
          if (_net(p.id, d.name) == net &&
              (p.kind.pins.length == 2 ||
                  (knobs && p.kind.id == 'knob' && d.name == 'wiper')))
            (p, d.name),
  ];

  /// Which way a chain from [net] through [part] should go: up when it
  /// ends at a supply, down when at ground; null when it ends at neither.
  bool? _endsUp(PartModel part, String from, {int depth = 0}) {
    if (depth > 6) return null;
    final other = part.kind.pins.firstWhere((d) => d.name != from).name;
    final n = _net(part.id, other);
    final rail = _railOf(n);
    if (rail != null) return rail != Rail.ground;
    final next = [
      for (final (p, pin) in _onNet(n, knobs: false))
        if (p.id != part.id) (p, pin),
    ];
    if (next.length != 1) return null;
    return _endsUp(next.first.$1, next.first.$2, depth: depth + 1);
  }

  void _build() {
    final gpios = _gpios;
    // Lay each lane out at y = 0, then stack them.
    final laneHeights = <(double, double)>[];
    final laneItems = <_Lane>[];
    var widest = 0.0;
    for (final g in gpios) {
      final lane = _Lane(g);
      final net = wiring.pins[g]!.net;
      var x = 60.0;
      final attached = _onNet(net);
      // Where the path from each part ends decides whether it hangs up
      // toward the supply or down toward ground. One that ends at neither
      // goes to the side the others leave free.
      final ends = [
        for (final (p, pin) in attached)
          p.kind.id == 'knob' ? null : _endsUp(p, pin),
      ];
      final ups = ends.where((e) => e == true).length;
      final downs = ends.where((e) => e == false).length;
      for (final (i, (p, pin)) in attached.indexed) {
        if (_placed.contains(p.id)) continue;
        _placed.add(p.id);
        final junction = i < attached.length - 1;
        if (p.kind.id == 'knob') {
          lane.knob(p, x, junction: junction);
          x += 70;
          continue;
        }
        lane.chain(
          this,
          p,
          pin,
          x,
          up: ends[i] ?? (downs > ups),
          junction: junction,
        );
        x += 70;
      }
      lane.end = max(x - 70, 30);
      widest = max(widest, x);
      laneItems.add(lane);
      laneHeights.add((lane.above, lane.below));
    }
    // The board's box, as tall as its lanes.
    final top = 40.0;
    var y = top;
    final laneY = <double>[];
    for (final (above, below) in laneHeights) {
      y += max(above, _grid);
      laneY.add(y);
      y += max(below, _grid) + _grid;
    }
    final first = laneY.isEmpty ? top : laneY.first;
    final last = laneY.isEmpty ? top : laneY.last;
    boardBox = Rect.fromLTRB(20, first - 40, 140, max(last + 30, first + 40));
    final laneX = boardBox.right;
    for (final (i, lane) in laneItems.indexed) {
      final origin = Offset(laneX, laneY[i]);
      final net = wiring.pins[lane.gpio]!.net.index;
      boardPins[lane.gpio] = origin;
      _point(net, origin);
      wires.add(SchematicWire([origin, origin + Offset(lane.end, 0)], net));
      lane.emit(this, origin);
    }
    // A board pin in the middle of another pin's chain (A0 reading a
    // divider) has nothing of its own to hang: its line goes to the chain's
    // joint, beside the chain so it never runs over a part.
    var side = 0;
    for (final (i, lane) in laneItems.indexed) {
      if (lane.hasParts) continue;
      final net = wiring.pins[lane.gpio]!.net.index;
      final origin = Offset(laneX, laneY[i]);
      final others = [
        for (final p in _netPoints[net] ?? const <Offset>[])
          if (p != origin) p,
      ];
      if (others.isEmpty) continue;
      final to = others.reduce(
        (a, b) => (a - origin).distance <= (b - origin).distance ? a : b,
      );
      final x = max(laneX + 16, to.dx - 26 - (side++ % 3) * 7);
      wires.add(
        SchematicWire([
          origin,
          Offset(x, origin.dy),
          Offset(x, to.dy),
          to,
        ], net),
      );
      dots.add(to);
    }
    // Everything not on a lane goes in a column on the right.
    var colX = laneX + max(widest, 80) + 60;
    var colY = top;
    var lead = 0;
    for (final p in wiring.parts.values) {
      if (_placed.contains(p.id)) continue;
      _placed.add(p.id);
      final pins = p.kind.pins;
      // A part with no pins (one with no model yet) is a box with none.
      final boxed = (pins.length > 2 || pins.isEmpty) && p.kind.id != 'knob';
      final h = boxed ? max(60.0, pins.length * _grid + _grid) : _partLength;
      final w = boxed ? 110.0 : 30.0;
      final body = Rect.fromLTWH(colX + 30, colY, w, h);
      final at = <String, Offset>{};
      if (boxed) {
        for (final (i, d) in pins.indexed) {
          at[d.name] = Offset(body.left, body.top + _grid * (i + 1));
        }
      } else if (p.kind.id == 'knob') {
        at['b'] = Offset(body.center.dx, body.top);
        at['a'] = Offset(body.center.dx, body.bottom);
        at['wiper'] = Offset(body.left - 10, body.center.dy);
      } else {
        at[pins.first.name] = Offset(body.center.dx, body.top);
        at[pins.last.name] = Offset(body.center.dx, body.bottom);
      }
      parts.add(SchematicPart(p.id, p.kind, at, body));
      for (final MapEntry(key: pin, value: point) in at.entries) {
        final net = _net(p.id, pin);
        final rail = _railOf(net);
        if (rail != null) {
          final up = boxed ? rail != Rail.ground : point.dy <= body.center.dy;
          final stub = boxed ? point - const Offset(8, 0) : point;
          if (boxed) wires.add(SchematicWire([point, stub], net.index));
          rails.add(SchematicRail(stub, rail, up: up));
          spots.add((point, net.index));
          continue;
        }
        final existing = _netPoints[net.index];
        if (existing == null || existing.isEmpty) {
          _point(net.index, point);
          continue;
        }
        final from = existing.reduce(
          (a, b) => (a - point).distance < (b - point).distance ? a : b,
        );
        final xm = point.dx - 26 - (lead++ % 5) * 7;
        wires.add(
          SchematicWire([
            from,
            Offset(xm, from.dy),
            Offset(xm, point.dy),
            point,
          ], net.index),
        );
        dots.add(from);
        _point(net.index, point);
      }
      colY = body.bottom + 40;
    }
    var right = colX;
    var bottom = boardBox.bottom;
    for (final p in parts) {
      right = max(right, p.body.right);
      bottom = max(bottom, p.body.bottom);
    }
    for (final r in rails) {
      bottom = max(bottom, r.at.dy + 24);
    }
    for (final w in wires) {
      for (final pt in w.points) {
        right = max(right, pt.dx);
        bottom = max(bottom, pt.dy);
      }
    }
    // Rails above the first lane can reach above the box.
    var minY = boardBox.top;
    for (final r in rails) {
      minY = min(minY, r.at.dy - 30);
    }
    for (final p in parts) {
      minY = min(minY, p.body.top - 10);
    }
    if (minY < 10) _shift(10 - minY);
    size = Size(right + 70, bottom + 30 + max(0, 10 - minY));
  }

  void _shift(double dy) {
    final d = Offset(0, dy);
    boardBox = boardBox.shift(d);
    boardPins.updateAll((_, v) => v + d);
    final moved = [
      for (final p in parts)
        SchematicPart(p.id, p.kind, {
          for (final e in p.pins.entries) e.key: e.value + d,
        }, p.body.shift(d)),
    ];
    parts
      ..clear()
      ..addAll(moved);
    final w = [
      for (final x in wires)
        SchematicWire([for (final p in x.points) p + d], x.net),
    ];
    wires
      ..clear()
      ..addAll(w);
    final r = [
      for (final x in rails) SchematicRail(x.at + d, x.rail, up: x.up),
    ];
    rails
      ..clear()
      ..addAll(r);
    for (var i = 0; i < dots.length; i++) {
      dots[i] += d;
    }
    for (var i = 0; i < spots.length; i++) {
      spots[i] = (spots[i].$1 + d, spots[i].$2);
    }
  }

  SchematicPart? partAt(Offset at) {
    for (final p in parts) {
      if (p.body.inflate(6).contains(at)) return p;
    }
    return null;
  }

  int? netAt(Offset at, {double reach = 10}) {
    var best = reach;
    int? net;
    for (final (p, n) in spots) {
      final d = (p - at).distance;
      if (d < best) {
        best = d;
        net = n;
      }
    }
    for (final w in wires) {
      for (var i = 1; i < w.points.length; i++) {
        final d = _segment(at, w.points[i - 1], w.points[i]);
        if (d < best) {
          best = d;
          net = w.net;
        }
      }
    }
    return net;
  }

  static double _segment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len = ab.distanceSquared;
    if (len == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }
}

/// One lane while it is laid out, relative to its board pin.
class _Lane {
  _Lane(this.gpio);

  final int gpio;
  double above = 0, below = 0, end = 30;
  final _ops = <void Function(SchematicLayout l, Offset o)>[];

  /// Whether any part hangs off this lane.
  bool get hasParts => _ops.isNotEmpty;

  void knob(PartModel p, double x, {required bool junction}) {
    // The wiper sits on the lane, the track runs up and down from it.
    above = max(above, _partLength / 2 + 30);
    below = max(below, _partLength / 2 + 30);
    _ops.add((l, o) {
      final c = o + Offset(x + 14, 0);
      final at = {
        'b': c - const Offset(0, _partLength / 2),
        'a': c + const Offset(0, _partLength / 2),
        'wiper': o + Offset(x, 0),
      };
      final body = Rect.fromCenter(center: c, width: 30, height: _partLength);
      l.parts.add(SchematicPart(p.id, p.kind, at, body));
      if (junction) l.dots.add(o + Offset(x, 0));
      for (final pin in ['a', 'b']) {
        final n = l._net(p.id, pin);
        final rail = n.rail;
        if (rail != null) {
          l.rails.add(SchematicRail(at[pin]!, rail, up: pin == 'b'));
          l.spots.add((at[pin]!, n.index));
        } else {
          l._point(n.index, at[pin]!);
        }
      }
    });
  }

  /// Hangs [first] off the lane at [x], then each part after it on the
  /// same path, until the path reaches a supply or runs out.
  void chain(
    SchematicLayout layout,
    PartModel first,
    String pin,
    double x, {
    required bool up,
    required bool junction,
  }) {
    final steps = <(PartModel, String, String)>[];
    var part = first;
    var from = pin;
    while (true) {
      final to = part.kind.pins.firstWhere((d) => d.name != from).name;
      steps.add((part, from, to));
      final n = layout._net(part.id, to);
      if (n.rail != null) break;
      final next = [
        for (final (p, pn) in layout._onNet(n, knobs: false))
          if (p.id != part.id) (p, pn),
      ];
      if (next.length != 1) break;
      part = next.first.$1;
      from = next.first.$2;
      layout._placed.add(part.id);
    }
    final depth = steps.length * _partLength + 30;
    if (up) {
      above = max(above, depth);
    } else {
      below = max(below, depth);
    }
    _ops.add((l, o) {
      final dir = up ? -1.0 : 1.0;
      var at = o + Offset(x, 0);
      if (junction) l.dots.add(at);
      for (final (p, a, b) in steps) {
        final end = at + Offset(0, dir * _partLength);
        final body = Rect.fromPoints(
          at,
          end,
        ).inflate(0).copyWith(left: at.dx - 15, right: at.dx + 15);
        l.parts.add(SchematicPart(p.id, p.kind, {a: at, b: end}, body));
        final n = l._net(p.id, b);
        if (n.rail != null) {
          l.rails.add(SchematicRail(end, n.rail!, up: up));
          l.spots.add((end, n.index));
        } else {
          l._point(n.index, end);
        }
        at = end;
      }
    });
  }

  void emit(SchematicLayout l, Offset origin) {
    for (final op in _ops) {
      op(l, origin);
    }
  }
}

extension on Rect {
  Rect copyWith({double? left, double? right}) =>
      Rect.fromLTRB(left ?? this.left, top, right ?? this.right, bottom);
}

/// Paints a [SchematicLayout] with the live state: lit LEDs, a pressed
/// button closed, the LCD's lines and the servo's angle in their boxes.
class SchematicPainter extends CustomPainter {
  SchematicPainter(
    this.layout,
    this.controller,
    this.colors,
    this.text, {
    this.textScaler = TextScaler.noScaling,
  }) : super(repaint: controller.drawing);

  final SchematicLayout layout;
  final SimController controller;
  final SimColors colors;
  final TextStyle text;

  /// The labels' text size ([simLabelScaler]).
  final TextScaler textScaler;

  /// The labels the last paint drew, and where.
  @visibleForTesting
  late SimLabels labels;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / layout.size.width);
    labels = SimLabels(textScaler, Offset.zero & layout.size);
    final ink = colors.palette.text;
    final line = Paint()
      ..color = ink
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final probe = controller.probe;
    final litNet = probe is NetProbe ? probe.net : null;
    // The board.
    final box = layout.boardBox;
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(6)),
      Paint()..color = colors.palette.raised,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(6)),
      line,
    );
    _text(
      canvas,
      controller.board.name,
      Offset(box.left + 10, box.top + 8),
      text.copyWith(color: ink, fontWeight: FontWeight.w700),
    );
    for (final MapEntry(key: g, value: at) in layout.boardPins.entries) {
      _text(
        canvas,
        controller.board.labelOf(g),
        at - const Offset(8, 0),
        text.copyWith(color: ink),
        alignRight: true,
        centreY: true,
      );
    }
    if (layout.boardPins.isEmpty) {
      // A circuit on the supply pins alone is wired: its symbols are drawn
      // apart, so the box names the pins it gives.
      final supplies = <String>{
        for (final n in controller.circuit.nets)
          for (final p in n.pins)
            if (p.isBoard && controller.board.resolve(p.pin)?.rail != null)
              p.pin.toUpperCase() == 'GND' ? 'GND' : p.pin,
      };
      _text(
        canvas,
        supplies.isEmpty ? 'Nothing wired' : 'Gives ${supplies.join(' and ')}',
        box.center - const Offset(40, 0),
        text.copyWith(color: colors.palette.muted),
      );
    }
    for (final w in layout.wires) {
      final p = Path()..moveTo(w.points.first.dx, w.points.first.dy);
      for (final pt in w.points.skip(1)) {
        p.lineTo(pt.dx, pt.dy);
      }
      final lit = controller.lit;
      if (w.net == litNet || lit.contains(w.net)) {
        canvas.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..color = colors.palette.accent.withValues(alpha: 0.45),
        );
      }
      canvas.drawPath(
        p,
        lit.isNotEmpty && !lit.contains(w.net)
            ? (Paint()
                ..color = ink.withValues(alpha: 0.25)
                ..strokeWidth = 1.6
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round)
            : line,
      );
    }
    for (final d in layout.dots) {
      canvas.drawCircle(d, 3, Paint()..color = ink);
    }
    for (final r in layout.rails) {
      _rail(canvas, r, line, ink);
    }
    for (final p in layout.parts) {
      final state = controller.parts[p.id] ?? const {};
      _part(canvas, p, state, line, ink);
      final ps = controller.problemsAt(p.id);
      if (ps.isNotEmpty) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(p.body.inflate(6), const Radius.circular(6)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = ps.any((x) => x.danger)
                ? colors.palette.bad
                : colors.palette.warn,
        );
      }
      if (probe == PartProbe(p.id)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(p.body.inflate(9), const Radius.circular(6)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = colors.palette.accent,
        );
      }
    }
  }

  void _rail(Canvas canvas, SchematicRail r, Paint line, Color ink) {
    final at = r.at;
    if (r.rail == Rail.ground) {
      final top = at + const Offset(0, 10);
      canvas.drawLine(at, top, line);
      for (var i = 0; i < 3; i++) {
        final w = 12.0 - i * 4;
        final y = top.dy + i * 4;
        canvas.drawLine(Offset(at.dx - w, y), Offset(at.dx + w, y), line);
      }
      return;
    }
    final up = at - const Offset(0, 12);
    canvas.drawLine(at, up, line);
    canvas.drawLine(up - const Offset(9, 0), up + const Offset(9, 0), line);
    final label = switch (r.rail) {
      Rail.fiveVolt => '5V',
      Rail.threeVolt => '3.3V',
      _ => 'VIN',
    };
    _text(
      canvas,
      label,
      up - const Offset(9, 16),
      text.copyWith(color: ink, fontWeight: FontWeight.w700),
    );
  }

  void _part(
    Canvas canvas,
    SchematicPart p,
    Map<String, Object?> s,
    Paint line,
    Color ink,
  ) {
    final spec = controller.wiring.parts[p.id]?.spec;
    final label = partName(p.id, kind: p.kind.id, label: spec?.label);
    if (p.boxed) {
      canvas.drawRect(p.body, line);
      for (final MapEntry(key: name, value: at) in p.pins.entries) {
        _text(
          canvas,
          name,
          at + const Offset(5, 0),
          text.copyWith(color: ink, fontSize: 10),
          centreY: true,
        );
      }
      final lines = <String>[label, ..._readout(p.kind.id, s)];
      _text(
        canvas,
        lines.join('\n'),
        Offset(p.body.left + 44, p.body.top + 8),
        text.copyWith(color: ink, fontSize: 10, height: 1.3),
      );
      return;
    }
    final names = p.pins.keys.toList();
    // A one-pin part (a touch pad) is a pad at the end of its wire.
    if (names.length < 2) {
      final at = names.isEmpty ? p.body.center : p.pins[names.first]!;
      final pad = Rect.fromCenter(center: at, width: 16, height: 10);
      canvas.drawRect(pad, line);
      _text(
        canvas,
        label,
        at + const Offset(14, -4),
        text.copyWith(color: ink),
      );
      return;
    }
    final a = p.pins[names[0]]!;
    final b = p.pins[names[1]]!;
    if (p.kind.id == 'knob') {
      final top = p.pins['b']!, bottom = p.pins['a']!;
      _zigzag(canvas, top, bottom, line);
      final w = p.pins['wiper']!;
      final mid = Offset(top.dx - 8, (top.dy + bottom.dy) / 2);
      canvas.drawLine(w, mid, line);
      _arrowHead(canvas, w, mid, line);
      _text(
        canvas,
        label,
        top + const Offset(14, 6),
        text.copyWith(color: ink, fontSize: 10),
      );
      return;
    }
    final mid = (a + b) / 2;
    final dir = (b - a) / (b - a).distance;
    final n = Offset(-dir.dy, dir.dx);
    final half = 15.0;
    final s1 = mid - dir * half, s2 = mid + dir * half;
    canvas.drawLine(a, s1, line);
    canvas.drawLine(s2, b, line);
    switch (p.kind.id) {
      case 'resistor':
      case 'light_sensor':
        _zigzag(canvas, s1, s2, line, leads: false);
        if (p.kind.id == 'light_sensor') {
          for (final k in [-4.0, 4.0]) {
            final from = mid + n * 22 + dir * (k - 6);
            final to = mid + n * 10 + dir * k;
            canvas.drawLine(from, to, line);
            _arrowHead(canvas, from, to, line);
          }
        }
      case 'led':
      case 'diode':
        final tri = Path()
          ..moveTo((s1 + n * 9).dx, (s1 + n * 9).dy)
          ..lineTo((s1 - n * 9).dx, (s1 - n * 9).dy)
          ..lineTo(s2.dx, s2.dy)
          ..close();
        final lit = (s['brightness'] as num?)?.toDouble() ?? 0;
        if (p.kind.id == 'led' && lit > 0.02) {
          canvas.drawPath(
            tri,
            Paint()
              ..color = SimColors.ledLight('${s['color']}')
                  .withValues(alpha: 0.4 + 0.6 * lit.clamp(0, 1)),
          );
        }
        canvas.drawPath(tri, line);
        canvas.drawLine(s2 + n * 9, s2 - n * 9, line);
        if (p.kind.id == 'led') {
          for (final k in [0.0, 8.0]) {
            final from = mid + n * 10 + dir * (k - 4);
            final to = mid + n * 20 + dir * (k - 10);
            canvas.drawLine(from, to, line);
            _arrowHead(canvas, from, to, line);
          }
        }
      case 'button':
        final closed = s['pressed'] == true;
        canvas.drawCircle(s1, 2.5, line);
        canvas.drawCircle(s2, 2.5, line);
        final tip = closed ? s2 - n * 3 : s2 - n * 12;
        canvas.drawLine(s1 - n * 3, tip, line);
        canvas.drawLine(mid - n * 8, mid - n * 18, line);
        canvas.drawLine(mid - n * 18 - dir * 5, mid - n * 18 + dir * 5, line);
      case 'buzzer':
        canvas.drawRect(
          Rect.fromCenter(center: mid, width: 16, height: 16),
          line,
        );
        final sounding = s['sounding'] == true;
        if (sounding) {
          _text(
            canvas,
            '${((s['frequency_hz'] as num?) ?? 0).round()} Hz',
            mid + n * 14 - const Offset(0, 6),
            text.copyWith(color: ink, fontSize: 10),
          );
        }
      case 'motor':
        canvas.drawCircle(mid, 13, line);
        _text(canvas, 'M', mid - const Offset(5, 7), text.copyWith(color: ink));
      default:
        canvas.drawRect(Rect.fromPoints(s1 + n * 8, s2 - n * 8), line);
    }
    _text(
      canvas,
      label,
      mid + const Offset(22, -6),
      text.copyWith(color: ink, fontSize: 10),
    );
  }

  List<String> _readout(String kind, Map<String, Object?> s) => switch (kind) {
    'lcd1602_i2c' => [
      for (final l in (s['lines'] as List? ?? const []))
        '$l'.replaceAll(RegExp('[\uE000-\uE007]'), '#'),
    ],
    'servo' => ['${((s['angle'] as num?) ?? 0).round()} deg'],
    'dht22' => [
      '${((s['temperature'] as num?) ?? 0).toStringAsFixed(1)} C, '
          '${((s['humidity'] as num?) ?? 0).round()}%',
    ],
    'hcsr04' => ['${((s['distance_cm'] as num?) ?? 0).round()} cm'],
    'rgb_led' => ['${s['color'] ?? ''}'],
    'relay' => [s['energized'] == true ? 'on' : 'off'],
    _ => const [],
  };

  void _zigzag(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint line, {
    bool leads = true,
  }) {
    final d = b - a;
    final len = d.distance;
    final dir = d / len;
    final n = Offset(-dir.dy, dir.dx);
    final start = leads ? a + dir * (len / 2 - 15) : a;
    final end = leads ? a + dir * (len / 2 + 15) : b;
    if (leads) {
      canvas.drawLine(a, start, line);
      canvas.drawLine(end, b, line);
    }
    final path = Path()..moveTo(start.dx, start.dy);
    const zigs = 6;
    for (var i = 1; i < zigs * 2; i++) {
      final t = i / (zigs * 2);
      final side = i.isOdd ? (i % 4 == 1 ? 1 : -1) : 0;
      final pt = Offset.lerp(start, end, t)! + n * (6.0 * side);
      path.lineTo(pt.dx, pt.dy);
    }
    path.lineTo(end.dx, end.dy);
    canvas.drawPath(path, line);
  }

  void _arrowHead(Canvas canvas, Offset from, Offset to, Paint line) {
    final d = to - from;
    final dir = d / d.distance;
    final n = Offset(-dir.dy, dir.dx);
    canvas.drawLine(to, to - dir * 5 + n * 3, line);
    canvas.drawLine(to, to - dir * 5 - n * 3, line);
  }

  void _text(
    Canvas canvas,
    String s,
    Offset at,
    TextStyle style, {
    bool alignRight = false,
    bool centreY = false,
  }) => labels.paint(
    canvas,
    s,
    style,
    (size) =>
        at - Offset(alignRight ? size.width : 0, centreY ? size.height / 2 : 0),
  );

  @override
  bool shouldRepaint(SchematicPainter old) => true;
}
