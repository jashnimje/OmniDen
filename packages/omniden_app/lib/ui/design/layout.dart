import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'action_bar.dart';
import 'banner.dart';
import 'buttons.dart';
import 'card.dart';
import 'chips.dart';
import 'disclosure.dart';
import 'fields.dart';
import 'headers.dart';
import 'list_row.dart';
import 'problem.dart';
import 'remote.dart';
import 'slider.dart';
import 'tile.dart';
import 'tokens.dart';
import 'tool_bar.dart';

/// Tells a component that the layout around it owns its outside space.
/// A template and an [OmniSection] wrap each block they place in one, so
/// a card, hero, disclosure or banner draws no margin of its own and the
/// layout puts the gap. A component a screen places by hand (inside its
/// own column) finds no mark for itself and keeps its old margin, until
/// that screen moves onto a template or a section.
class OmniPlaced extends InheritedWidget {
  const OmniPlaced({super.key, required this.placed, required super.child});

  /// The exact widget the layout placed.
  final Widget placed;

  /// Whether [widget] is the block a layout placed, so it carries no
  /// outside margin.
  static bool isPlaced(BuildContext context, Widget widget) {
    final mark = context.getInheritedWidgetOfExactType<OmniPlaced>();
    return mark != null && identical(mark.placed, widget);
  }

  @override
  bool updateShouldNotify(OmniPlaced old) => !identical(old.placed, placed);
}

/// What a block is, for the gap the layout puts beside it.
enum _Kind { header, section, hero, block, field, row, spacer, other }

_Kind _kindOf(Widget w) => switch (w) {
  OmniSectionHeader() => _Kind.header,
  OmniSection() || OmniBlock(role: OmniBlockRole.section) => _Kind.section,
  OmniHeroCard() ||
  OmniProblem() ||
  OmniBlock(role: OmniBlockRole.hero) => _Kind.hero,
  OmniBlock(role: OmniBlockRole.item) => _Kind.block,
  OmniCard() ||
  OmniDisclosure() ||
  OmniBanner() ||
  OmniListGroup() ||
  OmniSegmented() ||
  OmniChipRow() ||
  OmniButton() ||
  OmniActionBar() ||
  OmniLabelledSlider() ||
  OmniDPad() ||
  OmniRemoteKeyGrid() ||
  OmniToolBar() ||
  OmniTileGrid() ||
  OmniEmptyState() ||
  OmniErrorState() => _Kind.block,
  OmniTextField() ||
  OmniSendField() ||
  OmniSearchField() ||
  OmniFormRow() ||
  OmniBlock(role: OmniBlockRole.field) => _Kind.field,
  OmniListRow() || OmniSwitchRow() => _Kind.row,
  // A screen's own spacer or divider keeps the space it chose.
  SizedBox(child: null) || Divider() || Spacer() => _Kind.spacer,
  _ => _Kind.other,
};

/// The part a screen's own widget plays in an [OmniFlow], for a widget
/// the flow cannot see into (a tile grid, a run of scene buttons).
enum OmniBlockRole {
  /// The state at the top of a page: the section gap after it.
  hero,

  /// A card-like block: the item gap beside it.
  item,

  /// A group that opens with its own [OmniSectionHeader] (usually it
  /// builds an [OmniSection]): the section gap above it.
  section,

  /// A screen's own field (a room picker, a field with chips under it):
  /// the field gap beside another field.
  field,
}

/// A screen's own widget in an [OmniFlow], with the [role] it plays, so
/// the flow puts the gap that role takes beside it. The widget draws its
/// own components; one it wants free of the old hand-placed margin
/// returns it through an [OmniFlow] or an [OmniSection].
class OmniBlock extends StatelessWidget {
  const OmniBlock({super.key, required this.role, required this.child});

  const OmniBlock.hero({super.key, required this.child})
    : role = OmniBlockRole.hero;

  const OmniBlock.item({super.key, required this.child})
    : role = OmniBlockRole.item;

  const OmniBlock.section({super.key, required this.child})
    : role = OmniBlockRole.section;

  const OmniBlock.field({super.key, required this.child})
    : role = OmniBlockRole.field;

  final OmniBlockRole role;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// [blocks] laid out with the gap roles between them, each marked
/// [OmniPlaced]: [OmniGap.section] above a section header and after the
/// hero, [OmniGap.header] under a header, [OmniGap.item] beside a card,
/// banner, disclosure or group, and nothing between two rows of one
/// list. A block that draws nothing takes no gap, and a screen's own
/// spacer is left as it is. Returns one [OmniFlow], for a list's children.
List<Widget> omniFlow(BuildContext context, List<Widget> blocks) => [
  OmniFlow(children: blocks),
];

/// A column of blocks with the gap roles between them (see [omniFlow]).
class OmniFlow extends StatelessWidget {
  const OmniFlow({super.key, required this.children});

  final List<Widget> children;

