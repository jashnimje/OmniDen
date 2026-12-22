/// The drawings of the lesson scenes, from the model the engine's
/// `lessonSceneModel` returns: a circuit idea as a loop with its parts and
/// the current moving round it, a waveform from lanes of levels, a protocol
/// as a sequence of messages, a timeline, and the breadboard's strips.
/// Every value written on a drawing comes from the model, so the drawing
/// follows the controls. [phase] is the seconds an animation has run, and
/// null for the still a reduced-motion device gets.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../design/canvas/part_colors.dart';
import '../../design/canvas/sim_colors.dart';
import '../../design/design.dart';

part 'scene_canvas_more.dart';

typedef SceneJson = Map<String, Object?>;

/// The colours and text a scene draws with.
class SceneInk {
  SceneInk(this.palette, this.scaler, {required this.base});

  final OmniPalette palette;
  final TextScaler scaler;

  /// The theme's text style, for its font.
  final TextStyle base;

  Color get wire => palette.muted;
  Color get text => palette.text;
  Color get flow => palette.accent;

  TextPainter paragraph(
    String s, {
    Color? color,
    bool strong = false,
    double maxWidth = double.infinity,
    TextAlign align = TextAlign.left,
  }) {
    final style = base
        .merge(strong ? OmniText.label : OmniText.labelSmall)
        .copyWith(color: color ?? palette.text);
    return TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      textAlign: align,
    )..layout(maxWidth: maxWidth);
  }

  /// Writes [s] with its [anchor] corner at [at]: (0, 0) top left, (0.5,
  /// 0.5) centred, (1, 0.5) right middle. Returns where it went.
  Rect label(
    Canvas canvas,
    String s,
    Offset at, {
    Offset anchor = Offset.zero,
    Color? color,
    bool strong = false,
    double maxWidth = double.infinity,
    bool backed = false,
  }) {
    final p = paragraph(s, color: color, strong: strong, maxWidth: maxWidth);
    final o = at - Offset(p.width * anchor.dx, p.height * anchor.dy);
    final r = o & p.size;
    if (backed) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(r.inflate(3), const Radius.circular(4)),
        Paint()..color = palette.raised,
      );
    }
    p.paint(canvas, o);
    return r;
  }

  /// One line of label text's height.
  double get line => paragraph('Hg').height;
}

double _num(Object? v, [double fallback = 0]) =>
    (v as num?)?.toDouble() ?? fallback;

List<SceneJson> _list(Object? v) => [
  for (final e in v as List? ?? const []) (e as Map).cast<String, Object?>(),
];

String _readout(SceneJson m, String label) =>
    _list(m['readouts']).where((r) => r['label'] == label).firstOrNull?['text']
        as String? ??
    '';

/// How tall the drawing of [m] is at [width], with labels at [ink]'s size.
double sceneHeight(SceneJson m, double width, SceneInk ink) {
  final line = ink.line;
  final group = m['group'];
  final kind = m['kind'];
  switch (m['draw']) {
    case 'bands':
      return _BandsPainter.measure(ink);
    case 'meter':
      return _MeterPainter.measure(ink);
    case 'list':
      return _ListPainter.measure(m, width, ink);
    case 'blocks':
      return _BlocksPainter.measure(m, width, ink);
    case 'curve':
      return _CurvePainter.measure(ink);
    case 'tree':
      return _TreePainter.measure(m, width, ink);
  }
  if (kind == 'breadboard') {
    return _BreadboardPainter.rows.length * _pitch(m, width) + 2 * line + 24;
  }
  if (group == 'timing' || kind == 'pwm-brightness') {
    final lanes = _list(m['lanes']).length;
    final swatches = m['swatches'] == null ? 0 : 2 * line + 28;
    return math.max(1, lanes) * (34 + 2 * line) + line + 16 + swatches;
  }
  if (m['messages'] != null) return _SequencePainter.measure(m, width, ink);
  if (kind == 'cores') return 2 * (30 + line) + 4 * line + 36;
  if (kind == 'deep-sleep' || kind == 'capacitor') return 150 + 3 * line;
  if (kind == 'adc') return 90 + 4 * line;
  return 190 + 3 * line;
}

double _pitch(SceneJson m, double width) {
  final cols = _num(m['columns'], 30);
  return math.min(14, (width - 24) / cols);
}

/// The painter for scene [m].
CustomPainter scenePainter(SceneJson m, SceneInk ink, double? phase) =>
    switch (m['draw']) {
      'bands' => _BandsPainter(m, ink),
      'meter' => _MeterPainter(m, ink),
      'list' => _ListPainter(m, ink),
      'blocks' => _BlocksPainter(m, ink),
      'curve' => _CurvePainter(m, ink, phase),
      'tree' => _TreePainter(m, ink),
      _ => _byKind(m, ink, phase),
    };

CustomPainter _byKind(SceneJson m, SceneInk ink, double? phase) =>
    switch (m['kind']) {
      'breadboard' => _BreadboardPainter(m, ink),
      'adc' => _AdcPainter(m, ink),
      'capacitor' => _CapacitorPainter(m, ink, phase),
      'deep-sleep' => _SleepPainter(m, ink, phase),
      'cores' => _CoresPainter(m, ink, phase),
      'pwm-brightness' => _WavePainter(m, ink, phase, led: true),
      _ when m['messages'] != null => _SequencePainter(m, ink, phase),
      _ when m['group'] == 'timing' => _WavePainter(m, ink, phase),
      _ => _LoopPainter(m, ink, phase),
    };

/// The hole of a breadboard scene under [at], for a tap.
String? breadboardHoleAt(SceneJson m, Size size, Offset at) {
  final pitch = _pitch(m, size.width);
  final cols = _num(m['columns'], 30).round();
  final x0 = (size.width - cols * pitch) / 2;
  final col = ((at.dx - x0) / pitch).floor() + 1;
  if (col < 1 || col > cols) return null;
  final y0 = _BreadboardPainter.top;
  for (final (i, row) in _BreadboardPainter.rows.indexed) {
    if (row == ' ') continue;
    final y = y0 + i * pitch + pitch / 2;
    if ((at.dy - y).abs() <= pitch * 0.6) return '$row$col';
  }
  return null;
}

