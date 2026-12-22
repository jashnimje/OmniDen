/// Paints the breadboard view in two layers: what stays still (the board,
/// the breadboard and the wires) and what changes every frame (the parts,
/// the pin levels and what is lit for a problem or the meter).
library;

import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../boards/board_maps.dart' as maps;
import 'breadboard_layout.dart';
import 'part_art.dart';
import '../design/canvas/sim_colors.dart';
import 'sim_controller.dart';
import 'sim_labels.dart';

/// The board, the breadboard and the wires.
class BreadboardBackPainter extends CustomPainter {
  BreadboardBackPainter(
    this.layout,
    this.colors,
    this.text, {
    this.litNet,
    this.litNets = const {},
    this.litHoles = const {},
    this.netTints,
    this.textScaler = TextScaler.noScaling,
    this.board = true,
    this.wires = true,
    this.faintBoard = false,
    this.faintBreadboard = false,
    this.faintWires = const {},
    this.offWires = const {},
    this.builtNets,
  });

  final BreadboardLayout layout;
  final SimColors colors;
  final TextStyle text;

  /// Hidden on the workbench: drawn faint.
  final bool faintBoard;
  final bool faintBreadboard;
  final Set<String> faintWires;

  /// Wires turned off on the workbench: drawn faint and dashed.
  final Set<String> offWires;

  /// Paints the board and the breadboard, and the wires. The workbench
  /// paints its wires on a layer of their own over the parts, as jumpers
  /// run over them on a real board.
  final bool board;
  final bool wires;

  /// The labels' text size ([simLabelScaler]).
  final TextScaler textScaler;

  /// The labels the last paint drew, and where.
  @visibleForTesting
  late SimLabels labels;

  /// Holes joined to what a finger or the pointer is on, lit together.
  final Set<String> litHoles;

  /// With Show connections on, each joined hole's net number, so every
  /// net is tinted a colour of its own.
  final Map<String, int>? netTints;

  /// The net the meter touches, drawn brighter.
  final int? litNet;

  /// The nets a wiring step lights; the other wires fade while any is.
  final Set<int> litNets;

