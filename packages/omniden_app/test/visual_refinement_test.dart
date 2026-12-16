import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/theme.dart';

import 'home_redesign_test.dart' show pumpHome;
import 'home_devices_test.dart' show household;

/// The visual refinement (docs/design/ui-system-design.md, Visual
/// refinement): tiles, rows, the automation row, the slider and the hero.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.dark,
}) async {
  tester.view.physicalSize = const Size(1281, 2856);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(brightness: brightness),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(OmniSpace.lg),
          child: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    ),
  );
}

BoxDecoration _decorationOf(WidgetTester tester, Finder of) =>
    tester
            .widget<AnimatedContainer>(
              find
                  .descendant(of: of, matching: find.byType(AnimatedContainer))
                  .first,
            )
            .decoration!
        as BoxDecoration;

Color? _textColour(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

void main() {
  for (final brightness in Brightness.values) {
    final p = brightness == Brightness.dark
        ? OmniPalette.teal
        : OmniPalette.tealLight;

    group('tile, ${brightness.name}', () {
      testWidgets('on: its own colour in the card, its state in the body '
          'colour, a solid circle, 72 dp across', (tester) async {
        await _pump(
          tester,
          // Wide enough that the test font keeps each line on one line.
          const SizedBox(
            width: 300,
            child: OmniTile(
              key: ValueKey('t'),
              icon: OmniIcons.light,
              name: 'Desk lamp',
              state: 'On · 90%',
              on: true,
              tint: LightWhite.warm,
            ),
          ),
          brightness: brightness,
        );
        final tile = find.byKey(const ValueKey('t'));
        expect(tester.getSize(tile).height, OmniTile.minHeight);
        final fill = _decorationOf(tester, tile).color!;
        expect(fill, p.lit(LightWhite.warm));
        // The measured containers: #FFEDD9 in light, #3F372F in dark.
        expect(
          fill.toARGB32(),
          brightness == Brightness.light ? 0xFFFFEDD9 : 0xFF3F372F,
        );
        expect(_textColour(tester, 'On · 90%'), p.text);
        expect(contrastRatio(p.text, fill), greaterThanOrEqualTo(4.5));
        // Across: the circle on the left of the name, no chevron, no level
        // fill and no border.
        expect(
          tester.getCenter(find.byIcon(OmniIcons.light)).dx,
          lessThan(tester.getTopLeft(find.text('Desk lamp')).dx),
        );
        expect(find.byIcon(OmniIcons.chevron), findsNothing);
        expect(find.byType(FractionallySizedBox), findsNothing);
        expect(_decorationOf(tester, tile).border, isNull);
        expect(
          _decorationOf(tester, tile).borderRadius,
          BorderRadius.circular(20),
        );
        final circle =
            tester
                    .widget<AnimatedContainer>(
                      find
                          .ancestor(
                            of: find.byIcon(OmniIcons.light),
                            matching: find.byType(AnimatedContainer),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration;
        expect(circle.color, LightWhite.warm);
        expect(
          tester.widget<Icon>(find.byIcon(OmniIcons.light)).color,
          LightWhite.onWarm,
        );
      });

      testWidgets('on with no colour of its own takes the accent', (
        tester,
      ) async {
        await _pump(
          tester,
          const SizedBox(
            width: 190,
            child: OmniTile(
              key: ValueKey('t'),
              icon: OmniIcons.tv,
              name: 'Living room TV',
              state: 'On · vol 5',
              on: true,
            ),
          ),
          brightness: brightness,
        );
        final fill = _decorationOf(tester, find.byKey(const ValueKey('t')));
        expect(fill.color, p.lit());
        expect(
          tester.widget<Icon>(find.byIcon(OmniIcons.tv)).color,
          p.onAccent,
        );
      });

      testWidgets('off: the card, a quiet circle, the state in muted', (
        tester,
      ) async {
        await _pump(
          tester,
          const SizedBox(
            width: 190,
            child: OmniTile(
              key: ValueKey('t'),
              icon: OmniIcons.light,
              name: 'Hall light',
              state: 'Off',
            ),
          ),
          brightness: brightness,
        );
        final fill = _decorationOf(tester, find.byKey(const ValueKey('t')));
        expect(fill.color, p.card);
        expect(_textColour(tester, 'Off'), p.muted);
        expect(_textColour(tester, 'Hall light'), p.text);
        expect(
          tester.widget<Icon>(find.byIcon(OmniIcons.light)).color,
          p.muted,
        );
        expect(find.byIcon(OmniIcons.notAnswering), findsNothing);
      });

      testWidgets('not answering: like off, with a 16 dp link-off glyph and '
          'never red', (tester) async {
        await _pump(
          tester,
          const SizedBox(
            width: 190,
            child: OmniTile(
              key: ValueKey('t'),
              icon: OmniIcons.light,
              name: 'Hall light',
              state: 'Not answering',
              on: true,
              offline: true,
            ),
          ),
          brightness: brightness,
        );
        final fill = _decorationOf(tester, find.byKey(const ValueKey('t')));
        expect(fill.color, p.card, reason: 'not lit while not answering');
        final glyph = tester.widget<Icon>(find.byIcon(OmniIcons.notAnswering));
        expect(glyph.size, OmniIconSize.inline);
        expect(glyph.color, p.muted);
        expect(_textColour(tester, 'Not answering'), p.muted);
        expect(_textColour(tester, 'Not answering'), isNot(p.bad));
        // The glyph comes before the words.
        expect(
          tester.getCenter(find.byIcon(OmniIcons.notAnswering)).dx,
          lessThan(tester.getTopLeft(find.text('Not answering')).dx),
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    });

    testWidgets(
      'a list row leads with a bare 24 dp glyph, ${brightness.name}',
      (tester) async {
        await _pump(
          tester,
          const SizedBox(
            width: 395,
            child: OmniListGroup(
              children: [
                OmniListRow(
                  icon: OmniIcons.settings,
                  title: 'Appearance',
                  subtitle: 'Light, dark or the phone',
                ),
                OmniListRow(icon: OmniIcons.home, title: 'Rooms'),
              ],
            ),
          ),
          brightness: brightness,
        );
        final glyph = tester.widget<Icon>(find.byIcon(OmniIcons.settings));
        expect(glyph.size, OmniIconSize.standard);
        expect(glyph.color, p.muted);
        expect(find.byType(OmniIconBox), findsNothing);
        // The text starts 56 dp in from the card's edge, and the divider at
        // the text.
        final card = tester.getTopLeft(find.byType(OmniListGroup));
        expect(tester.getTopLeft(find.text('Appearance')).dx - card.dx, 56);
        final divider = tester.widget<Divider>(find.byType(Divider));
        expect(divider.indent, 56);
      },
    );

    testWidgets('an automation row keeps its colour only in its 40 dp '
        'circle, ${brightness.name}', (tester) async {
      await _pump(
        tester,
        const SizedBox(
          width: 395,
          child: OmniListGroup(
            children: [
              OmniAutomationRow(
                badgeKey: ValueKey('badge'),
                icon: OmniIcons.automations,
                color: OmniCardColors.teal,
                name: 'At 7 pm every day turn on the desk lamp',
                summary: Text('At 7:00 PM'),
              ),
              OmniAutomationRow(
                icon: OmniIcons.sun,
                color: OmniCardColors.orange,
                name: 'Hall light on at sunset',
                problem: "Off. Needs the home's location",
                problemKey: ValueKey('needs'),
              ),
            ],
          ),
        ),
        brightness: brightness,
      );
      final badge = tester.widget<OmniIconBox>(
        find.byKey(const ValueKey('badge')),
      );
      expect(badge.background, OmniCardColors.teal);
      expect(badge.size, OmniIconSize.box);
      expect(
        tester.getSize(find.byKey(const ValueKey('badge'))),
        const Size.square(40),
      );
      final circle =
          tester
                  .widget<Container>(
                    find
                        .descendant(
                          of: find.byKey(const ValueKey('badge')),
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration;
      expect(circle.shape, BoxShape.circle);
      // The rest of the row is neutral: the group's card, the name in the
      // body colour.
      final group = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(OmniListGroup),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(group.color, p.card);
      expect(
        _textColour(tester, 'At 7 pm every day turn on the desk lamp'),
        p.text,
      );
      // What it needs is in the warning colour, with an icon.
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('needs'))).style?.color,
        p.warn,
      );
      expect(find.byIcon(OmniIcons.needs), findsOneWidget);
    });

    testWidgets('a slider has its label and value above its 48 dp track, '
        '${brightness.name}', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 395,
          child: OmniLabelledSlider(
            label: 'Warmth',
            value: 20,
            fill: LightWhite.kelvin,
            format: (v) => '${v.round()} K',
            onChangeEnd: (_) {},
          ),
        ),
        brightness: brightness,
      );
      final track = find.byKey(const ValueKey('slider-track'));
      expect(tester.getSize(track).height, 48);
      for (final words in ['Warmth', '20 K']) {
        expect(
          tester.getBottomLeft(find.text(words)).dy,
          lessThanOrEqualTo(tester.getTopLeft(track).dy),
          reason: '$words sits above the track, never on its fill',
        );
      }
      expect(_textColour(tester, 'Warmth'), p.text);
      expect(_textColour(tester, '20 K'), p.muted);
    });

    testWidgets('the hero is one flat fill, ${brightness.name}', (
      tester,
    ) async {
      await _pump(
        tester,
        SizedBox(
          width: 395,
          child: Column(
            children: [
              const OmniHeroCard(
                key: ValueKey('lit'),
                title: 'On · 90%',
                subtitle: 'Warm white 2700 K · Living room',
                tint: LightWhite.warm,
              ),
              const SizedBox(height: OmniSpace.lg),
              const OmniHeroCard(
                key: ValueKey('off'),
                title: 'Off',
                tone: HeroTone.plain,
              ),
            ],
          ),
        ),
        brightness: brightness,
      );
      final lit = _decorationOf(tester, find.byKey(const ValueKey('lit')));
      expect(lit.gradient, isNull);
      expect(lit.border, isNull);
      expect(lit.color, p.lit(LightWhite.warm));
      final off = _decorationOf(tester, find.byKey(const ValueKey('off')));
      expect(off.gradient, isNull);
      expect(off.color, p.card);
      // The reading is the loudest text, 32 at 500, and the subtitle on a
      // lit hero is in the body colour.
      final reading = tester.widget<Text>(find.text('On · 90%')).style!;
      expect(reading.fontSize, 32);
      expect(reading.fontWeight, FontWeight.w500);
      expect(_textColour(tester, 'Warm white 2700 K · Living room'), p.text);
    });
  }

  testWidgets('Home has no hero: the greeting is the title, under the '
      'header row', (tester) async {
    await pumpHome(tester, household());
    expect(find.byKey(const ValueKey('home-hero')), findsNothing);
    final greeting = find.byKey(const ValueKey('home-greeting'));
    expect(greeting, findsOneWidget);
    final style = tester.widget<Text>(greeting).style!;
    expect(style.fontSize, 28);
    expect(style.fontWeight, FontWeight.w500);
    expect(
      tester.getTopLeft(greeting).dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey('open-search'))).dy,
      ),
    );
    // No gradient anywhere on Home.
    for (final box in tester.widgetList<DecoratedBox>(
      find.byType(DecoratedBox),
    )) {
      final d = box.decoration;
      if (d is BoxDecoration) expect(d.gradient, isNull);
    }
  });
}