// ------------------------------------------------------------ circuit loop

enum _Part { resistor, led, contact, button, coil, transistor, pin, gap, box }

class _Slot {
  const _Slot(this.part, this.label, {this.on = false, this.note});

  final _Part part;
  final String label;
  final bool on;
  final String? note;
}

/// A loop with a source on its left and parts down its right, the current
/// as dots moving round it clockwise.
class _LoopPainter extends CustomPainter {
  _LoopPainter(this.m, this.ink, this.phase);

  final SceneJson m;
  final SceneInk ink;
  final double? phase;

  List<_Slot> get _slots {
    final r = _list(m['readouts']);
    String nodeV(String key) {
      final v = (m['nodes'] as Map?)?[key];
      return v == null ? '' : '${_num(v).toStringAsFixed(2)} V';
    }

    switch (m['kind']) {
      case 'loop':
        return [
          _Slot(
            _Part.contact,
            m['closed'] == true ? 'switch closed' : 'switch open',
            on: m['closed'] == true,
          ),
          _Slot(
            _Part.resistor,
            'resistor, ${_readout(m, 'Across the resistor')}',
          ),
          _Slot(_Part.led, 'LED, ${_readout(m, 'Across the LED')}', on: true),
        ];
      case 'ohms-law':
        return [_Slot(_Part.resistor, _readout(m, 'R'))];
      case 'divider':
        return [
          const _Slot(_Part.resistor, 'R1'),
          _Slot(_Part.resistor, 'R2', note: 'Out ${_readout(m, 'Out')}'),
        ];
      case 'pull':
        final pressed = m['pressed'] == true;
        final pin = 'pin ${m['level']}';
        return switch (m['mode']) {
          'up' => [
            _Slot(_Part.resistor, 'pull-up'),
            _Slot(
              _Part.button,
              pressed ? 'held' : 'up',
              on: pressed,
              note: pin,
            ),
          ],
          'down' => [
            _Slot(_Part.button, pressed ? 'held' : 'up', on: pressed),
            _Slot(_Part.resistor, 'pull-down', note: pin),
          ],
          _ => [
            const _Slot(_Part.gap, 'nothing'),
            _Slot(
              _Part.button,
              pressed ? 'held' : 'up',
              on: pressed,
              note: pin,
            ),
          ],
        };
      case 'led-resistor':
        return [
          _Slot(_Part.resistor, 'resistor, ${_readout(m, 'Resistor takes')}'),
          _Slot(_Part.led, 'LED, ${_readout(m, 'LED takes')}', on: true),
        ];
      case 'transistor':
        return [
          const _Slot(_Part.resistor, 'load'),
          _Slot(
            _Part.transistor,
            'transistor ${m['mode']}',
            on: m['on'] == true,
            note: 'pin ${m['on'] == true ? 'HIGH' : 'LOW'}',
          ),
        ];
      case 'relay':
        return [
          _Slot(
            _Part.coil,
            m['diode'] == true ? 'coil + diode' : 'coil',
            on: m['diode'] == true,
            note: 'contact ${m['closed'] == true ? 'closed' : 'open'}',
          ),
          _Slot(
            _Part.contact,
            m['on'] == true ? 'driver on' : 'driver off',
            on: m['on'] == true,
          ),
        ];
      case 'level-shift':
        final pin = '3.3 V pin ${nodeV('pin')}';
        return switch (m['mode']) {
          'direct' => [_Slot(_Part.pin, pin, on: m['ok'] == true)],
          'divider' => [
            const _Slot(_Part.resistor, 'R1'),
            _Slot(_Part.resistor, 'R2', note: pin),
          ],
          _ => [
            const _Slot(_Part.box, 'level shifter'),
            _Slot(_Part.pin, pin, on: m['ok'] == true),
          ],
        };
    }
    return [for (final x in r) _Slot(_Part.box, '${x['text']}')];
  }

  String get _source => switch (m['kind']) {
    'led-resistor' =>
      'pin ${(m['nodes'] as Map?)?['pin'] is num ? '${_num((m['nodes'] as Map)['pin']).toStringAsFixed(2)} V' : ''}',
    'level-shift' => '5 V signal',
    _ => '+${_num((m['nodes'] as Map?)?['top']).toStringAsFixed(1)} V',
  };

