import 'package:flutter/material.dart';

import 'icons.dart';
import 'tile.dart';
import 'tokens.dart';

enum StatusKind { online, offline, warning, problem }

/// The 8 dp status dot: online (accent), offline (muted), warning (amber),
/// problem (red). It carries its meaning for screen readers.
class StatusDot extends StatelessWidget {
  const StatusDot(this.kind, {super.key, this.label});

  final StatusKind kind;

  /// Read out instead of the default word for [kind].
  final String? label;

  /// The colour of [kind] in the current palette.
  static Color colorIn(BuildContext context, StatusKind kind) {
    final p = OmniPalette.of(context);
    return switch (kind) {
      StatusKind.online => p.accent,
      StatusKind.offline => p.muted,
      StatusKind.warning => p.warn,
      StatusKind.problem => p.bad,
    };
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        label ??
        switch (kind) {
          StatusKind.online => 'Online',
          StatusKind.offline => 'Not answering',
          StatusKind.warning => 'Needs attention',
          StatusKind.problem => 'Problem',
        },
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: colorIn(context, kind),
        shape: BoxShape.circle,
      ),
    ),
  );
}

/// A list row: a bare 24 dp glyph in muted (or any [leading], or a 40 dp
/// circle when the icon carries its own [iconBackground]), a 16 title with an
/// optional 14 subtitle of up to [subtitleLines] lines (one more at large
/// text), and on the right a [value] in the accent, a status [dot], a
/// [trailing] widget or a chevron. A one-line row is at least 56 dp and a
/// two-line row 72, and both grow with the text size. Its text shares the
/// left edge of the page's other content, and the divider under it starts
/// at the text. Selected, it takes the soft accent behind it, and nothing in
/// the row moves.
///
/// Inside an [OmniListGroup] the group decides the divider (never after
/// the last row) and, in a grouped card, the 16 dp side inset.
class OmniListRow extends StatelessWidget {
  const OmniListRow({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.value,
    this.valueColor,
    this.dot,
    this.trailing,
    this.chevron = false,
    this.divider = true,
    this.onTap,
    this.onLongPress,
    this.iconBackground,
    this.iconForeground,
    this.semanticLabel,
    this.subtitleLines = 2,
    this.selected = false,
    this.enabled = true,
  });

  final String title;
  final IconData? icon;

  /// Shown instead of the icon box (a checkbox, a brand badge).
  final Widget? leading;
  final String? subtitle;
  final String? value;
  final Color? valueColor;
  final StatusKind? dot;
  final Widget? trailing;

  /// Shows a chevron when nothing else is on the right: the row opens a page.
  final bool chevron;
  final bool divider;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? iconBackground;
  final Color? iconForeground;

  /// Read out instead of the title, subtitle and value.
  final String? semanticLabel;

  /// How many lines the subtitle takes before it is cut: two, so the end
  /// of a line ("since 3 Dec 4:05") is not the part that is lost.
  final int subtitleLines;

  /// The row picked or shown beside the list (two panes on a wide screen).
  final bool selected;

