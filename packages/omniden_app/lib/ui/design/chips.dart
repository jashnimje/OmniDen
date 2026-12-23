import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'buttons.dart';
import 'card.dart' show omniMarginOf;
import 'icons.dart';
import 'list_row.dart';
import 'tokens.dart';
import 'why_not.dart';

/// A fully rounded chip, 40 dp high with a 14 label. Selected is the soft
/// accent with a check, the one selected style of the app: the full accent
/// is kept for the main action and an on state. [count] follows the label
/// ("All 6"), [dot] leads it (the amber dot of "Needs you"), and the hit
/// area is 48 dp high whatever the chip's size.
class OmniFilterChip extends StatelessWidget {
  const OmniFilterChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.count,
    this.dot,
    this.icon,
    this.status = false,
    this.why,
  });

  final String label;
  final VoidCallback? onTap;

  /// Why the chip does nothing here, when [onTap] is null: its tooltip,
  /// its spoken hint and what a tap on it says. It shows greyed.
  final String? why;
  final bool selected;
  final int? count;
  final StatusKind? dot;
  final IconData? icon;

  /// A status chip under Home's title ([OmniStatusChip]): 32 dp high, as
  /// the mock-up draws it, with the same 48 dp hit area.
  final bool status;

  /// The chip's visual height. The hit area stays 48.
  static const _height = 40.0;

  /// A status chip's visual height.
  static const statusHeight = 32.0;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final greyed = onTap == null ? why : null;
    final fg = selected
        ? palette.onAccentSoft
        : greyed != null
        ? palette.muted
        : palette.text;
    final text = count == null ? label : '$label $count';
    final radius = BorderRadius.circular(OmniRadii.chip);
    return OmniWhyNot(
      why: greyed,
      child: _chip(context, palette, fg, text, radius),
    );
  }

  Widget _chip(
    BuildContext context,
    OmniPalette palette,
    Color fg,
    String text,
    BorderRadius radius,
  ) {
    return Semantics(
      button: true,
      selected: selected,
      label: text,
      excludeSemantics: true,
      onTap: onTap,
      child: OmniTapTarget(
        onTap: onTap,
        child: AnimatedContainer(
          duration: OmniMotion.of(context, OmniMotion.state),
          constraints: BoxConstraints(
            minHeight: status ? statusHeight : _height,
          ),
          decoration: BoxDecoration(
            // Unselected, the chip has only its edge, on whatever surface
            // it sits on.
            color: selected ? palette.accentSoft : Colors.transparent,
            borderRadius: radius,
            border: Border.all(
              color: selected ? palette.accentSoft : palette.outline,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: status ? OmniSpace.md : OmniSpace.lg,
                  vertical: status ? OmniSpace.xs : OmniSpace.sm,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected) ...[
                      Icon(
                        OmniIcons.check,
                        size: OmniIconSize.control,
                        color: fg,
                      ),
                      const SizedBox(width: OmniGap.text),
                    ],
                    if (dot != null) ...[
                      ExcludeSemantics(child: StatusDot(dot!)),
                      const SizedBox(width: OmniGap.inline),
                    ],
                    if (icon != null) ...[
                      Icon(icon, size: OmniIconSize.control, color: fg),
                      const SizedBox(width: OmniGap.inline),
                    ],
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniText.label.tabular.copyWith(
                          color: fg,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A status chip on Home ("You are home", "Streambox playing", "Hall bulb
/// offline"): a chip that is never selected and opens what it names.
class OmniStatusChip extends StatelessWidget {
  const OmniStatusChip({
    super.key,
    required this.label,
    this.onTap,
    this.dot,
    this.icon,
  });

  final String label;
  final VoidCallback? onTap;
  final StatusKind? dot;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => OmniFilterChip(
    label: label,
    onTap: onTap,
    dot: dot,
    icon: icon,
    status: true,
  );
}

/// One choice of an [OmniSegmented].
class OmniSegment<T> {
  const OmniSegment(this.value, this.label, {this.count, this.key, this.why});

  final T value;
  final String label;

  /// The key of the segment's widget, so a test can tap it.
  final Key? key;

  /// Shown after the label ("Problems 1").
  final int? count;

  /// Why this segment cannot be picked here: it shows greyed, with the
  /// reason as its tooltip and spoken hint, and a tap says it.
  final String? why;
}

/// The segmented control of Devices, the TV page and Developer: equal
/// pill segments in a pill track, the selected one in the soft accent.
/// Each segment is 48 dp high and wraps its label to two lines at large
/// text sizes.
class OmniSegmented<T> extends StatelessWidget {
  const OmniSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<OmniSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    margin: omniMarginOf(context, this, null),
    padding: const EdgeInsets.symmetric(horizontal: OmniSpace.xs),
    // No fill: the outline edge alone says it is a control.
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(OmniRadii.segmented),
      border: Border.all(color: OmniPalette.of(context).outline),
    ),
    child: Row(
      children: [
        for (final s in segments)
          Expanded(child: _segment(context, s, s.value == selected)),
      ],
    ),
  );

  Widget _segment(BuildContext context, OmniSegment<T> s, bool on) {
    final text = s.count == null ? s.label : '${s.label} ${s.count}';
    final radius = BorderRadius.circular(OmniRadii.segment);
    final palette = OmniPalette.of(context);
    final why = s.why;
    void tap() =>
        why == null ? onChanged(s.value) : explainWhyNot(context, why);
    final segment = Semantics(
      key: s.key,
      button: true,
      selected: on,
      inMutuallyExclusiveGroup: true,
      label: text,
      hint: why,
      excludeSemantics: true,
      onTap: tap,
      // The whole 48 dp height takes the tap. The selected pill is drawn
      // 4 dp in from the track's edge, inside it.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: OmniTarget.min),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: OmniSpace.xs),
            child: AnimatedContainer(
              duration: OmniMotion.of(context, OmniMotion.state),
              constraints: const BoxConstraints(
                minHeight: OmniTarget.min - 2 * OmniSpace.xs,
              ),
              decoration: BoxDecoration(
                color: on ? palette.accentSoft : Colors.transparent,
                borderRadius: radius,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: radius,
                  onTap: tap,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpace.sm,
                        vertical: OmniSpace.xs,
                      ),
                      // Two lines at large text sizes rather than a cut
                      // count.
                      child: Text(
                        text,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: OmniText.label.tabular.copyWith(
                          color: on
                              ? palette.onAccentSoft
                              : why != null
                              ? palette.muted
                              : palette.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return why == null ? segment : Tooltip(message: why, child: segment);
  }
}

/// How an [OmniChipRow] lays out chips that do not fit one line.
enum OmniChipRowMode {
  /// Filters: one line that scrolls edge to edge, with the page margin as
  /// its first and last inset, so a chip is never cut by the margin.
  scrolls,

  /// Choices that must all show (days, units): lines of nearly equal
  /// length, so no chip is left alone on the last one.
  wraps,
}

/// A run of chips, [OmniGap.inline] apart.
class OmniChipRow extends StatelessWidget {
  const OmniChipRow({
    super.key,
    required this.children,
    this.mode = OmniChipRowMode.scrolls,
  });

  const OmniChipRow.wraps({super.key, required this.children})
    : mode = OmniChipRowMode.wraps;

  final List<Widget> children;
  final OmniChipRowMode mode;

  @override
  Widget build(BuildContext context) {
    if (mode == OmniChipRowMode.wraps) {
      return _BalancedWrap(spacing: OmniGap.inline, children: children);
    }
    final margin = OmniInset.page(context);
    // Runs into the page margin on both sides, so the row reaches the
    // screen edge while its first chip lines up with the content.
    return LayoutBuilder(
      builder: (context, box) => OverflowBox(
        maxWidth: box.maxWidth + 2 * margin,
        minWidth: box.maxWidth + 2 * margin,
        fit: OverflowBoxFit.deferToChild,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, c) in children.indexed) ...[
                if (i > 0) const SizedBox(width: OmniGap.inline),
                c,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Chips in as few lines as fit, with the same number on each line where
/// it can: seven days read as one line of seven, or four over three.
class _BalancedWrap extends MultiChildRenderObjectWidget {
  const _BalancedWrap({required this.spacing, required super.children});

  final double spacing;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBalancedWrap(spacing);

  @override
  void updateRenderObject(BuildContext context, _RenderBalancedWrap r) =>
      r.spacing = spacing;
}

class _WrapData extends ContainerBoxParentData<RenderBox> {}

class _RenderBalancedWrap extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _WrapData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _WrapData> {
  _RenderBalancedWrap(this._spacing);

  double _spacing;
  set spacing(double v) {
    if (v == _spacing) return;
    _spacing = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WrapData) child.parentData = _WrapData();
  }

  List<RenderBox> get _children {
    final out = <RenderBox>[];
    var c = firstChild;
    while (c != null) {
      out.add(c);
      c = childAfter(c);
    }
    return out;
  }

  /// Lines of at most [perLine] chips that fit [width].
  List<List<int>> _lines(List<Size> sizes, double width, int perLine) {
    final lines = <List<int>>[<int>[]];
    var used = 0.0;
    for (var i = 0; i < sizes.length; i++) {
      final line = lines.last;
      final add = sizes[i].width + (line.isEmpty ? 0 : _spacing);
      if (line.isNotEmpty && (used + add > width || line.length >= perLine)) {
        lines.add([i]);
        used = sizes[i].width;
      } else {
        line.add(i);
        used += add;
      }
    }
    return lines;
  }

  /// [count] lines whose chip counts differ by one at most, the longer
  /// lines first, or null when one of them does not fit [width].
  List<List<int>>? _even(List<Size> sizes, double width, int count) {
    final base = sizes.length ~/ count;
    final extra = sizes.length % count;
    final lines = <List<int>>[];
    var i = 0;
    for (var l = 0; l < count; l++) {
      final n = base + (l < extra ? 1 : 0);
      final line = [for (var k = 0; k < n; k++) i + k];
      i += n;
      final used =
          line.fold(0.0, (w, j) => w + sizes[j].width) +
          _spacing * (n - 1).clamp(0, n);
      if (used > width) return null;
      lines.add(line);
    }
    return lines;
  }

  @override
  void performLayout() {
    final kids = _children;
    final width = constraints.maxWidth;
    final sizes = [
      for (final c in kids)
        (c..layout(BoxConstraints(maxWidth: width), parentUsesSize: true)).size,
    ];
    if (kids.isEmpty) {
      size = constraints.constrain(Size.zero);
      return;
    }
    // As few lines as the plain wrap needs, then as even a count on each
    // as fits: seven in three lines are three, two and two.
    final fewest = _lines(sizes, width, kids.length).length;
    var lines = _even(sizes, width, fewest);
    if (lines == null || lines.length > fewest) {
      lines = _lines(sizes, width, kids.length);
    }
    var y = 0.0;
    var widest = 0.0;
    for (final (n, line) in lines.indexed) {
      if (n > 0) y += _spacing;
      var x = 0.0;
      var tall = 0.0;
      for (final i in line) {
        if (i != line.first) x += _spacing;
        (kids[i].parentData! as _WrapData).offset = Offset(x, y);
        x += sizes[i].width;
        if (sizes[i].height > tall) tall = sizes[i].height;
      }
      if (x > widest) widest = x;
      y += tall;
    }
    size = constraints.constrain(Size(widest, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