  /// [blocks] with every run of disclosures gathered into one
  /// [OmniListGroup], so secondary blocks read as one set of rows.
  static List<Widget> _grouped(List<Widget> blocks) {
    final out = <Widget>[];
    var run = <Widget>[];
    void close() {
      if (run.isNotEmpty) out.add(OmniListGroup(children: run));
      run = [];
    }

    for (final w in blocks) {
      if (w is OmniDisclosure) {
        run.add(w);
      } else {
        close();
        out.add(w);
      }
    }
    close();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final slack = OmniSectionHeader.topSlack(context);
    return _FlowColumn(
      children: [
        for (final w in _grouped(children))
          _FlowSlot(
            kind: _kindOf(w),
            slack: switch (w) {
              OmniSectionHeader() => slack,
              OmniSection(title: _?) => slack,
              OmniBlock(role: OmniBlockRole.section) => slack,
              _ => 0,
            },
            // Each block stays its own node for a screen reader, as it was
            // as a list's child.
            child: _kindOf(w) == _Kind.spacer
                ? w
                : Semantics(
                    container: true,
                    child: OmniPlaced(placed: w, child: w),
                  ),
          ),
      ],
    );
  }
}

/// The gap between a block of kind [a] and the next one of kind [b],
/// whose header (when it is one) has [slack] above its words.
double _gap(_Kind a, _Kind b, double slack) {
  if (a == _Kind.spacer || b == _Kind.spacer) return 0;
  if (b == _Kind.header || b == _Kind.section) {
    // A header keeps a 48 dp row for its action, its words at the bottom,
    // so the room above them counts toward the section gap. A block the
    // layout cannot see into (a screen's own group around a card) still
    // carries the 12 below it that cards keep when placed by hand, so that
    // counts too, until the screen moves.
    final kept = a == _Kind.other ? OmniSpace.md : 0.0;
    return math.max(0, OmniGap.section - slack - kept);
  }
  if (a == _Kind.header) return OmniGap.header;
  if (a == _Kind.section || a == _Kind.hero) return OmniGap.section;
  if (a == _Kind.field && b == _Kind.field) return OmniGap.field;
  if (a == _Kind.field || b == _Kind.field) return OmniGap.item;
  if (a == _Kind.block || b == _Kind.block || b == _Kind.hero) {
    return OmniGap.item;
  }
  return 0;
}

class _FlowSlot extends ParentDataWidget<_FlowData> {
  const _FlowSlot({
    required this.kind,
    required this.slack,
    required super.child,
  });

  final _Kind kind;
  final double slack;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _FlowData;
    if (data.kind == kind && data.slack == slack) return;
    data
      ..kind = kind
      ..slack = slack;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _FlowColumn;
}

class _FlowData extends ContainerBoxParentData<RenderBox> {
  _Kind kind = _Kind.other;
  double slack = 0;
}

class _FlowColumn extends MultiChildRenderObjectWidget {
  const _FlowColumn({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFlow();
}

class _RenderFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FlowData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FlowData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FlowData) child.parentData = _FlowData();
  }

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final width = constraints.maxWidth;
    final inner = BoxConstraints(minWidth: width, maxWidth: width);
    var y = 0.0;
    _Kind? before;
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _FlowData;
      final size = dry
          ? child.getDryLayout(inner)
          : (child..layout(inner, parentUsesSize: true)).size;
      // A block that draws nothing takes no gap and leaves the one before
      // it to set the next gap.
      if (size.height > 0 || data.kind == _Kind.spacer) {
        if (before != null) y += _gap(before, data.kind, data.slack);
        if (!dry) data.offset = Offset(0, y);
        y += size.height;
        before = data.kind;
      } else if (!dry) {
        data.offset = Offset(0, y);
      }
      child = data.nextSibling;
    }
    return constraints.constrain(Size(width, y));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  @override
  double computeMinIntrinsicWidth(double height) {
    var w = 0.0;
    var child = firstChild;
    while (child != null) {
      w = math.max(w, child.getMinIntrinsicWidth(height));
      child = childAfter(child);
    }
    return w;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var w = 0.0;
    var child = firstChild;
    while (child != null) {
      w = math.max(w, child.getMaxIntrinsicWidth(height));
      child = childAfter(child);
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
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// A group of blocks under an optional header ([title], with an
/// [actionLabel] or a [count]), the only place section spacing is
/// decided: [OmniGap.header] under the header and the gap roles between
/// [children]. Placed in a template, it sits [OmniGap.section] below what
/// is above it.
class OmniSection extends StatelessWidget {
  const OmniSection({
    super.key,
    this.title,
    this.actionLabel,
    this.onAction,
    this.count,
    required this.children,
  });

  final String? title;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A muted count on the header's right ("3").
  final String? count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: omniFlow(context, [
      if (title != null)
        OmniSectionHeader(
          title!,
          actionLabel: actionLabel,
          onAction: onAction,
          trailingText: count,
        ),
      ...children,
    ]),
  );
}

/// How wide a page's content grows on a wide window.
enum OmniContentWidth {
  /// Lists, details, forms, settings and sheets: 640 on a medium window,
  /// 720 above.
  reading,

  /// Home and Make: 1040 on an expanded window, 1200 on a large one.
  dashboard,

  /// A full-screen tool, and a body that lays out its own panes.
  full;

  /// The cap for the window's width class, margins left out.
  double capOf(OmniWidth width) => switch (this) {
    reading => width.readingWidth,
    dashboard => width.dashboardWidth,
    full => double.infinity,
  };
}

/// A page column: the content no wider than [width] allows, margins
/// included, centred with the page background beside it. The page margin
/// of the width class goes inside, from the page's own padding.
class OmniPageWidth extends StatelessWidget {
  const OmniPageWidth({
    super.key,
    required this.child,
    this.width = OmniContentWidth.reading,
  });

  final Widget child;
  final OmniContentWidth width;

  @override
  Widget build(BuildContext context) {
    final w = OmniWidth.of(context);
    final outer = width.capOf(w) + 2 * w.margin;
    if (outer.isInfinite) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: outer),
        child: child,
      ),
    );
  }
}
