// The drawings of the scenes whose model names how it is drawn (`draw`):
// a resistor's bands, the meter's probes, a list of steps or do-nots, rows
// of blocks for memories, pages, slots and budgets, a curve over time or
// distance, and a tree. As with the other scenes, every word and number
// comes from the model.
part of 'scene_canvas.dart';

Color _tone(SceneInk ink, Object? tone) => switch (tone) {
  'warn' => ink.palette.warn,
  'bad' => ink.palette.bad,
  'muted' => ink.palette.muted,
  'info' => ink.palette.info,
  _ => ink.palette.accent,
};

void _dash(Canvas canvas, Offset a, Offset b, Paint paint) {
  final d = b - a;
  final length = d.distance;
  if (length == 0) return;
  final u = d / length;
  for (var t = 0.0; t < length; t += 8) {
    canvas.drawLine(a + u * t, a + u * math.min(t + 4, length), paint);
  }
}

// ------------------------------------------------------------------ bands

class _BandsPainter extends CustomPainter {
  _BandsPainter(this.m, this.ink);

  final SceneJson m;
  final SceneInk ink;

  static double measure(SceneInk ink) => 80 + 4 * ink.line;

  @override
  void paint(Canvas canvas, Size size) {
    final bands = _list(m['bands']);
    final cy = 2 * ink.line + 30;
    final bodyW = math.min(size.width * 0.7, 260.0);
    final left = (size.width - bodyW) / 2;
    final lead = Paint()
      ..color = ink.palette.muted
      ..strokeWidth = 3;
    canvas
      ..drawLine(Offset(8, cy), Offset(left, cy), lead)
      ..drawLine(Offset(left + bodyW, cy), Offset(size.width - 8, cy), lead);
    final body = RRect.fromRectXY(
      Rect.fromLTWH(left, cy - 22, bodyW, 44),
      18,
      18,
    );
    canvas
      ..drawRRect(body, Paint()..color = PartColors.resistor)
      ..drawRRect(
        body,
        Paint()
          ..color = ink.palette.line
          ..style = PaintingStyle.stroke,
      );
    // The digit bands and the multiplier sit together from the left, and
    // the tolerance band stands apart on the right.
    final w = bodyW / 14;
    for (final (i, b) in bands.indexed) {
      final tol = b['role'] == 'tolerance';
      final x = tol ? left + bodyW - 2.6 * w : left + (1.6 + i * 1.7) * w;
      final r = Rect.fromLTWH(x, cy - 22, w, 44);
      canvas
        ..drawRect(r, Paint()..color = PartColors.hex(b['hex']))
        ..drawRect(
          r,
          Paint()
            ..color = ink.palette.line
            ..style = PaintingStyle.stroke,
        );
      // Names of neighbouring bands sit on two lines, so they never meet.
      ink.label(
        canvas,
        '${b['name']}',
        Offset(r.center.dx, cy - 26 - (i.isOdd && !tol ? ink.line : 0)),
        anchor: const Offset(0.5, 1),
        color: ink.palette.muted,
      );
      ink.label(
        canvas,
        '${b['means']}',
        Offset(r.center.dx, cy + 28),
        anchor: const Offset(0.5, 0),
        strong: true,
      );
    }
    ink.label(
      canvas,
      'reads ${_readout(m, 'Reads')}',
      Offset(size.width / 2, size.height - ink.line),
      anchor: const Offset(0.5, 0),
      strong: true,
      color: ink.palette.accent,
    );
  }

  @override
  bool shouldRepaint(_BandsPainter old) =>
      old.m != m || old.ink.palette != ink.palette;
}