  /// The nets wired so far, for a step of a build: only their wires are
  /// drawn. Null draws every wire.
  final Set<int>? builtNets;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / layout.size.width);
    labels = SimLabels(textScaler, Offset.zero & layout.size);
    if (board) {
      _faint(canvas, faintBoard, () => _board(canvas));
      if (layout.breadboard != null) {
        _faint(canvas, faintBreadboard, () => _breadboard(canvas));
      }
    }
    if (wires) _wires(canvas);
  }

  void _board(Canvas canvas) {
    final r = layout.boardRect;
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(10)),
      Paint()..color = SimColors.pcb,
    );
    final map = layout.map;
    final usbTop = map?.usbAtTop ?? true;
    final usb = Rect.fromCenter(
      center: Offset(r.center.dx, usbTop ? r.top + 14 : r.bottom - 14),
      width: 44,
      height: 26,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(usb, const Radius.circular(3)),
      Paint()..color = SimColors.usb,
    );
    final chip = Rect.fromCenter(
      center: r.center + const Offset(0, 30),
      width: 34,
      height: 110,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(chip, const Radius.circular(2)),
      Paint()..color = SimColors.chip,
    );
    final pinText = text.copyWith(
      color: SimColors.onPcb,
      fontSize: 8,
      fontWeight: FontWeight.w600,
    );
    final usedLabels = {for (final p in layout.usedPads.values) p.pin};
    for (final pad in layout.header) {
      canvas.drawRect(
        Rect.fromCenter(center: pad.at, width: 9, height: 9),
        Paint()..color = SimColors.header,
      );
      canvas.drawCircle(pad.at, 2, Paint()..color = SimColors.pad);
      final label = boardPinLabel(pad.pin);
      final used = usedLabels.contains(pad.pin);
      labels.paint(
        canvas,
        label,
        pinText.copyWith(
          fontWeight: used ? FontWeight.w800 : FontWeight.w500,
          color: used
              ? SimColors.onPcb
              : SimColors.onPcb.withValues(alpha: 0.75),
        ),
        (s) => Offset(
          pad.side == maps.HeaderSide.left
              ? pad.at.dx + 8
              : pad.at.dx - 8 - s.width,
          pad.at.dy - s.height / 2,
        ),
      );
    }
  }

  void _breadboard(Canvas canvas) {
    final bb = layout.breadboard!;
    final board = layout.doc.bb;
    canvas.drawRRect(
      RRect.fromRectXY(bb, 6, 6),
      Paint()..color = colors.breadboard,
    );
    canvas.drawRRect(
      RRect.fromRectXY(bb, 6, 6),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = colors.breadboardEdge,
    );
    // The channel down the middle: a gap that joins nothing across it.
    final channelX = (layout.hole('e', 1).dx + layout.hole('f', 1).dx) / 2;
    final channel = Rect.fromCenter(
      center: Offset(channelX, bb.center.dy),
      width: pitch * 1.4,
      height: bb.height - 8,
    );
    canvas.drawRect(
      channel,
      Paint()..color = colors.breadboardEdge.withValues(alpha: 0.75),
    );
    // Each column of five holes is one strip: a faint group joins them.
    final group = Paint()..color = colors.strip;
    final half = pitch * 0.42;
    for (var c = 1; c <= layout.columns; c++) {
      for (final (from, to) in [('a', 'e'), ('f', 'j')]) {
        canvas.drawRRect(
          RRect.fromRectXY(
            Rect.fromPoints(
              layout.hole(from, c) - Offset(half, half),
              layout.hole(to, c) + Offset(half, half),
            ),
            half,
            half,
          ),
          group,
        );
      }
    }
    // Each rail is one long joined strip, or two with a gap at the split,
    // under a + stripe in red or a - stripe in blue.
    final last = layout.columns;
    final runs = board.split
        ? [(1, fullRailSplit), (fullRailSplit + 1, last)]
        : [(1, last)];
    for (final (row, colour) in [
      ('w', SimColors.plus),
      ('x', SimColors.minus),
      ('y', SimColors.minus),
      ('z', SimColors.plus),
    ]) {
      final outer = row == 'w' || row == 'y' ? -0.5 : 0.5;
      for (final (from, to) in runs) {
        final top = layout.hole(row, from), bottom = layout.hole(row, to);
        canvas.drawRRect(
          RRect.fromRectXY(
            Rect.fromPoints(
              top - Offset(half, half),
              bottom + Offset(half, half),
            ),
            half,
            half,
          ),
          group,
        );
        final x = top.dx + outer * pitch;
        canvas.drawLine(
          Offset(x, top.dy - half),
          Offset(x, bottom.dy + half),
          Paint()
            ..color = colour.withValues(alpha: 0.85)
            ..strokeWidth = 1.4,
        );
        for (final y in [top.dy - pitch, bottom.dy + pitch]) {
          _sign(canvas, Offset(x, y), plus: colour == SimColors.plus);
        }
      }
    }
    final hole = Paint()..color = colors.hole;
    for (var c = 1; c <= layout.columns; c++) {
      for (final row in 'wxabcdefghijyz'.split('')) {
        canvas.drawRRect(
          RRect.fromRectXY(
            Rect.fromCenter(
              center: layout.hole(row, c),
              width: 4.2,
              height: 4.2,
            ),
            1,
            1,
          ),
          hole,
        );
      }
    }
    _joined(canvas);
    // The labels as printed: a to j above and below, and every fifth
    // column number down both sides of the terminal strips.
    final label = text.copyWith(color: colors.label, fontSize: 7);
    void write(String s, Offset at) => labels.paint(
      canvas,
      s,
      label,
      (size) => at - Offset(size.width / 2, size.height / 2),
    );

    for (final row in 'abcdefghij'.split('')) {
      write(row, layout.hole(row, 1) - Offset(0, pitch * 0.9));
      write(row, layout.hole(row, last) + Offset(0, pitch * 0.9));
    }
    for (var c = 1; c <= last; c++) {
      if (c != 1 && c % 5 != 0) continue;
      write('$c', layout.hole('a', c) - Offset(pitch, 0));
      write('$c', layout.hole('j', c) + Offset(pitch, 0));
    }
  }

  /// A + or - beside a rail, in its own colour.
  void _sign(Canvas canvas, Offset at, {required bool plus}) {
    final paint = Paint()
      ..color = plus ? SimColors.plus : SimColors.minus
      ..strokeWidth = 1.3;
    canvas.drawLine(
      at - Offset(pitch * 0.25, 0),
      at + Offset(pitch * 0.25, 0),
      paint,
    );
    if (plus) {
      canvas.drawLine(
        at - Offset(0, pitch * 0.25),
        at + Offset(0, pitch * 0.25),
        paint,
      );
    }
  }

  /// The holes a touch lights, and each net's own tint.
  void _joined(Canvas canvas) {
    final tints = netTints;
    if (tints != null) {
      for (final MapEntry(key: name, value: net) in tints.entries) {
        final at = layout.holeAt(name);
        if (at == null) continue;
        canvas.drawCircle(
          at,
          pitch * 0.4,
          Paint()..color = colors.netTint(net),
        );
      }
    }
    if (litHoles.isEmpty) return;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = colors.palette.accent;
    final fill = Paint()..color = colors.palette.accent.withValues(alpha: 0.35);
    for (final name in litHoles) {
      final at = layout.holeAt(name);
      if (at == null) continue;
      canvas.drawCircle(at, pitch * 0.38, fill);
      canvas.drawCircle(at, pitch * 0.38, ring);
    }
  }

  void _faint(Canvas canvas, bool faint, void Function() paint) {
    if (!faint) return paint();
    canvas.saveLayer(null, Paint()..color = SimColors.faint);
    paint();
    canvas.restore();
  }

  void _wires(Canvas canvas) {
    final railOf = {
      for (final MapEntry(key: rail, value: net) in layout.wiring.rails.entries)
        net.index: rail.name,
    };
    final signalIndex = <int, int>{};
    for (final w in layout.wires) {
      if (builtNets case final built? when !built.contains(w.net)) continue;
      final off = offWires.contains(w.id);
      if (off || faintWires.contains(w.id)) {
        canvas.saveLayer(null, Paint()..color = SimColors.faint);
      }
      _wire(canvas, w, railOf, signalIndex, dashed: off);
      if (off || faintWires.contains(w.id)) canvas.restore();
    }
  }

  void _wire(
    Canvas canvas,
    WireRun w,
    Map<int, String> railOf,
    Map<int, int> signalIndex, {
    bool dashed = false,
  }) {
    {
      final rail = railOf[w.net];
      final colour = colors.wire(
        w.color,
        rail: rail,
        index: signalIndex.putIfAbsent(w.net, () => signalIndex.length),
      );
      var path = Path()..moveTo(w.points.first.dx, w.points.first.dy);
      for (final p in w.points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      if (dashed) path = dashedPath(path);
      final lit = w.net == litNet || litNets.contains(w.net);
      final faded = litNets.isNotEmpty && !litNets.contains(w.net);
      final width = w.jumper ? 2.6 : 3.2;
      if (lit) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width + 6
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round
            ..color = colors.palette.accent.withValues(alpha: 0.45),
        );
      }
      if (colors.wireEdge.a > 0 && colour == colors.blackWire) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width + 1.6
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round
            ..color = colors.wireEdge,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = faded ? colour.withValues(alpha: 0.25) : colour,
      );
      for (final end in [w.points.first, w.points.last]) {
        canvas.drawCircle(
          end,
          2.4,
          Paint()..color = faded ? colour.withValues(alpha: 0.25) : colour,
        );
      }
    }
  }

  @override
  bool shouldRepaint(BreadboardBackPainter old) =>
      old.layout != layout ||
      old.litNet != litNet ||
      !setEquals(old.litNets, litNets) ||
      !setEquals(old.builtNets, builtNets) ||
      !setEquals(old.litHoles, litHoles) ||
      !mapEquals(old.netTints, netTints) ||
      old.colors.palette != colors.palette ||
      old.textScaler != textScaler ||
      old.board != board ||
      old.wires != wires ||
      old.faintBoard != faintBoard ||
      old.faintBreadboard != faintBreadboard ||
      !setEquals(old.faintWires, faintWires) ||
      !setEquals(old.offWires, offWires);
}

