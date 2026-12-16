import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The most the breadboard's and the schematic's own labels grow with the
/// system text size. Each label sits a hole pitch or two from the next,
/// so past this they would run into each other and off the drawing.
const simLabelMaxScale = 1.6;

/// The text size the drawings' labels follow: the system's, capped at
/// [simLabelMaxScale].
TextScaler simLabelScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: simLabelMaxScale);

/// The labels of one drawing: laid out at the [scaler]'s size and kept
/// inside [bounds], the drawing's own area. Keeps where each one went.
class SimLabels {
  SimLabels(this.scaler, this.bounds);

  final TextScaler scaler;
  final Rect bounds;

  /// Each label painted, with where it went, in drawing units.
  final drawn = <({String text, Rect at})>[];

  /// Paints [text] in [style] with its top left where [place] puts it for
  /// its laid out size, moved in only as far as [bounds] needs.
  void paint(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset Function(Size size) place, {
    TextAlign align = TextAlign.start,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
      textScaler: scaler,
    )..layout();
    final size = tp.size;
    final want = place(size);
    final at = Offset(
      want.dx.clamp(
        bounds.left,
        math.max(bounds.left, bounds.right - size.width),
      ),
      want.dy.clamp(
        bounds.top,
        math.max(bounds.top, bounds.bottom - size.height),
      ),
    );
    tp.paint(canvas, at);
    drawn.add((text: text, at: at & size));
    tp.dispose();
  }
}