  /// False draws the row muted and tells a screen reader it is unavailable.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final slot = _GroupSlot.of(context);
    final grouped = slot?.grouped ?? false;
    final showDivider = slot == null ? divider : !slot.last;
    final fg = selected ? palette.onAccentSoft : palette.text;
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    final right = <Widget>[
      if (value != null)
        Text(
          value!,
          style: OmniText.bodyMedium.tabular.copyWith(
            color: valueColor ?? (selected ? fg : palette.accent),
          ),
        ),
      if (dot != null) StatusDot(dot!),
      ?trailing,
      if (chevron && value == null && trailing == null)
        Icon(
          OmniIcons.chevron,
          color: selected ? fg : palette.muted,
          size: OmniIconSize.standard,
        ),
    ];
    final hasLeading = leading != null || icon != null;
    // A row leads with a bare glyph. Only an icon with its own colour (an
    // app's badge) sits in a circle.
    final boxed = icon != null && iconBackground != null;
    final leadWidth = leading != null || boxed
        ? OmniIconSize.box
        : OmniIconSize.standard;
    final side = grouped ? OmniSpace.lg : 0.0;
    final content = Container(
      constraints: BoxConstraints(
        minHeight: subtitle == null ? OmniSpace.row : OmniSpace.rowTwoLine,
      ),
      padding: EdgeInsets.symmetric(horizontal: side, vertical: OmniSpace.sm),
      child: Row(
        children: [
          if (leading != null)
            leading!
          else if (boxed)
            OmniIconBox(
              icon: icon!,
              size: OmniIconSize.box,
              background: iconBackground,
              foreground: iconForeground,
            )
          else if (icon != null)
            Icon(
              icon,
              size: OmniIconSize.standard,
              color: iconForeground ?? (selected ? fg : palette.muted),
            ),
          if (hasLeading) const SizedBox(width: OmniSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: OmniText.bodyLarge.copyWith(
                    color: enabled ? fg : palette.muted,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    // Large text takes a line more rather than cutting off
                    // the end.
                    maxLines: large
                        ? (subtitleLines + 1).clamp(3, 99)
                        : subtitleLines,
                    overflow: TextOverflow.ellipsis,
                    style: OmniText.bodyMedium.copyWith(
                      color: selected ? fg : palette.muted,
                    ),
                  ),
              ],
            ),
          ),
          for (final w in right) ...[const SizedBox(width: OmniGap.inline), w],
        ],
      ),
    );
    final rows = showDivider
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              content,
              Divider(
                height: 1,
                thickness: 1,
                // Kept as space when selected, so the row keeps its height.
                color: selected ? Colors.transparent : palette.outlineVariant,
                // Starts at the text, so the icons read as one column.
                indent: side + (hasLeading ? leadWidth + OmniSpace.lg : 0),
              ),
            ],
          )
        : content;
    // The highlight is painted behind the row, 8 dp out into the page margin
    // in a plain list, so selecting a row never moves its content.
    final bleed = grouped ? 0.0 : OmniSpace.sm;
    final row = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -bleed,
          right: -bleed,
          top: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected ? palette.accentSoft : null,
              borderRadius: BorderRadius.circular(OmniRadii.field),
            ),
          ),
        ),
        rows,
      ],
    );
    final tappable = onTap != null || onLongPress != null;
    return Semantics(
      container: true,
      button: tappable,
      selected: selected ? true : null,
      enabled: enabled ? null : false,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      onTap: semanticLabel != null ? onTap : null,
      onLongPress: semanticLabel != null ? onLongPress : null,
      child: tappable
          ? InkWell(onTap: onTap, onLongPress: onLongPress, child: row)
          : row,
    );
  }
}

/// A setting that applies at once: an [OmniListRow] with a switch on the
/// right, where a tap anywhere on the row toggles it. [status] is a line
/// under the title that says the state in words.
class OmniSwitchRow extends StatelessWidget {
  const OmniSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.icon,
    this.switchKey,
    this.subtitleLines = 2,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;

  /// As [OmniListRow.subtitleLines].
  final int subtitleLines;

  /// Null shows the row off.
  final ValueChanged<bool>? onChanged;

  /// The switch's key, for tests.
  final Key? switchKey;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: OmniListRow(
      title: title,
      subtitle: subtitle,
      subtitleLines: subtitleLines,
      icon: icon,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: Switch(key: switchKey, value: value, onChanged: onChanged),
    ),
  );
}

/// How an [OmniListGroup] draws its rows.
enum OmniListGroupStyle {
  /// Related settings in one card, rows 16 dp in from its edge.
  grouped,

  /// Many things of one kind (devices, apps, packets) as plain rows whose
  /// text lines up with the page margin.
  collection,
}

/// A run of rows: in one card for related settings ([grouped]), or plain
/// for a long list of one kind ([collection]). Rows are divided from the
/// one below, never after the last.
class OmniListGroup extends StatelessWidget {
  const OmniListGroup({
    super.key,
    required this.children,
    this.style = OmniListGroupStyle.grouped,
  });

  const OmniListGroup.collection({super.key, required this.children})
    : style = OmniListGroupStyle.collection;

  final List<Widget> children;
  final OmniListGroupStyle style;