/// [path] cut into dashes, for something turned off.
Path dashedPath(Path path, {double dash = 5, double gap = 4}) {
  final out = Path();
  for (final m in path.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += dash + gap) {
      out.addPath(m.extractPath(d, min(d + dash, m.length)), Offset.zero);
    }
  }
  return out;
}

/// What a board pin is printed as: "D2", "A0", "5V".
String boardPinLabel(maps.HeaderPin p) =>
    p.label.startsWith('pin ') ? 'D${p.label.substring(4)}' : p.label;

/// The parts as they are now, the pins the program drives high, and what
/// a problem or the meter lights.
class BreadboardFrontPainter extends CustomPainter {
  BreadboardFrontPainter(
    this.layout,
    this.controller,
    this.colors,
    this.text, {
    this.textScaler = TextScaler.noScaling,
    this.faintParts = const {},
    this.offParts = const {},
  }) : super(repaint: controller.drawing);

  /// Parts hidden on the workbench, drawn faint, and parts turned off,
  /// drawn faint inside a dashed outline.
  final Set<String> faintParts;
  final Set<String> offParts;

  final BreadboardLayout layout;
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
    final c = controller;
    // Header pins the program drives high glow green.
    for (final MapEntry(key: label, value: pad) in layout.usedPads.entries) {
      final gpio = pad.pin.gpio;
      if (gpio == null) continue;
      final (drive, level) = c.pins[gpio] ?? (0, -1);
      final output = drive == Drive.high.index || drive == Drive.low.index;
      if (output && level == 1) {
        canvas.drawCircle(
          pad.at,
          5.5,
          Paint()..color = SimColors.pinHigh.withValues(alpha: 0.85),
        );
      }
      if (c.problemsAt(label).isNotEmpty) {
        _ring(
          canvas,
          Rect.fromCircle(center: pad.at, radius: 8),
          _problemColour(c, label),
        );
      }
    }
    // The board's own LED on pin 13.
    final led13 = c.pins[13];
    if (layout.map != null && c.board.usesOf(13).contains(PinUse.led)) {
      final at = layout.boardRect.topCenter + const Offset(-22, 36);
      final lit =
          led13 != null && led13.$2 == 1 && led13.$1 == Drive.high.index;
      canvas.drawRect(
        Rect.fromCenter(center: at, width: 8, height: 5),
        Paint()..color = lit ? SimColors.boardLed : SimColors.boardLedOff,
      );
      _small(canvas, 'L', at + const Offset(-10, 0));
    }
    final on = layout.boardRect.topCenter + const Offset(22, 36);
    canvas.drawRect(
      Rect.fromCenter(center: on, width: 8, height: 5),
      Paint()..color = SimColors.pinHigh,
    );
    _small(canvas, 'ON', on + const Offset(-13, 0));

