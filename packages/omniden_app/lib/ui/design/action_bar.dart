import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'tokens.dart';

/// The commit row pinned at the bottom of a form, editor, step or sheet:
/// a [leading] text button (Back), a ghost [secondary] (Skip, Test run)
/// and the [primary] button (Save, Done, Add). [missing] says why the
/// primary is off, above the row. Every button in the bar takes one
/// height. When a label would not fit on one line beside the others, or
/// with large text, the buttons stack, the primary first, so no label
/// wraps or is cut.
class OmniActionBar extends StatelessWidget {
  const OmniActionBar({
    super.key,
    this.primary,
    this.secondary,
    this.leading,
    this.missing,
  });

  final Widget? primary;
  final Widget? secondary;
  final Widget? leading;
  final String? missing;

  /// Above this text scale the buttons stack instead of sharing a row.
  static const stackAbove = 1.3;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final buttons = _BarButtons(
      stack: scale > stackAbove,
      hasLeading: leading != null,
      children: [?leading, ?secondary, ?primary],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (missing != null)
          Padding(
            padding: const EdgeInsets.only(bottom: OmniGap.inline),
            child: Semantics(
              liveRegion: true,
              child: Text(
                missing!,
                key: const ValueKey('action-bar-missing'),
                textAlign: TextAlign.center,
                style: OmniText.captionOf(context),
              ),
            ),
          ),
        buttons,
      ],
    );
  }
}

/// Lays the bar's buttons out in one row, the leading one at its own width
/// and the others sharing the rest, or stacked full width with the last
/// child (the primary) on top. Every button gets the height of the
/// tallest, so a text button sits as tall as the pills beside it.
class _BarButtons extends MultiChildRenderObjectWidget {
  const _BarButtons({
    required this.stack,
    required this.hasLeading,
    required super.children,
  });

  final bool stack;
  final bool hasLeading;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBarButtons(stack, hasLeading);

  @override
  void updateRenderObject(BuildContext context, _RenderBarButtons render) {
    render
      ..stack = stack
      ..hasLeading = hasLeading;
  }
}

class _BarData extends ContainerBoxParentData<RenderBox> {}

class _RenderBarButtons extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BarData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BarData> {
  _RenderBarButtons(this._stack, this._hasLeading);

  bool _stack;
  set stack(bool value) {
    if (value == _stack) return;
    _stack = value;
    markNeedsLayout();
  }

  bool _hasLeading;
  set hasLeading(bool value) {
    if (value == _hasLeading) return;
    _hasLeading = value;
    markNeedsLayout();
  }

  static const _gap = OmniGap.inline;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _BarData) child.parentData = _BarData();
  }

  List<RenderBox> get _kids => getChildrenAsList();

  /// The width each child gets in a row of [width], or null when a label
  /// would have to wrap there.
  List<double>? _rowWidths(double width) {
    final kids = _kids;
    if (kids.isEmpty) return const [];
    final lead = _hasLeading
        ? kids.first.getMaxIntrinsicWidth(double.infinity)
        : 0.0;
    final shared = _hasLeading ? kids.length - 1 : kids.length;
    final rest = width - lead - _gap * (kids.length - 1);
    final share = shared == 0 ? 0.0 : rest / shared;
    final widths = <double>[
      for (var i = 0; i < kids.length; i++)
        if (_hasLeading && i == 0) lead else share,
    ];
    for (final (i, kid) in kids.indexed) {
      if (_hasLeading && i == 0) continue;
      if (kid.getMaxIntrinsicWidth(double.infinity) > share + 0.5) return null;
    }
    if (rest < 0) return null;
    return widths;
  }

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final width = constraints.maxWidth;
    final kids = _kids;
    if (kids.isEmpty) return constraints.constrain(Size(width, 0));
    final row = _stack ? null : _rowWidths(width);
    final widths = row ?? [for (final _ in kids) width];
    Size measure(RenderBox kid, BoxConstraints c) =>
        dry ? kid.getDryLayout(c) : (kid..layout(c, parentUsesSize: true)).size;
    var tallest = 0.0;
    for (final (i, kid) in kids.indexed) {
      final c = BoxConstraints.tightFor(width: widths[i]);
      tallest = math.max(tallest, measure(kid, c).height);
    }
    if (!dry) {
      for (final (i, kid) in kids.indexed) {
        kid.layout(
          BoxConstraints.tightFor(width: widths[i], height: tallest),
          parentUsesSize: true,
        );
      }
    }
    if (row != null) {
      if (!dry) {
        var x = 0.0;
        for (final (i, kid) in kids.indexed) {
          (kid.parentData! as _BarData).offset = Offset(x, 0);
          x += widths[i] + _gap;
        }
      }
      return constraints.constrain(Size(width, tallest));
    }
    // Stacked: the primary (the last child) on top.
    if (!dry) {
      var y = 0.0;
      for (final kid in kids.reversed) {
        (kid.parentData! as _BarData).offset = Offset(0, y);
        y += tallest + _gap;
      }
    }
    final height = tallest * kids.length + _gap * (kids.length - 1);
    return constraints.constrain(Size(width, height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  @override
  double computeMinIntrinsicWidth(double height) {
    var w = 0.0;
    for (final kid in _kids) {
      w = math.max(w, kid.getMinIntrinsicWidth(height));
    }
    return w;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final kids = _kids;
    var w = _gap * math.max(0, kids.length - 1);
    for (final kid in kids) {
      w += kid.getMaxIntrinsicWidth(height);
    }
    return w;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _layout(BoxConstraints(maxWidth: width), dry: true).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
