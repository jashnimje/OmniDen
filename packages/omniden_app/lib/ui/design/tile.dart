import 'package:flutter/material.dart';

import 'icons.dart';
import 'skeleton.dart';
import 'tokens.dart';

/// A tile on Home: one thing, laid out across in a 72 dp band. The icon
/// circle sits on the left, then the [name] and a short [state] ("On ·
/// 90%"). A [reading] (a sensor's temperature, a phone's battery) leads
/// the state line. The detail ("Warm white 2700 K") belongs on the
/// thing's page.
///
/// Colour marks only the state. A tile that is [on] takes the thing's own
/// colour ([tint], a light's colour, or the accent) mixed into the card
/// ([OmniPalette.lit]), and its circle is that colour solid. Off, it is
/// the card with a quiet circle. Not answering ([offline]) looks like off,
/// with a link-off glyph before the words, and is never red: a lamp on a
/// wall switch is often off by design.
///
/// Tapping the tile opens the thing ([onTap]). Tapping the circle switches
/// it ([onIconTap]) with a 48 dp target of its own. [pending] shimmers the
/// circle while a switch waits for the device.
class OmniTile extends StatefulWidget {
  const OmniTile({
    super.key,
    required this.icon,
    required this.name,
    this.reading,
    this.state,
    this.on = false,
    this.offline = false,
    this.pending = false,
    this.tint,
    this.onTap,
    this.onIconTap,
    this.iconLabel,
    this.iconKey,
    this.onLongPress,
    this.tapHint,
    this.trailing,
    this.stateKey,
    this.stateColor,
    this.semanticLabel,
    this.longPressHint = 'Open controls',
    this.nameLines = 2,
  });

  /// How many lines the name takes before it is cut.
  final int nameLines;

  final IconData icon;
  final String name;
  final String? reading;
  final String? state;
  final bool on;
  final bool offline;
  final bool pending;

  /// The thing's own colour while on (a light's colour). Null uses the
  /// accent.
  final Color? tint;
  final VoidCallback? onTap;

  /// Switches the thing. Null leaves the circle as decoration.
  final VoidCallback? onIconTap;

  /// What the circle does, for screen readers ("Turn Desk lamp off").
  final String? iconLabel;
  final Key? iconKey;
  final VoidCallback? onLongPress;

  /// What a tap does, for screen readers ("Opens it").
  final String? tapHint;

  /// A small mark at the end of the band (a scene's running spinner).
  final Widget? trailing;

  /// The state line's key, for tests.
  final Key? stateKey;

  /// The state line's colour where it says something went wrong (a scene
  /// that failed). Null keeps the state colour.
  final Color? stateColor;

  /// Read out instead of the name, reading and state.
  final String? semanticLabel;

  /// What a long press does, for screen readers.
  final String? longPressHint;

  static const minHeight = 72.0;

