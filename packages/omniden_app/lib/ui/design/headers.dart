import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'buttons.dart';
import 'hold_while_hidden.dart';
import 'icons.dart';
import 'layout.dart' show OmniContentWidth, OmniPageWidth, OmniPlaced;
import 'tokens.dart';

/// A section heading in 16 at 600: the title on the left, and on the right an
/// accent action ("Edit", "All", "＋ Add pin") or a muted [trailingText]
/// (a count). Its words share the left edge of the content, and the
/// action's words end on the content's right edge.
///
/// Placed by a template or an [OmniSection], it is a 48 dp row with its
/// words at the bottom, with or without an action, and the layout puts
/// the gaps around it. Placed by hand it keeps its own padding.
class OmniSectionHeader extends StatelessWidget {
  const OmniSectionHeader(
    this.title, {
    super.key,
    this.actionLabel,
    this.onAction,
    this.trailingText,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? trailingText;

  /// The room above a placed header's words in its 48 dp row, which the
  /// layout takes off the section gap.
  static double topSlack(BuildContext context) {
    final line = MediaQuery.textScalerOf(context)
        .scale(OmniText.heading.fontSize! * OmniText.heading.height!);
    return (OmniTarget.min - line).clamp(0, OmniTarget.min);
  }

  @override
  Widget build(BuildContext context) {
    final hasAction = actionLabel != null;
    final placed = OmniPlaced.isPlaced(context, this);
    final palette = OmniPalette.of(context);
    final row = Row(
      crossAxisAlignment: placed
          ? CrossAxisAlignment.baseline
          : CrossAxisAlignment.center,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: OmniText.heading.copyWith(color: palette.text),
            ),
          ),
        ),
        if (trailingText != null)
          Text(
            trailingText!,
            // A count, not a link: muted, so only real actions use the
            // accent.
            style: OmniText.bodyMedium.tabular.copyWith(color: palette.muted),
          ),
        if (hasAction)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: palette.accent,
              minimumSize: const Size(OmniTarget.min, OmniTarget.min),
              // The words end on the content's edge; the target grows
              // inward (and, placed, upward).
              padding: const EdgeInsetsDirectional.only(start: OmniSpace.sm),
              alignment: placed
                  ? AlignmentDirectional.bottomEnd
                  : AlignmentDirectional.centerEnd,
              textStyle: OmniText.label.copyWith(
                fontFamily: Theme.of(context).textTheme.labelLarge?.fontFamily,
              ),
            ),
            child: Text(actionLabel!),
          ),
      ],
    );
    if (placed) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: OmniTarget.min),
        child: Align(alignment: AlignmentDirectional.bottomStart, child: row),
      );
    }
    // Placed by hand: the 48 dp action button is taller than the text, so
    // it takes the vertical padding instead of pushing the next section
    // down.
    return Padding(
      padding: hasAction
          ? EdgeInsets.zero
          : const EdgeInsets.only(top: OmniSpace.md, bottom: OmniSpace.sm),
      child: row,
    );
  }
}

/// The title of a tab's root screen: 32 type that shrinks to 22 as
/// [collapse] goes from 0 to 1 (the page scrolling), with icon [actions]
/// on the right (search, notifications) and an optional [subtitle] line.
class OmniScreenTitle extends StatelessWidget {
  const OmniScreenTitle(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
    this.collapse = 0,
    this.reveal = false,
    this.leading,
    this.titleKey,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final double collapse;

  /// At the start of the actions' row, with the title on its own line
  /// under it (Home's house switcher over its greeting).
  final Widget? leading;

  /// The title's key, for tests.
  final Key? titleKey;

  /// The page shows its own big title (Home's hero), so this one stays
  /// small and fades in as [collapse] reaches 1, with no subtitle.
  final bool reveal;

  @override
  Widget build(BuildContext context) {
    final t = collapse.clamp(0.0, 1.0);
    if (reveal) {
      // Shows only over the last quarter of the scroll, once the hero's
      // own title has gone under the bar.
      final shown = ((t - 0.75) / 0.25).clamp(0.0, 1.0);
      return Row(
        children: [
          Expanded(
            child: shown == 0
                ? const SizedBox(height: OmniTarget.min)
                : ExcludeSemantics(
                    child: Opacity(
                      opacity: shown,
                      // Two lines, so a long greeting at large text
                      // wraps rather than cutting off mid-word.
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniText.title,
                      ),
                    ),
                  ),
          ),
          ...actions,
        ],
      );
    }
    final heading = Semantics(
      header: true,
      child: _WholeWordTitle(
        title,
        textKey: titleKey,
        style: TextStyle.lerp(OmniText.headline, OmniText.title, t)!,
      ),
    );
    if (leading != null) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(bottom: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: leading,
                  ),
                ),
                ...actions,
              ],
            ),
            SizedBox(height: OmniSpace.sm * (1 - t)),
            heading,
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: OmniSpace.sm * (1 - t) + 2,
        bottom: 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: heading),
              ...actions,
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(bottom: OmniSpace.md),
              child: Text(subtitle!, style: OmniText.captionOf(context)),
            ),
        ],
      ),
    );
  }
}