  /// Where the widget at [context] sits in a group: whether the group is a
  /// card and whether it is the last row. Null outside a group.
  static ({bool grouped, bool last})? slotOf(BuildContext context) {
    final slot = _GroupSlot.of(context);
    return slot == null ? null : (grouped: slot.grouped, last: slot.last);
  }

  @override
  Widget build(BuildContext context) {
    final grouped = style == OmniListGroupStyle.grouped;
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, row) in children.indexed)
          _GroupSlot(
            grouped: grouped,
            last: i == children.length - 1,
            child: row,
          ),
      ],
    );
    if (!grouped) return rows;
    final radius = BorderRadius.circular(OmniRadii.card);
    return Material(
      color: OmniPalette.of(context).card,
      shape: RoundedRectangleBorder(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: rows,
    );
  }
}

/// Where a row sits in its [OmniListGroup].
class _GroupSlot extends InheritedWidget {
  const _GroupSlot({
    required this.grouped,
    required this.last,
    required super.child,
  });

  final bool grouped;
  final bool last;

  static _GroupSlot? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GroupSlot>();

  @override
  bool updateShouldNotify(_GroupSlot old) =>
      old.grouped != grouped || old.last != last;
}

/// A thing that runs, as a row in an [OmniListGroup]: an automation or a
/// scene. Its colour lives only in the 40 dp [color] circle, with the
/// [icon] in white. The [name] wraps. Under it is one [summary] line in
/// muted, or a [problem] line in the warning colour with an icon ("Off.
/// Needs the home's location"), then any [extra] lines. The switch or the
/// run button sits in one 48 dp [trailing] slot. A tap opens it.
class OmniAutomationRow extends StatelessWidget {
  const OmniAutomationRow({
    super.key,
    required this.icon,
    required this.color,
    required this.name,
    this.summary,
    this.problem,
    this.problemKey,
    this.extra = const [],
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.badgeKey,
  });

  final IconData icon;

  /// The automation's own colour. White reads at AA on every one.
  final Color color;
  final String name;

  /// The one line under the name, drawn in muted.
  final Widget? summary;

  /// Why it cannot run, in place of the summary.
  final String? problem;
  final Key? problemKey;

  /// Lines under the summary (a conflict, a retry).
  final List<Widget> extra;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// The circle's key, for tests.
  final Key? badgeKey;

  /// The circle and the space after it, where the text and the divider
  /// start.
  static const textStart = OmniIconSize.box + OmniSpace.lg;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final slot = _GroupSlot.of(context);
    final side = (slot?.grouped ?? false) ? OmniSpace.lg : 0.0;
    final caption = OmniText.bodyMedium.copyWith(color: palette.muted);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: OmniSpace.rowTwoLine),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: side, vertical: OmniSpace.md),
        child: Row(
          children: [
            ExcludeSemantics(
              child: OmniIconBox(
                key: badgeKey,
                icon: icon,
                size: OmniIconSize.box,
                background: color,
                foreground: OmniCardColors.onCard,
              ),
            ),
            const SizedBox(width: OmniSpace.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: OmniText.bodyStrong.copyWith(color: palette.text),
                  ),
                  if (problem != null)
                    Row(
                      children: [
                        Icon(
                          OmniIcons.needs,
                          size: OmniIconSize.inline,
                          color: palette.warn,
                        ),
                        const SizedBox(width: OmniGap.text),
                        Flexible(
                          child: Text(
                            problem!,
                            key: problemKey,
                            style: OmniText.bodyMedium.copyWith(
                              color: palette.warn,
                            ),
                          ),
                        ),
                      ],
                    )
                  else if (summary != null)
                    DefaultTextStyle.merge(style: caption, child: summary!),
                  for (final w in extra)
                    DefaultTextStyle.merge(style: caption, child: w),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: OmniGap.inline),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: OmniTarget.min,
                  minHeight: OmniTarget.min,
                ),
                child: Center(child: trailing),
              ),
            ],
          ],
        ),
      ),
    );
    final last = slot == null || slot.last;
    final row = last
        ? content
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              content,
              Divider(
                height: 1,
                thickness: 1,
                color: palette.outlineVariant,
                // Starts at the text and runs to the card's edge.
                indent: side + textStart,
              ),
            ],
          );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(onTap: onTap, onLongPress: onLongPress, child: row),
    );
  }
}