// ------------------------------------------------------------------ meter

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.m, this.ink);

  final SceneJson m;
  final SceneInk ink;

  static double measure(SceneInk ink) => 112 + 3 * ink.line;

  @override
  void paint(Canvas canvas, Size size) {
    final measure = m['measure'];
    final power = m['power'] == true;
    final wire = Paint()
      ..color = power ? ink.wire : ink.palette.line
      ..strokeWidth = 2;
    final y = ink.line + 24;
    final x0 = 12.0, x1 = size.width - 12;
    final rx = x0 + (x1 - x0) * 0.28, rw = (x1 - x0) * 0.2;
    final gap = measure == 'amps';
    final ledX = x0 + (x1 - x0) * 0.72;
    // The loop: the supply, the resistor, the LED, back along the bottom.
    ink.label(
      canvas,
      power ? '5V' : '5V off',
      Offset(x0, y - 4),
      anchor: const Offset(0, 1),
      strong: true,
      color: power ? null : ink.palette.muted,
    );
    canvas.drawLine(Offset(x0, y), Offset(rx, y), wire);
    final lifted = measure == 'ohms';
    final rTop = lifted ? y - 14 : y;
    final resistor = Rect.fromLTWH(rx, rTop - 8, rw, 16);
    canvas
      ..drawRect(resistor, Paint()..color = PartColors.resistor)
      ..drawRect(
        resistor,
        Paint()
          ..color = ink.text
          ..style = PaintingStyle.stroke,
      );
    if (lifted) {
      // One leg out of its hole.
      canvas.drawLine(Offset(rx + rw, rTop), Offset(rx + rw + 10, rTop), wire);
    }
    final afterR = rx + rw + (gap ? 18 : 0);
    if (!lifted) {
      canvas.drawLine(Offset(rx + rw, y), Offset(afterR, y), wire);
    }
    if (gap) {
      canvas.drawLine(Offset(afterR + 18, y), Offset(ledX - 10, y), wire);
    } else if (!lifted) {
      canvas.drawLine(Offset(afterR, y), Offset(ledX - 10, y), wire);
    } else {
      canvas.drawLine(Offset(rx + rw + 24, y), Offset(ledX - 10, y), wire);
    }
    final glow = _num(m['led']);
    final light = SimColors.ledLight(m['color'] as String?);
    canvas.drawCircle(
      Offset(ledX, y),
      9,
      Paint()..color = light.withValues(alpha: 0.25 + 0.75 * glow),
    );
    canvas.drawLine(Offset(ledX + 10, y), Offset(x1, y), wire);
    canvas.drawLine(Offset(x1, y), Offset(x1, y + 40), wire);
    canvas.drawLine(Offset(x1, y + 40), Offset(x0, y + 40), wire);
    ink.label(canvas, 'GND', Offset(x0, y + 44), color: ink.palette.muted);
    // The meter, with its probes on the two points it reads.
    final box = Rect.fromLTWH(
      size.width / 2 - 70,
      y + 60,
      140,
      ink.line * 2 + 20,
    );
    canvas.drawRRect(
      RRect.fromRectXY(box, 8, 8),
      Paint()..color = ink.palette.accentSoft,
    );
    ink.label(
      canvas,
      '${m['reading']}',
      Offset(box.center.dx, box.top + 6),
      anchor: const Offset(0.5, 0),
      strong: true,
      color: ink.palette.onAccentSoft,
      maxWidth: box.width - 8,
    );
    ink.label(
      canvas,
      '${m['dial']}, red in ${m['socket']}',
      Offset(box.center.dx, box.bottom - 4),
      anchor: const Offset(0.5, 1),
      color: ink.palette.onAccentSoft,
      maxWidth: box.width - 8,
    );
    final (red, black) = switch (measure) {
      'amps' => (Offset(rx + rw + 18, y), Offset(afterR + 18, y)),
      'ohms' => (Offset(rx, rTop), Offset(rx + rw + 10, rTop)),
      _ => (Offset(rx, y), Offset(rx + rw, y)),
    };
    for (final (at, colour, from) in [
      (red, SimColors.plus, box.topLeft + const Offset(30, 0)),
      (black, SimColors.minus, box.topRight - const Offset(30, 0)),
    ]) {
      canvas
        ..drawLine(
          from,
          at,
          Paint()
            ..color = colour
            ..strokeWidth = 2.4,
        )
        ..drawCircle(at, 4, Paint()..color = colour);
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.m != m || old.ink.palette != ink.palette;
}

// ------------------------------------------------------------------ lists

class _ListPainter extends CustomPainter {
  _ListPainter(this.m, this.ink);

  final SceneJson m;
  final SceneInk ink;

  static const _mark = 26.0;

  static List<TextPainter> _texts(SceneJson m, double width, SceneInk ink) => [
    for (final it in _list(m['items']))
      ink.paragraph(
        '${it['text']}${it['note'] == null ? '' : '  (${it['note']})'}',
        maxWidth: math.max(40, width - _mark - 12),
        strong: it['mark'] == 'now',
      ),
  ];

  static double measure(SceneJson m, double width, SceneInk ink) => _texts(
    m,
    width,
    ink,
  ).fold(8.0, (h, p) => h + math.max(p.height, _mark) + 8);

  @override
  void paint(Canvas canvas, Size size) {
    final items = _list(m['items']);
    final texts = _texts(m, size.width, ink);
    var y = 4.0;
    for (final (i, it) in items.indexed) {
      final p = texts[i];
      final h = math.max(p.height, _mark);
      final c = Offset(_mark / 2 + 2, y + h / 2);
      final mark = it['mark'];
      switch (mark) {
        case 'no':
          canvas
            ..drawCircle(c, _mark / 2, Paint()..color = ink.palette.badSoft)
            ..drawCircle(
              c,
              _mark / 2 - 1,
              Paint()
                ..color = ink.palette.bad
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2,
            )
            ..drawLine(
              c + const Offset(-7, -7),
              c + const Offset(7, 7),
              Paint()
                ..color = ink.palette.bad
                ..strokeWidth = 2.4,
            );
        default:
          final now = mark == 'now';
          final done = mark == 'done';
          canvas.drawCircle(
            c,
            _mark / 2,
            Paint()
              ..color = now
                  ? ink.palette.accent
                  : done
                  ? ink.palette.accentSoft
                  : ink.palette.raised,
          );
          canvas.drawCircle(
            c,
            _mark / 2 - 1,
            Paint()
              ..color = now ? ink.palette.accent : ink.palette.line
              ..style = PaintingStyle.stroke,
          );
          ink.label(
            canvas,
            '${i + 1}',
            c,
            anchor: const Offset(0.5, 0.5),
            strong: true,
            color: now
                ? ink.palette.onAccent
                : done
                ? ink.palette.onAccentSoft
                : ink.palette.muted,
          );
      }
      p.paint(canvas, Offset(_mark + 12, y + (h - p.height) / 2));
      y += h + 8;
    }
  }

  @override
  bool shouldRepaint(_ListPainter old) =>
      old.m != m || old.ink.palette != ink.palette;
}

// ----------------------------------------------------------------- blocks

/// Rows of blocks: each row a bar of segments by amount, its name and size
/// above, a key of its segments and a note below.
class _BlocksPainter extends CustomPainter {
  _BlocksPainter(this.m, this.ink);

  final SceneJson m;
  final SceneInk ink;

  static const _bar = 22.0;

  /// The key under a row: one entry per segment, wrapped to the width.
  static List<(Offset, TextPainter, SceneJson)> _key(
    SceneJson row,
    double width,
    SceneInk ink,
  ) {
    final out = <(Offset, TextPainter, SceneJson)>[];
    var x = 0.0, y = 0.0;
    for (final s in _list(row['segments'])) {
      final text =
          '${s['label']}${'${s['text'] ?? ''}'.isEmpty ? '' : ' ${s['text']}'}';
      final p = ink.paragraph(text, maxWidth: math.max(40, width - 18));
      if (x > 0 && x + 18 + p.width > width) {
        x = 0;
        y += p.height + 4;
      }
      out.add((Offset(x, y), p, s));
      x += 18 + p.width + 12;
    }
    return out;
  }

  static double _rowHeight(SceneJson row, double width, SceneInk ink) {
    final key = _key(row, width, ink);
    final keyH = key.isEmpty ? 0.0 : key.last.$1.dy + key.last.$2.height + 4;
    final note = row['note'] == null
        ? 0.0
        : ink.paragraph('${row['note']}', maxWidth: width).height + 2;
    final above = row['limit'] != null || row['marker'] != null ? ink.line : 0;
    return ink.line + 4 + above + _bar + 6 + keyH + note + 10;
  }

  static double measure(SceneJson m, double width, SceneInk ink) {
    var h = 4.0;
    for (final r in _list(m['rows'])) {
      h += _rowHeight(r, width, ink);
    }
    if (m['caption'] case final String c) {
      h += ink.paragraph(c, maxWidth: width, strong: true).height + 8;
    }
    return h;
  }

  @override
  void paint(Canvas canvas, Size size) {
    var y = 4.0;
    for (final row in _list(m['rows'])) {
      final top = y;
      ink.label(canvas, '${row['name']}', Offset(0, y), strong: true);
      ink.label(
        canvas,
        '${row['text'] ?? ''}',
        Offset(size.width, y),
        anchor: const Offset(1, 0),
        color: ink.palette.muted,
      );
      y += ink.line + 4;
      final limit = row['limit'] as num?;
      final marker = (row['marker'] as Map?)?.cast<String, Object?>();
      if (limit != null || marker != null) y += ink.line;
      final full = size.width * _num(row['width'], 1).clamp(0.05, 1.0);
      final amount = math.max(_num(row['amount'], 1), 1e-9);
      final bar = Rect.fromLTWH(0, y, full, _bar);
      final empty = _list(row['segments']).isEmpty;
      if (!empty) canvas.drawRect(bar, Paint()..color = ink.palette.raised);
      var x = 0.0;
      for (final s in _list(row['segments'])) {
        final w = full * _num(s['amount']) / amount;
        final r = Rect.fromLTWH(x, y, math.max(0, w), _bar);
        canvas
          ..drawRect(
            r,
            Paint()..color = _tone(ink, s['tone']).withValues(alpha: 0.75),
          )
          ..drawRect(
            r,
            Paint()
              ..color = ink.palette.card
              ..style = PaintingStyle.stroke,
          );
        x += w;
      }
      if (empty) {
        // Nothing there: a dashed outline the width of the row.
        final outline = Paint()
          ..color = ink.palette.line
          ..strokeWidth = 1;
        final r = Rect.fromLTWH(0, y, size.width, _bar);
        _dash(canvas, r.topLeft, r.topRight, outline);
        _dash(canvas, r.bottomLeft, r.bottomRight, outline);
      } else {
        canvas.drawRect(
          bar,
          Paint()
            ..color = ink.palette.line
            ..style = PaintingStyle.stroke,
        );
      }
      final line = Paint()
        ..color = ink.palette.text
        ..strokeWidth = 2;
      if (limit != null) {
        final lx = full * limit / amount;
        _dash(canvas, Offset(lx, y - 4), Offset(lx, y + _bar + 4), line);
        ink.label(
          canvas,
          '${row['limitLabel'] ?? ''}',
          Offset(lx, y - 4),
          anchor: Offset(lx > size.width / 2 ? 1 : 0, 1),
          color: ink.palette.text,
        );
      }
      if (marker != null) {
        final mx = full * (_num(marker['at']) / amount).clamp(0.0, 1.0);
        canvas.drawPath(
          Path()
            ..moveTo(mx, y + 2)
            ..lineTo(mx - 6, y - 8)
            ..lineTo(mx + 6, y - 8)
            ..close(),
          Paint()..color = ink.palette.text,
        );
        ink.label(
          canvas,
          '${marker['label']}',
          Offset(mx, y - 8),
          anchor: Offset(
            mx > size.width * 0.75 ? 1 : (mx < size.width * 0.25 ? 0 : 0.5),
            1,
          ),
          strong: true,
        );
      }
      y += _bar + 6;
      final key = _key(row, size.width, ink);
      for (final (at, p, s) in key) {
        final o = Offset(at.dx, y + at.dy);
        canvas.drawRect(
          Rect.fromLTWH(o.dx, o.dy + p.height / 2 - 6, 12, 12),
          Paint()..color = _tone(ink, s['tone']).withValues(alpha: 0.75),
        );
        p.paint(canvas, o + const Offset(18, 0));
      }
      if (key.isNotEmpty) y += key.last.$1.dy + key.last.$2.height + 4;
      if (row['note'] case final String note) {
        final p = ink.paragraph(
          note,
          color: ink.palette.muted,
          maxWidth: size.width,
        );
        p.paint(canvas, Offset(0, y));
        y += p.height + 2;
      }
      y = top + _rowHeight(row, size.width, ink);
    }
    if (m['caption'] case final String c) {
      final p = ink.paragraph(
        c,
        maxWidth: size.width,
        strong: true,
        color: ink.palette.accent,
      );
      p.paint(canvas, Offset(0, y + 4));
    }
  }

  @override
  bool shouldRepaint(_BlocksPainter old) =>
      old.m != m || old.ink.palette != ink.palette;
}

// ------------------------------------------------------------------ curve

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.m, this.ink, this.phase);

  final SceneJson m;
  final SceneInk ink;
  final double? phase;

  static double measure(SceneInk ink) => 150 + 3 * ink.line;

  String _n(num v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

  @override
  void paint(Canvas canvas, Size size) {
    final xa = (m['x'] as Map).cast<String, Object?>();
    final ya = (m['y'] as Map).cast<String, Object?>();
    final log = xa['log'] == true;
    final x0v = _num(xa['from']), x1v = _num(xa['to'], 1);
    final y0v = _num(ya['from']), y1v = _num(ya['to'], 1);
    final yUnit = '${ya['unit'] ?? ''}';
    final xUnit = '${xa['unit'] ?? ''}';
    final topLabel = '${_n(y1v)} $yUnit'.trim();
    final bottomLabel = '${_n(y0v)} $yUnit'.trim();
    final left =
        math.max(
          ink.paragraph(topLabel).width,
          ink.paragraph(bottomLabel).width,
        ) +
        8;
    final top = ink.line / 2 + 2;
    final bottom = size.height - 2 * ink.line - 8;
    final right = size.width - 6;
    double fx(num v) {
      final t = log
          ? (math.log(v / x0v) / math.log(x1v / x0v))
          : (v - x0v) / (x1v - x0v);
      return left + (right - left) * t.clamp(0.0, 1.0);
    }

    double fy(num v) =>
        bottom - (bottom - top) * ((v - y0v) / (y1v - y0v)).clamp(0.0, 1.0);
    final axis = Paint()
      ..color = ink.palette.line
      ..strokeWidth = 1;
    canvas
      ..drawLine(Offset(left, top), Offset(left, bottom), axis)
      ..drawLine(Offset(left, bottom), Offset(right, bottom), axis);
    ink.label(
      canvas,
      topLabel,
      Offset(left - 4, top),
      anchor: const Offset(1, 0.5),
      color: ink.palette.muted,
    );
    ink.label(
      canvas,
      bottomLabel,
      Offset(left - 4, bottom),
      anchor: const Offset(1, 0.5),
      color: ink.palette.muted,
    );
    ink.label(
      canvas,
      '${_n(x0v)} $xUnit'.trim(),
      Offset(left, bottom + 4),
      color: ink.palette.muted,
    );
    ink.label(
      canvas,
      '${_n(x1v)} $xUnit'.trim(),
      Offset(right, bottom + 4),
      anchor: const Offset(1, 0),
      color: ink.palette.muted,
    );
    for (final h in _list(m['hlines'])) {
      final hy = fy(_num(h['y']));
      final c = _tone(ink, h['tone']);
      _dash(
        canvas,
        Offset(left, hy),
        Offset(right, hy),
        Paint()
          ..color = c
          ..strokeWidth = 1.2,
      );
      ink.label(
        canvas,
        '${h['label']}',
        Offset(right, hy - 2),
        anchor: const Offset(1, 1),
        color: c,
        backed: true,
      );
    }
    final shown = phase == null ? 1.0 : ((phase! / 4) % 1.25).clamp(0.0, 1.0);
    final cut = x0v + (x1v - x0v) * shown;
    for (final s in _list(m['series'])) {
      final pts = [
        for (final p in s['points'] as List? ?? const [])
          (_num((p as List)[0]), _num(p[1])),
      ];
      if (pts.isEmpty) continue;
      final path = Path()..moveTo(fx(pts.first.$1), fy(pts.first.$2));
      final step = s['step'] == true;
      for (var i = 1; i < pts.length; i++) {
        final (x, yv) = pts[i];
        if (!log && x > cut) break;
        if (step) path.lineTo(fx(x), fy(pts[i - 1].$2));
        path.lineTo(fx(x), fy(yv));
      }
      if (step) {
        final end = log ? x1v : math.min(cut, x1v);
        path.lineTo(fx(end), fy(pts.last.$2));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = ink.palette.accent
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke,
      );
    }
    if ((m['marker'] as Map?)?.cast<String, Object?>() case final mk?) {
      final o = Offset(fx(_num(mk['x'])), fy(_num(mk['y'])));
      canvas.drawCircle(o, 5, Paint()..color = ink.palette.text);
      // Above the point and to its left, clear of the lines' labels on
      // the right.
      ink.label(
        canvas,
        '${mk['label']}',
        o + const Offset(-8, -8),
        anchor: const Offset(1, 1),
        strong: true,
        backed: true,
      );
    }
    if (phase != null && !log) {
      final cx = fx(cut);
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, bottom),
        Paint()..color = ink.palette.muted,
      );
    }
    if (_list(m['series']).firstOrNull?['name'] case final String name) {
      ink.label(
        canvas,
        name,
        Offset(left, size.height - ink.line),
        strong: true,
      );
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.m != m || old.phase != phase || old.ink.palette != ink.palette;
}