  @override
  void paint(Canvas canvas, Size size) {
    final slots = _slots;
    // Room on the left for the source's label, as wide as the text needs.
    final sourceWidth = ink.paragraph(_source, strong: true).width;
    final left = math.min(
      math.max(size.width * 0.3, sourceWidth + 34),
      size.width * 0.45,
    );
    final right = math.max(size.width * 0.56, left + 80);
    final top = ink.line + 10;
    final bottom = size.height - ink.line - 10;
    final wire = Paint()
      ..color = ink.wire
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    // The loop.
    final loop = Path()
      ..moveTo(left, top)
      ..lineTo(right, top)
      ..lineTo(right, bottom)
      ..lineTo(left, bottom)
      ..close();
    canvas.drawPath(loop, wire);
    // The source, on the left side.
    final mid = (top + bottom) / 2;
    final clear = Paint()..color = ink.palette.raised;
    canvas.drawRect(
      Rect.fromCenter(center: Offset(left, mid), width: 30, height: 26),
      clear,
    );
    final plate = Paint()
      ..color = ink.text
      ..strokeWidth = 3;
    canvas
      ..drawLine(Offset(left - 14, mid - 6), Offset(left + 14, mid - 6), plate)
      ..drawLine(Offset(left - 7, mid + 6), Offset(left + 7, mid + 6), plate)
      ..drawLine(Offset(left, top), Offset(left, mid - 6), wire)
      ..drawLine(Offset(left, mid + 6), Offset(left, bottom), wire);
    ink.label(
      canvas,
      _source,
      Offset(left - 20, mid),
      anchor: const Offset(1, 0.5),
      strong: true,
      maxWidth: left - 24,
    );
    ink.label(
      canvas,
      'GND',
      Offset((left + right) / 2, bottom + 4),
      color: ink.palette.muted,
      anchor: const Offset(0.5, 0),
    );
    // The parts, down the right side.
    final step = (bottom - top) / slots.length;
    final labelWidth = size.width - right - 18;
    for (final (i, s) in slots.indexed) {
      final c = Offset(right, top + step * (i + 0.5));
      _part(canvas, s, c, step);
      ink.label(
        canvas,
        s.label,
        c + Offset(s.part == _Part.coil && s.on ? 40 : 18, 0),
        anchor: const Offset(0, 0.5),
        maxWidth: labelWidth,
        color: s.part == _Part.pin && !s.on ? ink.palette.bad : null,
      );
      if (s.note case final note? when s.part != _Part.transistor) {
        // A tap above this part: the node between it and the one before,
        // named beside it on the right.
        final y = top + step * i;
        canvas.drawCircle(Offset(right, y), 4, Paint()..color = ink.text);
        canvas.drawLine(Offset(right, y), Offset(right + 12, y), wire);
        ink.label(
          canvas,
          note,
          Offset(right + 16, y),
          anchor: const Offset(0, 0.5),
          strong: true,
          maxWidth: labelWidth,
          color: note.contains('floating')
              ? ink.palette.warn
              : ink.palette.accent,
          backed: true,
        );
      }
    }
    if (m['kind'] == 'transistor') {
      _base(canvas, Offset(right, top + step * 1.5), left);
    }
    if (m['kind'] == 'relay' && m['diode'] != true) {
      ink.label(
        canvas,
        'kick!',
        Offset(right - 26, top + step * 0.5),
        anchor: const Offset(1, 0.5),
        color: ink.palette.bad,
        strong: true,
      );
    }
    _flow(canvas, loop, _num(m['flow']));
  }

  void _base(Canvas canvas, Offset q, double left) {
    final wire = Paint()
      ..color = ink.wire
      ..strokeWidth = 2;
    final start = Offset(left + 26, q.dy);
    canvas.drawLine(start, q - const Offset(12, 0), wire);
    final r = Rect.fromCenter(
      center: Offset((start.dx + q.dx) / 2, q.dy),
      width: 28,
      height: 10,
    );
    canvas
      ..drawRect(r, Paint()..color = ink.palette.raised)
      ..drawRect(r, wire..style = PaintingStyle.stroke);
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(q.dx - 12, q.dy);
    _flow(canvas, path, _num(m['baseFlow']), open: true);
    // The pin driving the base.
    final on = m['on'] == true;
    canvas.drawRect(
      Rect.fromCenter(center: start, width: 12, height: 12),
      Paint()..color = on ? ink.palette.accent : ink.palette.muted,
    );
    ink.label(
      canvas,
      'pin ${on ? 'HIGH' : 'LOW'}',
      start + const Offset(0, 10),
      anchor: const Offset(0.5, 0),
      strong: true,
      color: on ? ink.palette.accent : ink.palette.muted,
    );
  }

