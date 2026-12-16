import 'package:flutter/material.dart';

import 'layout.dart' show OmniPlaced;
import 'tokens.dart';

/// The margin a block placed by hand keeps until its screen moves onto a
/// template or an [OmniSection].
const omniLegacyMargin = EdgeInsets.only(bottom: OmniSpace.md);

/// [margin], or none when a layout placed [block], or [omniLegacyMargin].
EdgeInsetsGeometry omniMarginOf(
  BuildContext context,
  Widget block,
  EdgeInsetsGeometry? margin,
) =>
    margin ??
    (OmniPlaced.isPlaced(context, block) ? EdgeInsets.zero : omniLegacyMargin);

/// A card: a title row with an optional [trailing] widget (a switch, a
/// value), then [child]. It sits on the container tone with no shadow.
/// [highlighted] draws the accent border of the search's "Do it" result.
class OmniCard extends StatelessWidget {
  const OmniCard({
    super.key,
    this.title,
    this.trailing,
    this.child,
    this.onTap,
    this.highlighted = false,
    this.padding = OmniInset.card,
    this.margin,
  });

  final String? title;
  final Widget? trailing;
  final Widget? child;
  final VoidCallback? onTap;
  final bool highlighted;
  final EdgeInsetsGeometry padding;

  /// Space around the card. Null leaves it to the layout when a template
  /// or an [OmniSection] places the card, and 12 below it otherwise, until
  /// the screen that places it by hand moves onto one.
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(OmniRadii.card);
    final content = Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null || trailing != null)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: OmniSpace.xl),
              child: Row(
                children: [
                  Expanded(
                    child: title == null
                        ? const SizedBox.shrink()
                        : Text(
                            title!,
                            style: OmniText.bodyStrong.copyWith(
                              color: OmniPalette.of(context).text,
                            ),
                          ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          if ((title != null || trailing != null) && child != null)
            const SizedBox(height: OmniGap.inline),
          ?child,
        ],
      ),
    );
    final palette = OmniPalette.of(context);
    return Padding(
      padding: omniMarginOf(context, this, margin),
      child: DecoratedBox(
        decoration: OmniDepth.surface(
          color: palette.card,
          radius: radius,
          border: highlighted ? palette.accentLine : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: onTap == null
              ? content
              : InkWell(onTap: onTap, child: content),
        ),
      ),
    );
  }
}

/// What a hero says about its thing: [accent] that it is on (or set up,
/// or home), [plain] that it is off or idle, [problem] that something is
/// wrong.
enum HeroTone { accent, plain, problem }

/// The state card at the top of a device, sensor, tag or place page: the
/// state in 32 ("On · 90%"), the loudest text on the page, a [subtitle]
/// line, an optional [trailing] (the power button) on the right, and
/// [child] below (a chart). [centered] stacks a big [icon] over centred
/// text (a tag, a pairing step).
///
/// One flat fill. On ([HeroTone.accent]) it is the lit container in the
/// thing's own colour ([tint], a light's, or the accent), the same as its
/// tile on Home, with the subtitle in the body text colour. Off, idle or
/// with a problem it is the card.
class OmniHeroCard extends StatelessWidget {
  const OmniHeroCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.child,
    this.footer,
    this.icon,
    this.centered = false,
    this.tone = HeroTone.accent,
    this.tint,
    this.margin,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? child;

  /// A second caption under [child] ("Last 24 h · low 21.0 · high 29.5").
  final String? footer;
  final IconData? icon;
  final bool centered;
  final HeroTone tone;

  /// The thing's own colour while on (a light's colour). Null uses the
  /// accent.
  final Color? tint;

  /// Space around the hero. Null leaves it to the layout when a template
  /// or an [OmniSection] places the hero, and 12 below it otherwise, until
  /// the screen that places it by hand moves onto one.
  final EdgeInsetsGeometry? margin;

  /// Inside a hero with a power button: 20 at the sides and 28 above and
  /// below the 72 dp button.
  static const _powerInset = EdgeInsets.symmetric(
    horizontal: OmniSpace.lg + OmniSpace.xs,
    vertical: OmniSpace.xl + OmniSpace.xs,
  );

  /// Inside every other hero.
  static const _inset = EdgeInsets.symmetric(
    horizontal: OmniSpace.lg + OmniSpace.xs,
    vertical: OmniSpace.lg + OmniSpace.xs,
  );

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final fill = tone == HeroTone.accent ? palette.lit(tint) : palette.card;
    final captionColor = switch (tone) {
      HeroTone.accent => palette.text,
      HeroTone.plain => palette.muted,
      HeroTone.problem => palette.bad,
    };
    final caption = OmniText.bodyMedium.copyWith(color: captionColor);
    final align = centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    final text = Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: OmniIconSize.feature, color: palette.text),
          const SizedBox(height: OmniGap.inline),
        ],
        Text(
          title,
          style: OmniText.reading.copyWith(color: palette.text),
          textAlign: centered ? TextAlign.center : null,
        ),
        if (subtitle != null) ...[
          const SizedBox(height: OmniGap.inline),
          Text(
            subtitle!,
            style: caption,
            textAlign: centered ? TextAlign.center : null,
          ),
        ],
      ],
    );
    return AnimatedContainer(
      duration: OmniMotion.of(context),
      width: double.infinity,
      margin: omniMarginOf(context, this, margin),
      padding: trailing == null ? _inset : _powerInset,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(OmniRadii.hero),
        color: fill,
      ),
      child: Column(
        crossAxisAlignment: align,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing == null)
            text
          else
            Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: OmniGap.item),
                trailing!,
              ],
            ),
          if (child != null) ...[
            const SizedBox(height: OmniGap.inline),
            child!,
          ],
          if (footer != null) ...[
            const SizedBox(height: OmniGap.text),
            Text(footer!, style: caption),
          ],
        ],
      ),
    );
  }
}