  /// The state line a tile shows: the [reading] first, then the [state].
  static String? lineOf(String? reading, String? state) {
    final parts = [?reading, if (state != null && state.isNotEmpty) state];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  State<OmniTile> createState() => _OmniTileState();
}

class _OmniTileState extends State<OmniTile> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final palette = OmniPalette.of(context);
    final lit = w.on && !w.offline;
    final fill = lit ? palette.lit(w.tint) : palette.card;
    final radius = BorderRadius.circular(OmniRadii.tile);
    final spring = OmniMotion.springFast;
    final reduced = OmniMotion.reduced(context);
    // On a lit tile muted falls below AA in dark, so the state keeps the
    // body text colour there.
    final stateColor = w.stateColor ?? (lit ? palette.text : palette.muted);
    final line = OmniTile.lineOf(w.reading, w.state);
    final words = ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            w.name,
            maxLines: w.nameLines,
            overflow: TextOverflow.ellipsis,
            style: OmniText.bodyStrong.copyWith(color: palette.text),
          ),
          if (line != null)
            Row(
              children: [
                if (w.offline) ...[
                  Icon(
                    OmniIcons.notAnswering,
                    size: OmniIconSize.inline,
                    color: stateColor,
                  ),
                  const SizedBox(width: OmniGap.text),
                ],
                Flexible(
                  child: Text(
                    line,
                    key: w.stateKey,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: OmniText.bodyMedium.tabular.copyWith(
                      color: stateColor,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: w.onTap != null,
      label: w.semanticLabel ?? [w.name, ?w.reading, ?w.state].join(', '),
      hint: w.tapHint,
      onLongPressHint: w.onLongPress == null ? null : w.longPressHint,
      onTap: w.onTap,
      onLongPress: w.onLongPress,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1,
        duration: reduced ? Duration.zero : spring.duration,
        curve: spring.curve,
        child: AnimatedContainer(
          duration: OmniMotion.of(context),
          curve: OmniMotion.curve,
          constraints: const BoxConstraints(minHeight: OmniTile.minHeight),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: fill, borderRadius: radius),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              // The tile's Semantics above carries the tap and label.
              excludeFromSemantics: true,
              borderRadius: radius,
              onTap: w.onTap,
              onLongPress: w.onLongPress,
              onHighlightChanged: (v) => setState(() => _pressed = v),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: OmniTile.minHeight,
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    OmniSpace.sm,
                    OmniSpace.sm,
                    OmniSpace.md,
                    OmniSpace.sm,
                  ),
                  child: Row(
                    children: [
                      _TileIcon(
                        key: w.iconKey,
                        icon: w.icon,
                        lit: lit,
                        tint: w.tint,
                        pending: w.pending,
                        label: w.iconLabel,
                        onTap: w.onIconTap,
                      ),
                      const SizedBox(width: OmniSpace.sm),
                      Expanded(child: words),
                      if (w.trailing != null) ...[
                        const SizedBox(width: OmniGap.inline),
                        w.trailing!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tile's icon: a 48 dp target holding a 40 dp circle. Lit, the circle
/// is the thing's colour solid with its ink. Off or not answering, it is
/// the raised tone with the glyph in muted.
class _TileIcon extends StatelessWidget {
  const _TileIcon({
    super.key,
    required this.icon,
    required this.lit,
    required this.tint,
    required this.pending,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final bool lit;
  final Color? tint;
  final bool pending;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final colour = tint ?? palette.accent;
    final box = AnimatedContainer(
      duration: OmniMotion.of(context),
      width: OmniIconSize.box,
      height: OmniIconSize.box,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: lit ? colour : palette.raised,
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        size: OmniIconSize.boxGlyph,
        fill: lit ? 1 : 0,
        color: lit
            ? omniInkOn(colour, palette, own: tint != null)
            : palette.muted,
      ),
    );
    final shown = Opacity(
      opacity: pending ? 0.75 : 1,
      child: OmniShimmer(enabled: pending, child: box),
    );
    final target = SizedBox(
      width: OmniTarget.min,
      height: OmniTarget.min,
      child: Center(child: shown),
    );
    if (onTap == null) return ExcludeSemantics(child: target);
    return Semantics(
      container: true,
      button: true,
      toggled: lit,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: target,
        ),
      ),
    );
  }
}

/// The ink on a thing's solid colour: [OmniPalette.onAccent] on the
/// accent, and on a colour of its own ([own], a light's) the darker of
/// the light's ink and white, whichever reads better.
Color omniInkOn(Color colour, OmniPalette palette, {bool own = true}) {
  if (!own) return palette.onAccent;
  const light = OmniCardColors.onCard;
  return contrastRatio(LightWhite.onWarm, colour) >=
          contrastRatio(light, colour)
      ? LightWhite.onWarm
      : light;
}

/// Tiles in rows of [columns], [OmniGap.grid] apart across and down, and
/// every tile in a row as tall as the tallest one, so a row reads as one
/// band. A short last row keeps its tiles the width of the others. Home's
/// device, room and scene tiles all sit on it, so they share one grid.
class OmniTileGrid extends StatelessWidget {
  const OmniTileGrid({
    super.key,
    required this.children,
    required this.columns,
    this.wide = const {},
  });

  final List<Widget> children;

  /// Tiles a row holds, usually [OmniWidth.tileColumns].
  final int columns;

  /// The children, by index, that take two columns: a TV, a reading or
  /// energy shown wide. In one column every tile is already full width.
  final Set<int> wide;

  /// The children in rows, each child with the columns it takes.
  List<List<(int, int)>> _rows(int across) {
    final rows = <List<(int, int)>>[];
    var row = <(int, int)>[];
    var used = 0;
    for (var i = 0; i < children.length; i++) {
      final span = wide.contains(i) ? (across < 2 ? 1 : 2) : 1;
      if (used + span > across) {
        rows.add(row);
        row = [];
        used = 0;
      }
      row.add((i, span));
      used += span;
    }
    if (row.isNotEmpty) rows.add(row);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final gap = OmniGap.grid(context);
    final across = columns < 1 ? 1 : columns;
    final rows = _rows(across);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < rows[r].length; c++) ...[
                  if (c > 0) SizedBox(width: gap),
                  Expanded(flex: rows[r][c].$2, child: children[rows[r][c].$1]),
                ],
                for (
                  var left = across - rows[r].fold<int>(0, (n, e) => n + e.$2);
                  left > 0;
                  left--
                ) ...[
                  SizedBox(width: gap),
                  const Expanded(child: SizedBox.shrink()),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The circle a coloured icon sits in on a row (an automation's, a scene's,
/// a TV app's badge), or the quiet raised one. [on] fills it with the
/// accent; [background] and [foreground] override (a TV app's brand
/// badge).
class OmniIconBox extends StatelessWidget {
  const OmniIconBox({
    super.key,
    required this.icon,
    this.on = false,
    this.size = 32,
    this.background,
    this.foreground,
  });

  final IconData icon;
  final bool on;
  final double size;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background ?? (on ? palette.accent : palette.raised),
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        size: size * 0.6,
        color: foreground ?? (on ? palette.onAccent : palette.text),
      ),
    );
  }
}

/// A tile's shape while its thing loads: the circle and two lines, across.
class OmniTileSkeleton extends StatelessWidget {
  const OmniTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Semantics(
      label: 'Loading',
      child: OmniShimmer(
        child: Container(
          constraints: const BoxConstraints(minHeight: OmniTile.minHeight),
          padding: const EdgeInsets.symmetric(horizontal: OmniSpace.md),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(OmniRadii.tile),
          ),
          child: const Row(
            children: [
              OmniBone(
                width: OmniIconSize.box,
                height: OmniIconSize.box,
                radius: OmniShape.full,
              ),
              SizedBox(width: OmniSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OmniBone(width: 90, height: 16),
                    SizedBox(height: OmniSpace.sm),
                    OmniBone(width: 56, height: 14),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