  void _part(Canvas canvas, _Slot s, Offset c, double step) {
    final h = math.min(step * 0.6, 46.0);
    final stroke = Paint()
      ..color = ink.text
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final blank = Paint()..color = ink.palette.raised;
    final body = Rect.fromCenter(center: c, width: 16, height: h);
    switch (s.part) {
      case _Part.resistor:
        canvas
          ..drawRect(body, blank)
          ..drawRect(body, stroke);
      case _Part.led:
        canvas.drawRect(body, blank);
        final glow = _num(m['led']);
        final light = SimColors.ledLight(m['color'] as String?);
        if (glow > 0) {
          canvas.drawCircle(
            c,
            12 + 10 * glow,
            Paint()
              ..color = light.withValues(alpha: 0.25 + 0.5 * glow)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
          );
        }
        final tri = Path()
          ..moveTo(c.dx - 10, c.dy - 8)
          ..lineTo(c.dx + 10, c.dy - 8)
          ..lineTo(c.dx, c.dy + 8)
          ..close();
        canvas
          ..drawPath(tri, Paint()..color = light)
          ..drawPath(tri, stroke)
          ..drawLine(
            Offset(c.dx - 10, c.dy + 8),
            Offset(c.dx + 10, c.dy + 8),
            stroke,
          );
      case _Part.contact:
      case _Part.button:
        canvas.drawRect(body.inflate(2), blank);
        final a = Offset(c.dx, c.dy - h / 2);
        final b = Offset(c.dx, c.dy + h / 2);
        canvas
          ..drawCircle(a, 3, Paint()..color = ink.text)
          ..drawCircle(b, 3, Paint()..color = ink.text);
        if (s.on) {
          canvas.drawLine(a, b, stroke);
        } else {
          canvas.drawLine(a, Offset(c.dx - h * 0.45, c.dy + h * 0.3), stroke);
        }
        if (s.part == _Part.button) {
          final cap = s.on ? c.dx - 8 : c.dx - h * 0.45 - 8;
          canvas.drawLine(
            Offset(cap, c.dy - 6),
            Offset(cap, c.dy + 6),
            stroke..strokeWidth = 4,
          );
        }
      case _Part.coil:
        canvas.drawRect(body.inflate(2), blank);
        for (var i = 0; i < 4; i++) {
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(c.dx, c.dy - h / 2 + h / 8 + i * h / 4),
              width: 16,
              height: h / 4,
            ),
            -math.pi / 2,
            math.pi,
            false,
            stroke,
          );
        }
        if (s.on) {
          // The flyback diode, beside the coil, pointing up to the supply.
          final x = c.dx + 26;
          final d = Paint()
            ..color = ink.palette.accent
            ..strokeWidth = 2
            ..style = PaintingStyle.stroke;
          canvas
            ..drawLine(Offset(c.dx, c.dy - h / 2), Offset(x, c.dy - h / 2), d)
            ..drawLine(Offset(c.dx, c.dy + h / 2), Offset(x, c.dy + h / 2), d)
            ..drawLine(Offset(x, c.dy - h / 2), Offset(x, c.dy + h / 2), d);
          final tri = Path()
            ..moveTo(x - 7, c.dy + 5)
            ..lineTo(x + 7, c.dy + 5)
            ..lineTo(x, c.dy - 6)
            ..close();
          canvas
            ..drawPath(tri, Paint()..color = ink.palette.accent)
            ..drawLine(Offset(x - 7, c.dy - 6), Offset(x + 7, c.dy - 6), d);
        }
      case _Part.transistor:
        canvas
          ..drawCircle(c, 14, blank)
          ..drawCircle(c, 14, stroke)
          ..drawLine(
            Offset(c.dx - 5, c.dy - 8),
            Offset(c.dx - 5, c.dy + 8),
            stroke,
          )
          ..drawLine(
            Offset(c.dx - 5, c.dy - 3),
            Offset(c.dx, c.dy - h / 2),
            stroke,
          )
          ..drawLine(
            Offset(c.dx - 5, c.dy + 3),
            Offset(c.dx, c.dy + h / 2),
            stroke,
          )
          ..drawLine(Offset(c.dx - 12, c.dy), Offset(c.dx - 5, c.dy), stroke);
      case _Part.pin:
        final box = Rect.fromCenter(center: c, width: 22, height: 22);
        canvas
          ..drawRect(
            box,
            Paint()
              ..color = s.on ? ink.palette.accentSoft : ink.palette.badSoft,
          )
          ..drawRect(box, stroke);
      case _Part.box:
        final box = Rect.fromCenter(center: c, width: 26, height: h);
        canvas
          ..drawRect(box, Paint()..color = ink.palette.raised)
          ..drawRect(box, stroke);
      case _Part.gap:
        canvas.drawRect(body.inflate(3), blank);
    }
  }

  /// Dots moving along [path] at a speed that follows the current.
  void _flow(Canvas canvas, Path path, double flow, {bool open = false}) {
    if (flow <= 0) return;
    final dot = Paint()..color = ink.flow;
    for (final metric in path.computeMetrics()) {
      final length = metric.length;
      const gap = 26.0;
      if (phase == null) {
        // A still: arrowheads round the loop in the current's direction.
        for (var d = gap; d < length; d += gap * 3) {
          final t = metric.getTangentForOffset(d);
          if (t == null) continue;
          final a = t.angle;
          final p = t.position;
          final head = Path()
            ..moveTo(p.dx + 6 * math.cos(-a), p.dy + 6 * math.sin(-a))
            ..lineTo(
              p.dx + 6 * math.cos(-a + 2.5),
              p.dy + 6 * math.sin(-a + 2.5),
            )
            ..lineTo(
              p.dx + 6 * math.cos(-a - 2.5),
              p.dy + 6 * math.sin(-a - 2.5),
            )
            ..close();
          canvas.drawPath(head, dot);
        }
        continue;
      }
      final speed = 20 + 120 * flow;
      final shift = (phase! * speed) % gap;
      for (var d = shift; d < length; d += gap) {
        final t = metric.getTangentForOffset(d);
        if (t != null) canvas.drawCircle(t.position, 3.5, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_LoopPainter old) =>
      old.m != m || old.phase != phase || old.ink.palette != ink.palette;
}

// --------------------------------------------------------------- waveforms

class _WavePainter extends CustomPainter {
  _WavePainter(this.m, this.ink, this.phase, {this.led = false});

  final SceneJson m;
  final SceneInk ink;
  final double? phase;
  final bool led;

  @override
  void paint(Canvas canvas, Size size) {
    final lanes = _list(m['lanes']);
    final span = _num(m['span'], 1);
    final unit = '${m['unit'] ?? ''}';
    final line = ink.line;
    final nameWidth = lanes.isEmpty
        ? 0.0
        : lanes
                  .map((l) => ink.paragraph('${l['name']}', strong: true).width)
                  .reduce(math.max) +
              10;
    final x0 = nameWidth;
    final x1 = size.width - (led ? 64 : 6);
    double x(num t) => x0 + (x1 - x0) * (t / span).clamp(0.0, 1.0);
    final laneH = 34 + 2 * line;
    final marks = _list(m['marks']);
    for (final (i, lane) in lanes.indexed) {
      final top = i * laneH + line + 4;
      final hi = top + 4;
      final lo = top + 30;
      ink.label(
        canvas,
        '${lane['name']}',
        Offset(0, (hi + lo) / 2),
        anchor: const Offset(0, 0.5),
        strong: true,
      );
      final levels = [
        for (final l in lane['levels'] as List? ?? const [])
          (_num((l as List)[0]), _num(l[1]).round()),
      ];
      final path = Path();
      final dashed = <(double, double)>[];
      double y(int level) => level == 1
          ? hi
          : level == 0
          ? lo
          : (hi + lo) / 2;
      for (final (j, (t, level)) in levels.indexed) {
        final end = j + 1 < levels.length ? levels[j + 1].$1 : span;
        if (j == 0) {
          path.moveTo(x(t), y(level));
        } else {
          path.lineTo(x(t), y(level));
        }
        path.lineTo(x(end), y(level));
        if (level == -1) dashed.add((x(t), x(end)));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = ink.palette.accent
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
      for (final (a, b) in dashed.where((d) => d.$2 - d.$1 > 48)) {
        ink.label(
          canvas,
          'floating',
          Offset((a + b) / 2, hi),
          anchor: const Offset(0.5, 1),
          color: ink.palette.warn,
        );
      }
      // The marks of this lane, under it. A label that would run into the
      // one before is left out; its bracket still shows.
      var lastRight = double.negativeInfinity;
      for (final mk in marks.where((k) => _num(k['lane']) == i)) {
        final a = x(_num(mk['from']));
        final b = x(_num(mk['to']));
        final label = '${mk['label']}';
        final p = ink.paragraph(label, color: ink.palette.muted);
        final yb = lo + 6;
        final tick = Paint()
          ..color = ink.palette.muted
          ..strokeWidth = 1;
        canvas
          ..drawLine(Offset(a, yb), Offset(b, yb), tick)
          ..drawLine(Offset(a, yb - 3), Offset(a, yb + 3), tick)
          ..drawLine(Offset(b, yb - 3), Offset(b, yb + 3), tick);
        final lx = (a + b) / 2 - p.width / 2;
        if (p.width <= (b - a) + 30 && lx > lastRight + 2) {
          p.paint(canvas, Offset(lx, yb + 2));
          lastRight = lx + p.width;
        }
      }
    }
    // The time axis.
    final axisY = lanes.length * laneH + line + 4;
    ink.label(canvas, '0', Offset(x0, axisY), color: ink.palette.muted);
    ink.label(
      canvas,
      _span(span, unit),
      Offset(x1, axisY),
      anchor: const Offset(1, 0),
      color: ink.palette.muted,
    );
    if (phase case final t?) {
      // A cursor sweeping the window once every four seconds.
      final cx = x(span * ((t / 4) % 1));
      canvas.drawLine(
        Offset(cx, line),
        Offset(cx, axisY - 2),
        Paint()
          ..color = ink.palette.muted
          ..strokeWidth = 1,
      );
    }
    final swatches = _list(m['swatches']);
    if (swatches.isNotEmpty) {
      var sx = x0;
      final sy = axisY + line + 20;
      for (final s in swatches) {
        final lit = s['lit'] == true;
        final c = Offset(sx + 12, sy);
        canvas.drawCircle(c, 11, Paint()..color = PartColors.hex(s['color']));
        canvas.drawCircle(
          c,
          11,
          Paint()
            ..color = lit ? ink.palette.accent : ink.palette.line
            ..style = PaintingStyle.stroke
            ..strokeWidth = lit ? 3 : 1,
        );
        ink.label(
          canvas,
          '${s['label']}',
          c + const Offset(0, 14),
          anchor: const Offset(0.5, 0),
          color: ink.palette.muted,
        );
        sx += 30;
        if (sx + 24 > size.width) break;
      }
    }
    if (led) {
      final c = Offset(size.width - 30, line + 4 + 17);
      final glow = _num(m['led']);
      final light = SimColors.ledLight('red');
      canvas.drawCircle(
        c,
        14 + 8 * glow,
        Paint()
          ..color = light.withValues(alpha: 0.15 + 0.7 * glow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(
        c,
        10,
        Paint()..color = light.withValues(alpha: 0.3 + 0.7 * glow),
      );
      ink.label(
        canvas,
        'LED',
        c + const Offset(0, 22),
        anchor: const Offset(0.5, 0),
        color: ink.palette.muted,
      );
    }
  }

  String _span(double span, String unit) {
    if (unit == 'us' && span >= 1000) {
      return '${(span / 1000).toStringAsFixed(span >= 10000 ? 0 : 1)} ms';
    }
    if (unit == 'ms' && span >= 1000) {
      return '${(span / 1000).toStringAsFixed(span >= 10000 ? 0 : 1)} s';
    }
    return '${span.round()} $unit';
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.m != m || old.phase != phase || old.ink.palette != ink.palette;
}

// -------------------------------------------------------------- sequences

class _SequencePainter extends CustomPainter {
  _SequencePainter(this.m, this.ink, this.phase);

  final SceneJson m;
  final SceneInk ink;
  final double? phase;

  static const _head = 30.0;

  static List<double> _xs(int n, double width) => [
    for (var i = 0; i < n; i++) width * (i + 0.5) / n,
  ];

  static double _rowHeight(SceneInk ink, String label, double span) =>
      ink.paragraph(label, maxWidth: math.max(60, span - 12)).height + 18;

  static double measure(SceneJson m, double width, SceneInk ink) {
    final actors = m['actors'] as List;
    final xs = _xs(actors.length, width);
    var h = _head + ink.line + 8;
    for (final msg in _list(m['messages'])) {
      final span = (xs[_num(msg['to']).round()] - xs[_num(msg['from']).round()])
          .abs();
      h += _rowHeight(ink, '${msg['label']}', span);
    }
    return h + 8;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final actors = [for (final a in m['actors'] as List) '$a'];
    final xs = _xs(actors.length, size.width);
    final messages = _list(m['messages']);
    final shown = phase == null
        ? messages.length
        : ((phase! / 1.1) % (messages.length + 2)).floor().clamp(
            0,
            messages.length,
          );
    for (final (i, a) in actors.indexed) {
      final r = Rect.fromCenter(
        center: Offset(xs[i], _head / 2 + ink.line / 2),
        width: math.min(size.width / actors.length - 8, 110),
        height: _head + ink.line / 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(8)),
        Paint()..color = ink.palette.accentSoft,
      );
      ink.label(
        canvas,
        a,
        r.center,
        anchor: const Offset(0.5, 0.5),
        strong: true,
        color: ink.palette.onAccentSoft,
      );
      canvas.drawLine(
        Offset(xs[i], r.bottom),
        Offset(xs[i], size.height - 4),
        Paint()
          ..color = ink.palette.line
          ..strokeWidth = 1,
      );
    }
    var y = _head + ink.line + 8;
    for (final (i, msg) in messages.indexed) {
      final from = xs[_num(msg['from']).round()];
      final to = xs[_num(msg['to']).round()];
      final label = '${msg['label']}';
      final h = _rowHeight(ink, label, (to - from).abs());
      if (i < shown) {
        final p = ink.paragraph(
          label,
          maxWidth: math.max(60, (to - from).abs() - 12),
          align: TextAlign.center,
        );
        final left = math.min(from, to);
        final mid = left + (to - from).abs() / 2;
        p.paint(canvas, Offset(mid - p.width / 2, y));
        final ay = y + p.height + 6;
        final current = i == shown - 1 && phase != null;
        final paint = Paint()
          ..color = current ? ink.palette.accent : ink.text
          ..strokeWidth = current ? 3 : 2;
        canvas.drawLine(Offset(from, ay), Offset(to, ay), paint);
        final dir = to > from ? -1.0 : 1.0;
        canvas.drawPath(
          Path()
            ..moveTo(to, ay)
            ..lineTo(to + dir * 8, ay - 5)
            ..lineTo(to + dir * 8, ay + 5)
            ..close(),
          Paint()..color = paint.color,
        );
        ink.label(
          canvas,
          '${i + 1}',
          Offset(left - 4, ay),
          anchor: const Offset(1, 0.5),
          color: ink.palette.muted,
        );
      }
      y += h;
    }
  }

  @override
  bool shouldRepaint(_SequencePainter old) =>
      old.m != m || old.phase != phase || old.ink.palette != ink.palette;
}

// --------------------------------------------------------------- timelines

class _SleepPainter extends CustomPainter {
  _SleepPainter(this.m, this.ink, this.phase);

  final SceneJson m;
  final SceneInk ink;
  final double? phase;

  @override
  void paint(Canvas canvas, Size size) {
    final segments = _list(m['segments']);
    final peak = _num(m['peak'], 1);
    final avg = _num(m['average']);
    final top = ink.line + 8;
    final base = size.height - 2 * ink.line - 8;
    final x0 = 4.0;
    final width = size.width - 8;
    // Awake is short beside asleep, so each awake stretch gets a fixed
    // share of the width and the sleep the rest, with a break mark.
    final awakeShare = 0.12;
    final per = width / (segments.length / 2);
    var x = x0;
    final fill = Paint()..color = ink.palette.accentSoft;
    final edge = Paint()
      ..color = ink.palette.accent
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    double y(double ma) => base - (base - top) * (ma / peak).clamp(0.0, 1.0);
    final wave = Path()..moveTo(x0, base);
    for (final s in segments) {
      final awake = s['label'] == 'awake';
      final w = per * (awake ? awakeShare : 1 - awakeShare);
      final ma = _num(s['ma']);
      final r = Rect.fromLTRB(x, y(ma) - (awake ? 0 : 2), x + w, base);
      canvas.drawRect(r, fill);
      wave
        ..lineTo(x, r.top)
        ..lineTo(x + w, r.top);
      ink.label(
        canvas,
        awake ? '${ma.round()} mA' : '${(ma * 1000).toStringAsFixed(0)} uA',
        Offset(x + w / 2, r.top - 2),
        anchor: const Offset(0.5, 1),
        color: ink.palette.muted,
      );
      ink.label(
        canvas,
        '${s['label']}',
        Offset(x + w / 2, base + 4),
        anchor: const Offset(0.5, 0),
        color: ink.palette.muted,
      );
      if (!awake) {
        // The break in the time axis.
        final bx = x + w / 2;
        canvas.drawLine(
          Offset(bx - 4, base + 4),
          Offset(bx + 4, base - 4),
          edge..strokeWidth = 1,
        );
      }
      x += w;
    }
    wave.lineTo(x, base);
    canvas.drawPath(wave, edge..strokeWidth = 2);
    final ay = y(avg);
    final dash = Paint()
      ..color = ink.palette.warn
      ..strokeWidth = 1.5;
    for (var dx = x0; dx < x0 + width; dx += 10) {
      canvas.drawLine(
        Offset(dx, ay),
        Offset(math.min(dx + 5, x0 + width), ay),
        dash,
      );
    }
    ink.label(
      canvas,
      'average ${_readout(m, 'Average')}',
      Offset(x0 + width, ay - 2),
      anchor: const Offset(1, 1),
      color: ink.palette.warn,
      backed: true,
    );
    ink.label(
      canvas,
      'Battery lasts ${_readout(m, 'Battery lasts')}',
      Offset(x0, size.height - ink.line),
      strong: true,
    );
    if (phase case final t?) {
      final cx = x0 + width * ((t / 6) % 1);
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, base),
        Paint()..color = ink.palette.muted,
      );
    }
  }

  @override
  bool shouldRepaint(_SleepPainter old) =>
      old.m != m || old.phase != phase || old.ink.palette != ink.palette;
}

class _CoresPainter extends CustomPainter {
  _CoresPainter(this.m, this.ink, this.phase);

  final SceneJson m;
  final SceneInk ink;
  final double? phase;

  @override
  void paint(Canvas canvas, Size size) {
    final lanes = _list(m['lanes']);
    final blocks = _list(m['blocks']);
    final span = _num(m['span'], 1);
    final nameWidth =
        lanes
            .map((l) => ink.paragraph('${l['name']}', strong: true).width)
            .reduce(math.max) +
        10;
    final laneH = 30 + ink.line;
    final x1 = size.width - 4;
    double x(num t) => nameWidth + (x1 - nameWidth) * (t / span);
    final now = phase == null ? span : span * ((phase! / 6) % 1);
    // Each task its own colour, named in a key under the lanes, since a
    // block is too short on a phone to hold its name.
    final names = <String>{for (final b in blocks) '${b['label']}'}.toList();
    final colours = [
      ink.palette.muted,
      ink.palette.accent,
      ink.palette.warn,
      ink.palette.info,
      ink.palette.bad,
    ];
    Color colourOf(String name) =>
        colours[names.indexOf(name) % colours.length];
    for (final (i, l) in lanes.indexed) {
      final top = ink.line + i * laneH;
      ink.label(
        canvas,
        '${l['name']}',
        Offset(0, top + 15),
        anchor: const Offset(0, 0.5),
        strong: true,
      );
      canvas.drawLine(
        Offset(nameWidth, top + 15),
        Offset(x1, top + 15),
        Paint()
          ..color = ink.palette.line
          ..strokeWidth = 1,
      );
      for (final b in blocks.where((b) => _num(b['lane']) == i)) {
        final from = _num(b['from']);
        if (from > now) continue;
        final to = math.min(_num(b['to']), now);
        final r = Rect.fromLTRB(x(from), top + 2, x(to), top + 28);
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(4)),
          Paint()..color = colourOf('${b['label']}'),
        );
      }
    }
    final axis = ink.line + lanes.length * laneH + 4;
    ink.label(canvas, '0', Offset(nameWidth, axis), color: ink.palette.muted);
    ink.label(
      canvas,
      '${span.round()} ms',
      Offset(x1, axis),
      anchor: const Offset(1, 0),
      color: ink.palette.muted,
    );
    // The key.
    var kx = nameWidth;
    var ky = axis + ink.line + 8;
    for (final n in names) {
      final p = ink.paragraph(n);
      if (kx + 18 + p.width > size.width) {
        kx = nameWidth;
        ky += ink.line + 6;
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(kx, ky + p.height / 2 - 6, 12, 12),
          const Radius.circular(3),
        ),
        Paint()..color = colourOf(n),
      );
      p.paint(canvas, Offset(kx + 16, ky));
      kx += 16 + p.width + 14;
    }
  }

  @override
  bool shouldRepaint(_CoresPainter old) =>
      old.m != m || old.phase != phase || old.ink.palette != ink.palette;
}