// ------------------------------------------------------------------- tree

class _TreePainter extends CustomPainter {
  _TreePainter(this.m, this.ink);

  final SceneJson m;
  final SceneInk ink;

  static const _indent = 22.0;

  static String _text(SceneJson n) {
    final props = [for (final p in n['props'] as List? ?? const []) '$p'];
    return [
      '${n['label']}',
      if (props.isNotEmpty) props.join(', '),
      if (n['value'] case final v?) '"$v"',
    ].join('  ');
  }

  static List<TextPainter> _texts(SceneJson m, double width, SceneInk ink) => [
    for (final n in _list(m['nodes']))
      ink.paragraph(
        _text(n),
        strong: _num(n['depth']) == 0,
        maxWidth: math.max(40, width - _indent * (_num(n['depth']) + 1) - 12),
      ),
  ];

  static double measure(SceneJson m, double width, SceneInk ink) =>
      _texts(m, width, ink).fold(8.0, (h, p) => h + p.height + 12);

  @override
  void paint(Canvas canvas, Size size) {
    final nodes = _list(m['nodes']);
    final texts = _texts(m, size.width, ink);
    final line = Paint()
      ..color = ink.palette.line
      ..strokeWidth = 1.5;
    var y = 4.0;
    final lastAt = <int, double>{};
    for (final (i, n) in nodes.indexed) {
      final depth = _num(n['depth']).round();
      final p = texts[i];
      final x = depth * _indent;
      final mid = y + p.height / 2 + 4;
      if (depth > 0) {
        final px = (depth - 1) * _indent + 6;
        canvas
          ..drawLine(Offset(px, lastAt[depth - 1] ?? y), Offset(px, mid), line)
          ..drawLine(Offset(px, mid), Offset(x + 4, mid), line);
      }
      final box = Rect.fromLTWH(x + 4, y, p.width + 12, p.height + 8);
      canvas.drawRRect(
        RRect.fromRectXY(box, 6, 6),
        Paint()
          ..color = switch (n['kind']) {
            'device' => ink.palette.accentSoft,
            'service' => ink.palette.raised,
            _ => ink.palette.card,
          },
      );
      p.paint(canvas, Offset(x + 10, y + 4));
      lastAt[depth] = mid;
      y += p.height + 12;
    }
  }

  @override
  bool shouldRepaint(_TreePainter old) =>
      old.m != m || old.ink.palette != ink.palette;
}