    for (final p in layout.parts) {
      final off = offParts.contains(p.id);
      final faint = off || faintParts.contains(p.id);
      if (faint) canvas.saveLayer(null, Paint()..color = SimColors.faint);
      paintPart(canvas, p, c.parts[p.id] ?? const {}, colors, text: text);
      if (faint) canvas.restore();
      if (off) {
        canvas.drawPath(
          dashedPath(Path()..addRect(p.body.inflate(3))),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = colors.palette.muted,
        );
      }
      final label = p.spec.label;
      if (label != null && p.onBreadboard && p.kind.pins.length == 2) {
        labels.paint(
          canvas,
          label,
          text.copyWith(color: colors.label, fontSize: 8),
          (s) => Offset(p.body.right + 4, p.body.center.dy - s.height / 2),
        );
      } else if (label != null && !p.onBreadboard) {
        labels.paint(
          canvas,
          label,
          text.copyWith(color: colors.palette.text, fontSize: 9),
          (_) => Offset(p.body.left, p.body.bottom + 3),
        );
      }
      if (c.problemsAt(p.id).isNotEmpty) {
        _ring(canvas, p.body.inflate(5), _problemColour(c, p.id));
      }
      if (c.probe == PartProbe(p.id)) {
        _ring(canvas, p.body.inflate(8), colors.palette.accent);
      }
    }
    final probe = c.probe;
    if (probe is NetProbe) {
      for (final s in layout.spots.where((s) => s.net == probe.net)) {
        canvas.drawCircle(
          s.at,
          5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = colors.palette.accent,
        );
      }
    }
  }

  Color _problemColour(SimController c, String at) {
    final ps = c.problemsAt(at);
    final selected = c.selected != null && c.selected!.where.contains(at);
    final danger = ps.any((p) => p.danger);
    final base = danger ? colors.palette.bad : colors.palette.warn;
    return selected ? base : base.withValues(alpha: 0.7);
  }

  void _ring(Canvas canvas, Rect r, Color colour) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = colour,
    );
  }

  void _small(Canvas canvas, String s, Offset at) => labels.paint(
    canvas,
    s,
    text.copyWith(color: SimColors.onPcb, fontSize: 7),
    (size) => at - Offset(size.width / 2, size.height / 2),
  );

  @override
  bool shouldRepaint(BreadboardFrontPainter old) => true;
}