class _CapacitorPainter extends CustomPainter {
  _CapacitorPainter(this.m, this.ink, this.phase);

  final SceneJson m;
  final SceneInk ink;
  final double? phase;

  @override
  void paint(Canvas canvas, Size size) {
    final curve = [
      for (final p in m['curve'] as List? ?? const [])
        Offset(_num((p as List)[0]), _num(p[1])),
    ];
    if (curve.isEmpty) return;
    final span = _num(m['span'], 1);
    final volts = math.max(_num(m['volts'], 1), 0.001);
    final tau = _num(m['tau']);
    final left = ink.paragraph('${volts.toStringAsFixed(1)} V').width + 8;
    final top = ink.line;
    final bottom = size.height - 2 * ink.line - 8;
    final right = size.width - 6;
    Offset at(Offset p) => Offset(
      left + (right - left) * p.dx / span,
      bottom - (bottom - top) * p.dy / volts,
    );
    final axis = Paint()
      ..color = ink.palette.line
      ..strokeWidth = 1;
    canvas
      ..drawLine(Offset(left, top), Offset(left, bottom), axis)
      ..drawLine(Offset(left, bottom), Offset(right, bottom), axis);
    ink.label(
      canvas,
      '${volts.toStringAsFixed(1)} V',
      Offset(left - 4, top),
      anchor: const Offset(1, 0.5),
      color: ink.palette.muted,
    );
    ink.label(
      canvas,
      '0',
      Offset(left - 4, bottom),
      anchor: const Offset(1, 0.5),
      color: ink.palette.muted,
    );
    final shown = phase == null ? 1.0 : ((phase! / 4) % 1.2).clamp(0.0, 1.0);
    final path = Path();
    final upTo = (curve.length * shown).ceil().clamp(1, curve.length);
    for (final (i, p) in curve.take(upTo).indexed) {
      final o = at(p);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = ink.palette.accent
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
    final t1 = at(Offset(tau, volts * 0.632));
    final dash = Paint()
      ..color = ink.palette.warn
      ..strokeWidth = 1.5;
    canvas
      ..drawLine(Offset(t1.dx, bottom), t1, dash)
      ..drawLine(Offset(left, t1.dy), t1, dash)
      ..drawCircle(t1, 4, Paint()..color = ink.palette.warn);
    ink.label(
      canvas,
      'R x C: 63 %',
      t1 + const Offset(6, 4),
      color: ink.palette.warn,
      backed: true,
    );
    for (var k = 1; k <= 5; k++) {
      final x = at(Offset(tau * k, 0)).dx;
      ink.label(
        canvas,
        '${k}RC',
        Offset(x, bottom + 4),
        anchor: const Offset(0.5, 0),
        color: ink.palette.muted,
      );
    }
    ink.label(
      canvas,
      'RC = ${_readout(m, 'R x C')}',
      Offset(left, size.height - ink.line),
      strong: true,
    );
  }

  @override
  bool shouldRepaint(_CapacitorPainter old) =>
      old.m != m || old.phase != phase || old.ink.palette != ink.palette;
}

class _AdcPainter extends CustomPainter {
  _AdcPainter(this.m, this.ink);