/// How far the page's main list scrolls before its title is fully small.
const _collapseDistance = 56.0;

/// How far a hero page scrolls before the bar's small title shows: the
/// hero's own big title is above the bar by then, so the two are never on
/// screen together.
const _revealDistance = 120.0;

/// Turns the vertical scrolling of the list inside [child] into a 0 to 1
/// [collapse] for a large title.
class _CollapseOnScroll extends StatefulWidget {
  const _CollapseOnScroll({
    required this.builder,
    required this.child,
    this.distance = _collapseDistance,
  });

  final double distance;

  final Widget Function(BuildContext context, double collapse) builder;
  final Widget child;

  @override
  State<_CollapseOnScroll> createState() => _CollapseOnScrollState();
}

class _CollapseOnScrollState extends State<_CollapseOnScroll> {
  final _collapse = ValueNotifier(0.0);

  @override
  void dispose() {
    _collapse.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      final v = (n.metrics.pixels / widget.distance).clamp(0.0, 1.0);
      if ((v - _collapse.value).abs() > 0.001) _collapse.value = v;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ValueListenableBuilder<double>(
        valueListenable: _collapse,
        builder: (context, value, _) => widget.builder(context, value),
      ),
      Expanded(
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          // Once the body scrolls, what passes under the title fades into
          // the page colour, so a tile's last edge never shows as a thin
          // sliver cut under the title.
          child: Stack(
            children: [
              Positioned.fill(child: widget.child),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: OmniSpace.lg,
                child: IgnorePointer(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _collapse,
                    builder: (context, value, _) => value <= 0
                        ? const SizedBox.shrink()
                        : DecoratedBox(
                            key: const ValueKey('page-top-fade'),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  OmniPalette.of(context).background,
                                  OmniPalette.of(context).background
                                      .withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// A pushed page: the back arrow and icon [actions] in a bar, the
/// title large (28) under it that shrinks to 22 and slides into the bar
/// as [body] scrolls, or in the bar from the start ([large] false, every
/// detail page), then
/// [body] with the screen padding. [close] shows a cross instead of the
/// chevron (the Add flow). It draws edge to edge, clear of the system
/// bars.
class OmniPage extends StatelessWidget {
  const OmniPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.floatingActionButton,
    this.bottom,
    this.close = false,
    this.padded = true,
    this.large = true,
    this.width = OmniContentWidth.full,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final Widget? floatingActionButton;

  /// How wide the page grows on a wide window. The templates pass
  /// [OmniContentWidth.reading]; a tool keeps the whole window.
  final OmniContentWidth width;

  /// Pinned under the body (Test run and Save, a selection bar).
  final Widget? bottom;
  final bool close;
  final bool padded;

  /// False keeps the title small in the bar from the start.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final leading = canPop
        ? OmniIconAction(
            icon: close ? OmniIcons.close : OmniIcons.back,
            label: close ? 'Close' : 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
          )
        : null;
    // Every page template builds on this or [OmniTabPage], so no page
    // lays out while another page covers it.
    return OmniHoldWhileHidden(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: omniSystemBarsOf(context),
        child: Scaffold(
          floatingActionButton: floatingActionButton,
          body: SafeArea(
            child: OmniPageWidth(
              width: width,
              child: _CollapseOnScroll(
                builder: (context, collapse) => _PageBar(
                  title: title,
                  leading: leading,
                  actions: actions,
                  collapse: large ? collapse : 1,
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: padded
                          ? Padding(
                              padding: OmniInset.pagePadding(context),
                              child: body,
                            )
                          : body,
                    ),
                    if (bottom != null)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          OmniInset.page(context),
                          OmniSpace.sm,
                          OmniInset.page(context),
                          OmniSpace.md,
                        ),
                        child: bottom,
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

/// A page's bar. Open, the title sits large under the back button; as
/// [collapse] reaches 1 it shrinks and moves up beside it.
class _PageBar extends StatelessWidget {
  const _PageBar({
    required this.title,
    required this.leading,
    required this.actions,
    required this.collapse,
  });

  final String title;
  final Widget? leading;
  final List<Widget> actions;
  final double collapse;

  @override
  Widget build(BuildContext context) {
    final t = collapse.clamp(0.0, 1.0);
    final scaler = MediaQuery.textScalerOf(context);
    final style = TextStyle.lerp(OmniText.headline, OmniText.title, t)!;
    final small = scaler.scale(OmniText.title.fontSize!) * 1.3;
    final big = scaler.scale(OmniText.headline.fontSize!) * 1.3;
    final bar = small + OmniSpace.lg > 56 ? small + OmniSpace.lg : 56.0;
    final height = bar + (big + OmniSpace.sm) * (1 - t);
    return SizedBox(
      height: height,
      child: CustomMultiChildLayout(
        delegate: _PageBarLayout(
          collapse: t,
          bar: bar,
          margin: OmniInset.page(context),
        ),
        children: [
          if (leading != null) LayoutId(id: _Slot.leading, child: leading!),
          LayoutId(
            id: _Slot.actions,
            child: Row(mainAxisSize: MainAxisSize.min, children: actions),
          ),
          LayoutId(
            id: _Slot.title,
            child: Semantics(
              header: true,
              child: _FitTitle(title, style: style),
            ),
          ),
        ],
      ),
    );
  }
}

/// A title on up to two lines that never breaks inside a word: when its
/// longest word is wider than the room, as "Automations" is at 200 % text
/// beside the header's actions, the type shrinks until that word fits,
/// down to the body size.
class _WholeWordTitle extends StatelessWidget {
  const _WholeWordTitle(this.title, {required this.style, this.textKey});

  final String title;
  final TextStyle style;
  final Key? textKey;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      var fitted = style;
      final size = style.fontSize ?? OmniText.headline.fontSize!;
      final smallest = OmniText.body.fontSize!;
      if (box.maxWidth.isFinite && size > smallest) {
        final full = DefaultTextStyle.of(context).style.merge(style);
        var widest = 0.0;
        for (final word in title.split(RegExp(r'\s+'))) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: full),
            maxLines: 1,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          if (painter.width > widest) widest = painter.width;
          painter.dispose();
        }
        if (widest > box.maxWidth) {
          final scaled = (size * box.maxWidth / widest).floorToDouble();
          fitted = style.copyWith(
            fontSize: scaled < smallest ? smallest : scaled,
          );
        }
      }
      return Text(
        title,
        key: textKey,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: fitted,
      );
    },
  );
}

/// A page title on one line that shrinks to fit, down to the body size,
/// and past that wraps to a second line before it is cut short: "Read a
/// button with debounce" and "Drive a buzzer through a transistor" read
/// whole on a phone.
class _FitTitle extends StatelessWidget {
  const _FitTitle(this.title, {required this.style});

  final String title;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      var fitted = style;
      var lines = 1;
      // Measured in the face the Text will use, from the theme.
      final full = DefaultTextStyle.of(context).style.merge(style);
      final size = style.fontSize ?? OmniText.headline.fontSize!;
      // Open, the large title shrinks to the bar title's size. In the bar
      // it shrinks to the body size, where two lines still fit its height.
      final inBar = size <= OmniText.title.fontSize!;
      final smallest = inBar
          ? OmniText.body.fontSize!
          : OmniText.title.fontSize!;
      if (box.maxWidth.isFinite && size > smallest) {
        final painter = TextPainter(
          text: TextSpan(text: title, style: full),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = painter.width;
        painter.dispose();
        if (width > box.maxWidth) {
          final scaled = size * box.maxWidth / width;
          if (inBar && scaled < smallest) lines = 2;
          fitted = style.copyWith(
            fontSize: scaled < smallest ? smallest : scaled.floorToDouble(),
            height: lines == 2 ? 1.2 : null,
          );
        }
      }
      return Text(
        title,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: fitted,
      );
    },
  );
}

enum _Slot { leading, actions, title }

class _PageBarLayout extends MultiChildLayoutDelegate {
  _PageBarLayout({
    required this.collapse,
    required this.bar,
    required this.margin,
  });

  final double collapse;
  final double bar;

  /// The page margin, where the open title starts.
  final double margin;

  @override
  void performLayout(Size size) {
    var leadingWidth = 0.0;
    // Back's glyph sits on the page margin's line less its own inset, so
    // the title beside it starts one target in from the margin.
    final lead = math.max(0.0, margin - OmniSpace.md);
    if (hasChild(_Slot.leading)) {
      final s = layoutChild(_Slot.leading, BoxConstraints.loose(size));
      positionChild(_Slot.leading, Offset(lead, (bar - s.height) / 2));
      leadingWidth = s.width;
    }
    final actions = layoutChild(_Slot.actions, BoxConstraints.loose(size));
    // The last action ends on the page margin, as on a tab's root.
    positionChild(
      _Slot.actions,
      Offset(size.width - margin - actions.width, (bar - actions.height) / 2),
    );
    double lerp(double a, double b) => a + (b - a) * collapse;
    final left = lerp(
      margin,
      leadingWidth == 0 ? margin : margin + leadingWidth,
    );
    final right = lerp(margin, margin + actions.width + OmniSpace.xs);
    final title = layoutChild(
      _Slot.title,
      BoxConstraints(
        maxWidth: (size.width - left - right).clamp(0, size.width),
      ),
    );
    final top = lerp(bar, (bar - title.height) / 2);
    positionChild(_Slot.title, Offset(left, top));
  }

  @override
  bool shouldRelayout(_PageBarLayout old) =>
      old.collapse != collapse || old.bar != bar || old.margin != margin;
}

/// The root screen of a tab: edge to edge under the status bar, the
/// screen padding, an [OmniScreenTitle] that shrinks as [body] scrolls,
/// then [body] filling the rest. [padded] false leaves the body edge to
/// edge (a list that pads itself).
class OmniTabPage extends StatelessWidget {
  const OmniTabPage({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const [],
    this.padded = true,
    this.heroTitle = false,
    this.house,
    this.filters,
    this.width = OmniContentWidth.full,
    this.leading,
    this.titleKey,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget body;
  final bool padded;

  /// At the start of the actions' row, the title under it
  /// ([OmniScreenTitle.leading]).
  final Widget? leading;
  final Key? titleKey;

  /// How wide the tab grows on a wide window.
  final OmniContentWidth width;

  /// The house chip under the title, on the tabs whose content is per
  /// house (Home, Automations, Devices).
  final Widget? house;

  /// Pinned above the scrolling [body]: a segmented control, filter chips
  /// or the tab's search field. It does not scroll away.
  final Widget? filters;

  /// [body] opens with its own big title (Home's hero), so the bar holds
  /// only [actions] until the page scrolls ([OmniScreenTitle.reveal]).
  final bool heroTitle;

  @override
  Widget build(BuildContext context) => OmniHoldWhileHidden(
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: omniSystemBarsOf(context),
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: OmniPageWidth(
            width: width,
            child: _CollapseOnScroll(
              distance: heroTitle ? _revealDistance : _collapseDistance,
              builder: (context, collapse) => Padding(
                padding: OmniInset.pagePadding(context),
                child: OmniScreenTitle(
                  title,
                  subtitle: subtitle,
                  actions: actions,
                  collapse: collapse,
                  reveal: heroTitle,
                  leading: leading,
                  titleKey: titleKey,
                ),
              ),
              child: house == null && filters == null
                  ? _padBody(context)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (house != null)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              OmniInset.page(context),
                              0,
                              OmniInset.page(context),
                              OmniGap.pageTop,
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: house,
                            ),
                          ),
                        if (filters != null)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              OmniInset.page(context),
                              0,
                              OmniInset.page(context),
                              OmniGap.pageTop,
                            ),
                            child: filters,
                          ),
                        Expanded(child: _padBody(context)),
                      ],
                    ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _padBody(BuildContext context) => padded
      ? Padding(padding: OmniInset.pagePadding(context), child: body)
      : body;
}
