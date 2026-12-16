import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'tokens.dart';

/// One key of a remote (TV, IR, phone): a pill of [height] (56 by
/// default) with an [icon], a word ([text]: Vol, CH, Input, 123) or both,
/// every glyph at 24 dp. [label] is what a screen reader hears and the
/// tooltip ("Volume up"). A tap gives a light tick under the finger; a
/// hold sends [onLongPress]. Off ([onTap] null) while the device does not
/// answer. [selected] draws a switch key (the number pad's) in the soft
/// accent.
class OmniRemoteKey extends StatelessWidget {
  const OmniRemoteKey({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.text,
    this.onLongPress,
    this.selected = false,
    this.background,
    this.foreground,
    this.height = OmniTarget.primary,
  }) : assert(icon != null || text != null, 'A key needs a face');

  final String label;
  final IconData? icon;
  final String? text;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;

  /// A colour of its own, printed on a real remote (the four colour keys).
  final Color? background;
  final Color? foreground;
  final double height;

  /// Glyphs whose ink fills about half their box, as play or pause does
  /// beside a back arrow. They are drawn larger so their ink matches the
  /// other keys' 24 dp glyphs.
  static const _smallInk = [Symbols.play_pause_rounded];

  /// The size [glyph] is drawn at on a key.
  static double glyphSizeOf(IconData glyph) =>
      _smallInk.any((g) => g.codePoint == glyph.codePoint)
      ? OmniIconSize.standard * 1.5
      : OmniIconSize.standard;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final enabled = onTap != null;
    final fg = !enabled
        ? palette.muted
        : foreground ?? (selected ? palette.onAccentSoft : palette.text);
    final radius = BorderRadius.circular(OmniRadii.button);
    void tap() {
      unawaited(HapticFeedback.selectionClick());
      onTap?.call();
    }

    void hold() {
      unawaited(HapticFeedback.mediumImpact());
      onLongPress?.call();
    }

    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected ? true : null,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? tap : null,
      onLongPress: onLongPress == null ? null : hold,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: background ?? (selected ? palette.accentSoft : palette.card),
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: background != null || selected
                  ? Colors.transparent
                  : palette.outline,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? tap : null,
            onLongPress: onLongPress == null ? null : hold,
            child: SizedBox(
              height: height,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: OmniSpace.sm),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null)
                          Icon(icon, size: glyphSizeOf(icon!), color: fg),
                        if (icon != null && text != null)
                          const SizedBox(width: OmniGap.inline),
                        if (text != null)
                          Text(
                            text!,
                            style: OmniText.bodyLarge.copyWith(
                              color: fg,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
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

/// The arrows and OK of an [OmniDPad].
enum OmniDPadKey {
  up('Up', Symbols.keyboard_arrow_up_rounded),
  down('Down', Symbols.keyboard_arrow_down_rounded),
  left('Left', Symbols.keyboard_arrow_left_rounded),
  right('Right', Symbols.keyboard_arrow_right_rounded),
  ok('OK', null);

  const OmniDPadKey(this.label, this.icon);

  /// What a screen reader hears.
  final String label;
  final IconData? icon;
}

/// Up, down, left and right around OK in a ring: [size] (232 dp) with a
/// 100 dp OK and 64 dp arrows on a remote's front, or [compact] (168 dp)
/// beside a gamepad's face buttons. [keys] gives each part a key for
/// tests, and [okLabel] what OK reads ("Select"). [corner] sits at the
/// ring's bottom right (the touchpad switch).
class OmniDPad extends StatelessWidget {
  const OmniDPad({
    super.key,
    required this.onPress,
    this.size = OmniDPad.large,
    this.okSize = OmniTarget.dpadOk,
    this.keys = const {},
    this.okLabel = 'OK',
    this.corner,
  });

  /// The ring of a remote's front, and the one beside a gamepad.
  static const large = 232.0;
  static const compact = 168.0;

  final void Function(OmniDPadKey key, {bool long}) onPress;
  final double size;
  final double okSize;
  final Map<OmniDPadKey, Key> keys;
  final String okLabel;
  final Widget? corner;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final arrow = (size - okSize) / 2 >= OmniTarget.dpad
        ? OmniTarget.dpad
        : OmniTarget.min + 4;
    Widget part(OmniDPadKey k) {
      final ok = k == OmniDPadKey.ok;
      final label = ok ? okLabel : k.label;
      void press({bool long = false}) {
        if (long) {
          unawaited(HapticFeedback.mediumImpact());
        } else {
          unawaited(HapticFeedback.selectionClick());
        }
        onPress(k, long: long);
      }

      return SizedBox.square(
        dimension: ok ? okSize : arrow,
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: press,
          onLongPress: () => press(long: true),
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: Material(
              key: keys[k],
              color: ok ? palette.raised : Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: press,
                onLongPress: () => press(long: true),
                child: Center(
                  child: ok
                      ? Text(
                          'OK',
                          style:
                              (okSize >= OmniTarget.dpadOk
                                      ? OmniText.title
                                      : OmniText.label)
                                  .copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: palette.text,
                                  ),
                        )
                      : Icon(
                          k.icon,
                          color: palette.muted,
                          size: OmniIconSize.standard + 4,
                        ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.outline),
                ),
              ),
            ),
            Align(alignment: Alignment.topCenter, child: part(OmniDPadKey.up)),
            Align(
              alignment: Alignment.bottomCenter,
              child: part(OmniDPadKey.down),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: part(OmniDPadKey.left),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: part(OmniDPadKey.right),
            ),
            part(OmniDPadKey.ok),
            if (corner != null)
              Align(alignment: Alignment.bottomRight, child: corner),
          ],
        ),
      ),
    );
  }
}

/// Keys in rows of [columns], [OmniTarget.spacing] apart, every key in a
/// row the same width.
class OmniRemoteKeyGrid extends StatelessWidget {
  const OmniRemoteKeyGrid({
    super.key,
    required this.columns,
    required this.children,
  });

  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var r = 0; r * columns < children.length; r++) ...[
        if (r > 0) const SizedBox(height: OmniTarget.spacing),
        Row(
          children: [
            for (var c = 0; c < columns; c++) ...[
              if (c > 0) const SizedBox(width: OmniTarget.spacing),
              Expanded(
                child: r * columns + c < children.length
                    ? children[r * columns + c]
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ],
    ],
  );
}