  final SceneJson m;
  final SceneInk ink;

  @override
  void paint(Canvas canvas, Size size) {
    final range = [
      for (final v in m['range'] as List? ?? const [0, 5]) _num(v),
    ];
    final full = math.max(range.last, _num(m['volts'])) * 1.1;
    final volts = _num(m['volts']);
    final left = 8.0;
    final right = size.width - 8;
    double x(double v) => left + (right - left) * (v / full).clamp(0.0, 1.0);
    final barY = ink.line + 14;
    final bar = Paint()..color = ink.palette.raised;
    canvas.drawRRect(
      RRect.fromLTRBR(
        left,
        barY - 8,
        right,
        barY + 8,
        const Radius.circular(8),
      ),
      bar,
    );
    // The range the converter reads.
    canvas.drawRRect(
      RRect.fromLTRBR(
        x(range.first),
        barY - 8,
        x(range.last),
        barY + 8,
        const Radius.circular(8),
      ),
      Paint()..color = ink.palette.accentSoft,
    );
    ink.label(
      canvas,
      'Voltage on the pin',
      Offset(left, 0),
      color: ink.palette.muted,
    );
    ink.label(
      canvas,
      '${range.first.toStringAsFixed(2)} V',
      Offset(x(range.first), barY + 10),
      color: ink.palette.muted,
    );
    ink.label(
      canvas,
      '${range.last.toStringAsFixed(2)} V',
      Offset(x(range.last), barY + 10),
      anchor: const Offset(1, 0),
      color: ink.palette.muted,
    );
    final vx = x(volts);
    canvas.drawCircle(Offset(vx, barY), 9, Paint()..color = ink.palette.accent);
    ink.label(
      canvas,
      '${volts.toStringAsFixed(2)} V',
      Offset(vx, barY - 12),
      anchor: const Offset(0.5, 1),
      strong: true,
      backed: true,
    );
    // The reading, as a share of the count.
    final readY = barY + 2 * ink.line + 34;
    final top = _num(m['top'], 1023);
    final fraction = _num(m['fraction']);
    canvas.drawRRect(
      RRect.fromLTRBR(
        left,
        readY - 8,
        right,
        readY + 8,
        const Radius.circular(8),
      ),
      bar,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(
        left,
        readY - 8,
        left + (right - left) * fraction,
        readY + 8,
        const Radius.circular(8),
      ),
      Paint()..color = ink.palette.accent,
    );
    // Steps of the count.
    final tick = Paint()
      ..color = ink.palette.card
      ..strokeWidth = 1;
    for (var i = 1; i < 16; i++) {
      final tx = left + (right - left) * i / 16;
      canvas.drawLine(Offset(tx, readY - 8), Offset(tx, readY + 8), tick);
    }
    ink.label(
      canvas,
      'analogRead',
      Offset(left, readY - 10 - ink.line),
      color: ink.palette.muted,
    );
    ink.label(canvas, '0', Offset(left, readY + 10), color: ink.palette.muted);
    ink.label(
      canvas,
      '${top.round()}',
      Offset(right, readY + 10),
      anchor: const Offset(1, 0),
      color: ink.palette.muted,
    );
    ink.label(
      canvas,
      '${m['reading']}',
      Offset(left + (right - left) * fraction, readY - 12),
      anchor: const Offset(0.5, 1),
      strong: true,
      backed: true,
    );
    // The line from the voltage to its reading.
    canvas.drawLine(
      Offset(vx, barY + 9),
      Offset(left + (right - left) * fraction, readY - 8),
      Paint()
        ..color = ink.palette.muted
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_AdcPainter old) =>
      old.m != m || old.ink.palette != ink.palette;
}

class _BreadboardPainter extends CustomPainter {
  _BreadboardPainter(this.m, this.ink);

