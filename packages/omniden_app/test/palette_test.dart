import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/slider.dart' show OmniLabelledSlider;
import 'package:omniden_app/ui/theme.dart';

void main() {
  test('the app theme stays dark, and a light one can be built', () {
    final dark = omniTheme();
    expect(dark.colorScheme.brightness, Brightness.dark);
    expect(dark.extension<OmniPalette>(), same(OmniPalette.teal));

    final light = omniTheme(brightness: Brightness.light);
    expect(light.colorScheme.brightness, Brightness.light);
    expect(light.extension<OmniPalette>(), same(OmniPalette.tealLight));
    expect(light.colorScheme.surface, const Color(0xFFEEF2F1));
    expect(light.textTheme.bodyMedium!.color, OmniPalette.tealLight.text);
  });

  for (final (name, p) in [
    ('dark', OmniPalette.teal),
    ('light', OmniPalette.tealLight),
  ]) {
    test('$name text and step colours read at AA on their surfaces', () {
      final pairs = <(Color, Color)>[
        (p.text, p.background),
        (p.text, p.card),
        (p.muted, p.card),
        (p.onAccent, p.accent),
        (p.onAccentSoft, p.accentSoft),
        (p.trigger, p.triggerSoft),
        (p.condition, p.conditionSoft),
        (p.bad, p.badSoft),
        (p.warn, p.warnSoft),
        (p.info, p.infoSoft),
        (p.onSliderFill, p.sliderFill),
      ];
      for (final (fg, bg) in pairs) {
        expect(
          contrastRatio(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason: '$fg on $bg',
        );
      }
    });
  }

  for (final (name, p) in [
    ('dark', OmniPalette.teal),
    ('light', OmniPalette.tealLight),
  ]) {
    test('$name lit tiles and heroes, the accent and the control edges keep '
        'their contrast', () {
      final text = <(Color, Color)>[
        // A lit tile and a lit hero: a warm light's and the accent's.
        (p.text, p.lit(LightWhite.warm)),
        (p.text, p.lit()),
        // The solid circle of a lit tile and its ink.
        (LightWhite.onWarm, LightWhite.warm),
        (p.onAccent, p.accent),
        // The accent as text and marks on the page and on a card.
        (p.accent, p.background),
        (p.accent, p.card),
        // A quiet circle on a card, and its glyph.
        (p.muted, p.raised),
        (p.text, p.raised),
        (p.warn, p.card),
        (p.onAccentSoft, p.accentSoft),
      ];
      for (final (fg, bg) in text) {
        expect(
          contrastRatio(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason: '$fg on $bg',
        );
      }
      // Control edges: a field, a chip, the segmented track, a switch off.
      for (final bg in [p.background, p.card, p.highest]) {
        expect(
          contrastRatio(p.outline, bg),
          greaterThanOrEqualTo(3),
          reason: 'outline on $bg',
        );
      }
      // The slider handle on its flat fill and on both ends of warmth.
      final flat = OmniLabelledSlider.handleColourOf(p);
      expect(contrastRatio(flat, p.sliderFill), greaterThanOrEqualTo(3));
      final warm = OmniLabelledSlider.handleColourOf(
        p,
        gradient: LightWhite.kelvin,
      );
      for (final end in [LightWhite.warm, LightWhite.cool]) {
        expect(contrastRatio(warm, end), greaterThanOrEqualTo(3));
      }
    });
  }

  test('dark takes the softer accent everywhere (Decision 14)', () {
    const p = OmniPalette.teal;
    expect(p.accent, const Color(0xFF5FD9C6));
    expect(contrastRatio(p.accent, p.background), greaterThan(11));
    expect(contrastRatio(p.accent, p.card), greaterThan(9.5));
    expect(contrastRatio(p.onAccent, p.accent), greaterThan(7.5));
  });

  test('white reads at AA on every automation card colour', () {
    expect(OmniCardColors.all, hasLength(8));
    for (final c in OmniCardColors.all) {
      expect(
        contrastRatio(OmniCardColors.onCard, c),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('text styles carry no colour of their own', () {
    for (final s in [
      OmniText.body,
      OmniText.bodySmall,
      OmniText.bodyStrong,
      OmniText.largeTitle,
      OmniText.section,
      OmniText.cardTitle,
      OmniText.reading,
      OmniText.step,
      OmniText.button,
    ]) {
      expect(s.color, isNull);
    }
  });
}
