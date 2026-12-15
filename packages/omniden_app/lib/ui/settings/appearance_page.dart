import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/appearance.dart';
import '../design/design.dart';

/// Settings, Appearance: light, dark or as the phone is set, Omni Den's
/// teal or the wallpaper's colours, and pure black. The app recolours as
/// soon as a choice is made, and the choice stays on this phone.
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  /// How Settings sums the setting up.
  static String summary(Appearance a) => [
    ?switch (a.theme) {
      ThemeChoice.system => null,
      ThemeChoice.light => 'Light',
      ThemeChoice.dark => 'Dark',
    },
    switch (a.colours) {
      ColourSource.teal => 'Teal',
      ColourSource.wallpaper => 'Wallpaper colours',
    },
    if (a.pureBlack) 'pure black',
  ].join(' · ');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance =
        ref.watch(appearanceProvider).value ?? const Appearance();
    final wallpaper = appearance.colours == ColourSource.wallpaper
        ? ref.watch(wallpaperSchemeProvider)
        : null;
    final notifier = ref.read(appearanceProvider.notifier);
    void pick(ColourSource source) =>
        notifier.change(appearance.copyWith(colours: source));
    Widget theme(ThemeChoice choice, IconData icon, String title, String sub) =>
        _Choice(
          key: ValueKey('appearance-theme-${choice.name}'),
          title: title,
          subtitle: sub,
          icon: icon,
          selected: appearance.theme == choice,
          onTap: () => notifier.change(appearance.copyWith(theme: choice)),
        );
    return FormPage.instant(
      title: 'Appearance',
      children: (context) => [
        OmniSection(
          title: 'Theme',
          children: [
            OmniListGroup(
              children: [
                theme(
                  ThemeChoice.system,
                  OmniIcons.themeSystem,
                  'System',
                  'Light or dark, as your phone is set',
                ),
                theme(
                  ThemeChoice.light,
                  OmniIcons.themeLight,
                  'Light',
                  'Light screens all the time',
                ),
                theme(
                  ThemeChoice.dark,
                  OmniIcons.themeDark,
                  'Dark',
                  'Dark screens all the time',
                ),
              ],
            ),
          ],
        ),
        OmniSection(
          title: 'Colours',
          children: [
            OmniListGroup(
              children: [
                _Choice(
                  key: const ValueKey('appearance-teal'),
                  title: 'Teal',
                  subtitle: 'The Omni Den colours',
                  icon: OmniIcons.color,
                  swatch: OmniPalette.of(context).accent,
                  onSwatch: OmniPalette.of(context).onAccent,
                  selected: appearance.colours == ColourSource.teal,
                  onTap: () => pick(ColourSource.teal),
                ),
                _Choice(
                  key: const ValueKey('appearance-wallpaper'),
                  title: 'Wallpaper colours',
                  subtitle: switch (wallpaper) {
                    AsyncData(value: null) =>
                      'This phone does not share its wallpaper colours, so '
                          'Omni Den stays teal. It needs Android 12 or later.',
                    _ =>
                      'Picks up the colours of your phone\'s wallpaper, so '
                          'Omni Den matches the rest of your phone',
                  },
                  icon: OmniIcons.color,
                  swatch: wallpaper?.value?.primary,
                  onSwatch: wallpaper?.value?.onPrimary,
                  selected: appearance.colours == ColourSource.wallpaper,
                  onTap: () => pick(ColourSource.wallpaper),
                ),
              ],
            ),
          ],
        ),
        OmniSection(
          title: 'Background',
          children: [
            OmniListGroup(
              children: [
                OmniSwitchRow(
                  key: const ValueKey('appearance-pure-black'),
                  switchKey: const ValueKey('appearance-pure-black-switch'),
                  icon: OmniIcons.screen,
                  title: 'Pure black',
                  subtitle: _pureBlackWords,
                  subtitleLines: 3,
                  value: appearance.pureBlack,
                  onChanged: (v) =>
                      notifier.change(appearance.copyWith(pureBlack: v)),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

const _pureBlackWords =
    'Fully black screens in the dark theme. On many phones this saves '
    'battery';

/// One choice: its [icon] in the icon box (filled with the [swatch] of a
/// colour choice), the words, and a tick when chosen.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.icon,
    this.swatch,
    this.onSwatch,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final IconData icon;
  final Color? swatch;
  final Color? onSwatch;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: OmniListRow(
        title: title,
        subtitle: subtitle,
        subtitleLines: 3,
        semanticLabel: '$title. $subtitle',
        icon: icon,
        iconBackground: swatch,
        iconForeground: swatch == null ? null : onSwatch,
        trailing: selected
            ? Icon(OmniIcons.check, color: palette.accent)
            : const SizedBox(width: OmniIconSize.standard),
        onTap: onTap,
      ),
    );
  }
}