  final SceneJson m;
  final SceneInk ink;

  /// The rows from the top: two rails, a to e, the channel, f to j, and
  /// two rails. A space is a gap.
  static const rows = [
    'w',
    'x',
    ' ',
    'a',
    'b',
    'c',
    'd',
    'e',
    ' ',
    'f',
    'g',
    'h',
    'i',
    'j',
    ' ',
    'y',
    'z',
  ];
  static const top = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = _pitch(m, size.width);
    final cols = _num(m['columns'], 30).round();
    final x0 = (size.width - cols * pitch) / 2;
    final lit = {for (final h in m['lit'] as List? ?? const []) '$h'};
    final split = m['split'] == true;
    final splitAfter = _num(m['splitAfter'], 0).round();
    final board = Rect.fromLTWH(
      x0 - 4,
      top - 4,
      cols * pitch + 8,
      rows.length * pitch + 8,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(board, const Radius.circular(6)),
      Paint()..color = ink.palette.raised,
    );
    for (final (i, row) in rows.indexed) {
      if (row == ' ') continue;
      final y = top + i * pitch + pitch / 2;
      final rail = 'wxyz'.contains(row);
      if (rail) {
        final plus = row == 'x' || row == 'y';
        final stripe = Paint()
          ..color = plus ? SimColors.plus : SimColors.minus
          ..strokeWidth = 1.5;
        final sy = row == 'w' || row == 'y' ? y - pitch / 2 : y + pitch / 2;
        if (split) {
          canvas
            ..drawLine(
              Offset(x0, sy),
              Offset(x0 + splitAfter * pitch - 2, sy),
              stripe,
            )
            ..drawLine(
              Offset(x0 + splitAfter * pitch + 2, sy),
              Offset(x0 + cols * pitch, sy),
              stripe,
            );
        } else {
          canvas.drawLine(
            Offset(x0, sy),
            Offset(x0 + cols * pitch, sy),
            stripe,
          );
        }
      }
      for (var c = 1; c <= cols; c++) {
        final o = Offset(x0 + (c - 0.5) * pitch, y);
        final on = lit.contains('$row$c');
        canvas.drawRect(
          Rect.fromCenter(center: o, width: pitch * 0.45, height: pitch * 0.45),
          Paint()
            ..color = on
                ? ink.palette.accent
                : ink.palette.muted.withValues(alpha: 0.5),
        );
        if (on && '$row$c' == m['hole']) {
          canvas.drawCircle(
            o,
            pitch * 0.55,
            Paint()
              ..color = ink.palette.accent
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
        }
      }
    }
    final labelY = top + rows.length * pitch + 8;
    ink.label(
      canvas,
      'Tap a hole to light what it joins',
      Offset(x0, labelY),
      color: ink.palette.muted,
    );
    if (split) {
      ink.label(
        canvas,
        'rails split here',
        Offset(x0 + splitAfter * pitch, labelY + ink.line),
        anchor: const Offset(0.5, 0),
        color: ink.palette.warn,
      );
    }
  }

  @override
  bool shouldRepaint(_BreadboardPainter old) =>
      old.m != m || old.ink.palette != ink.palette;
}
