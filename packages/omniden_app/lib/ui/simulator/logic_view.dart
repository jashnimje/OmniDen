/// The logic view: chosen pins over the last stretch of simulated time,
/// high, low or floating, drawn from the pin changes the program makes.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../design/design.dart';
import 'sim_controller.dart';

class LogicView extends StatefulWidget {
  const LogicView({super.key, required this.controller});

  final SimController controller;

  @override
  State<LogicView> createState() => _LogicViewState();
}

class _LogicViewState extends State<LogicView> {
  static const windows = [
    (Duration(milliseconds: 1), '1 ms'),
    (Duration(milliseconds: 10), '10 ms'),
    (Duration(milliseconds: 100), '100 ms'),
    (Duration(seconds: 1), '1 s'),
    (Duration(seconds: 5), '5 s'),
  ];

  var _window = windows[3].$1;

  SimController get _c => widget.controller;

  void _toggle(int gpio) {
    final now = [..._c.watched];
    if (now.contains(gpio)) {
      now.remove(gpio);
    } else {
      now
        ..add(gpio)
        ..sort();
    }
    // The chips read the watched pins at build, and nothing above this
    // view rebuilds for the controller.
    setState(() => _c.watchPins(now));
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final board = _c.board;
    final used = _c.usedGpios;
    final serial = board.serialPins;
    final choices = {
      ...used,
      if (serial != null) ...[serial.$1, serial.$2],
    }.toList()..sort();
    final shown = _c.watched;
    return Column(
      key: const ValueKey('sim-logic'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Pick the pins to watch. Each line is high at the top, low at the '
          'bottom, and dashed while nothing drives it.',
          style: OmniText.captionOf(context),
        ),
        const SizedBox(height: OmniGap.inline),
        OmniChipRow.wraps(
          children: [
            for (final g in choices)
              OmniFilterChip(
                key: ValueKey('sim-logic-pin-$g'),
                label: board.labelOf(g),
                selected: shown.contains(g),
                onTap: () => _toggle(g),
              ),
          ],
        ),
        const SizedBox(height: OmniGap.inline),
        // Five spans: a chip row, as the segmented control holds four.
        OmniChipRow.wraps(
          children: [
            for (final (d, label) in windows)
              OmniFilterChip(
                key: ValueKey('sim-logic-window-$label'),
                label: label,
                selected: d == _window,
                onTap: () => setState(() => _window = d),
              ),
          ],
        ),
        const SizedBox(height: OmniGap.item),
        if (shown.isEmpty)
          Text('No pins picked.', style: OmniText.captionOf(context))
        else
          Container(
            decoration: OmniDepth.surface(
              color: palette.raised,
              radius: BorderRadius.circular(OmniRadii.field),
            ),
            padding: OmniInset.card,
            child: ListenableBuilder(
              listenable: _c,
              builder: (context, _) => Semantics(
                label:
                    'Logic view of ${shown.map(board.labelOf).join(', ')} '
                    'over the last ${_label(_window)}',
                child: CustomPaint(
                  size: Size(double.infinity, shown.length * 40.0 + 18),
                  painter: _LogicPainter(
                    pins: shown,
                    names: [for (final g in shown) board.labelOf(g)],
                    traces: _c.traces,
                    nowNs: _c.timeNs,
                    windowNs: _window.inMicroseconds * 1000,
                    line: palette.accent,
                    grid: palette.line,
                    text: OmniText.labelMedium.copyWith(color: palette.text),
                    muted: OmniText.labelMedium.copyWith(color: palette.muted),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static String _label(Duration d) => windows.firstWhere((w) => w.$1 == d).$2;
}

class _LogicPainter extends CustomPainter {
  _LogicPainter({
    required this.pins,
    required this.names,
    required this.traces,
    required this.nowNs,
    required this.windowNs,
    required this.line,
    required this.grid,
    required this.text,
    required this.muted,
  });

  final List<int> pins;
  final List<String> names;
  final Map<int, PinTrace> traces;
  final int nowNs;
  final int windowNs;
  final Color line;
  final Color grid;
  final TextStyle text;
  final TextStyle muted;

  static const _labelWidth = 44.0;

  @override
  void paint(Canvas canvas, Size size) {
    final start = max(0, nowNs - windowNs);
    final left = _labelWidth;
    final width = size.width - left;
    double xOf(int t) => left + (t - start) / windowNs * width;
    final paint = Paint()
      ..color = line
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final dashed = Paint()
      ..color = line.withValues(alpha: 0.6)
      ..strokeWidth = 1.5;
    for (final (row, g) in pins.indexed) {
      final top = row * 40.0 + 6;
      final hi = top + 4, lo = top + 30, mid = (hi + lo) / 2;
      _text(canvas, names[row], Offset(0, mid - 8), text);
      canvas.drawLine(
        Offset(left, lo),
        Offset(size.width, lo),
        Paint()..color = grid,
      );
      final trace = traces[g];
      if (trace == null || trace.times.isEmpty) continue;
      // The level when the window opens: the last change before it.
      var i = _lastBefore(trace.times, start);
      var level = i >= 0 ? trace.levels[i] : trace.levels.first;
      var x = left;
      double yOf(int l) => l == 1 ? hi : (l == 0 ? lo : mid);
      final path = Path()..moveTo(x, yOf(level));
      for (var k = max(i + 1, 0); k < trace.times.length; k++) {
        final t = trace.times[k];
        if (t > nowNs) break;
        final nx = xOf(t).clamp(left, size.width);
        _segment(path, canvas, dashed, x, nx, level, yOf);
        level = trace.levels[k];
        path.lineTo(nx, yOf(level));
        x = nx;
      }
      _segment(path, canvas, dashed, x, size.width, level, yOf);
      canvas.drawPath(path, paint);
    }
    final axis = pins.length * 40.0 + 6;
    _text(canvas, '-${_span(windowNs)}', Offset(left, axis), muted);
    _text(canvas, 'now', Offset(size.width - 22, axis), muted);
  }

  /// Carries the line from [x0] to [x1] at [level]; a floating stretch is
  /// dashed instead.
  void _segment(
    Path path,
    Canvas canvas,
    Paint dashed,
    double x0,
    double x1,
    int level,
    double Function(int) yOf,
  ) {
    final y = yOf(level);
    if (level >= 0) {
      path.lineTo(x1, y);
      return;
    }
    for (var x = x0; x < x1; x += 6) {
      canvas.drawLine(Offset(x, y), Offset(min(x + 3, x1), y), dashed);
    }
    path.moveTo(x1, y);
  }

  static int _lastBefore(List<int> times, int t) {
    var lo = 0, hi = times.length - 1, ans = -1;
    while (lo <= hi) {
      final m = (lo + hi) >> 1;
      if (times[m] <= t) {
        ans = m;
        lo = m + 1;
      } else {
        hi = m - 1;
      }
    }
    return ans;
  }

  static String _span(int ns) =>
      ns >= 1000000000 ? '${ns ~/ 1000000000} s' : '${ns ~/ 1000000} ms';

  void _text(Canvas canvas, String s, Offset at, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_LogicPainter old) => true;
}
