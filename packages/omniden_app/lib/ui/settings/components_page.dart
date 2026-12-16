import 'package:flutter/material.dart';

import '../design/design.dart';
import '../theme.dart';

/// The catalogue on its own page, for its link
/// (`/settings/developer/components`).
class ComponentsPage extends StatelessWidget {
  const ComponentsPage({super.key});

  @override
  Widget build(BuildContext context) => ListPage.custom(
    title: 'Components',
    body: (context, padding) => ComponentsCatalogue(padding: padding),
  );
}

/// One entry of the catalogue: a component, the tokens it reads, and its
/// variants.
class _Entry {
  const _Entry(this.name, this.tokens, this.build);

  final String name;
  final String tokens;
  final List<Widget> Function(BuildContext context) build;
}

/// The text sizes and widths the catalogue can be drawn at.
const catalogueScales = [1.0, 1.3, 2.0];
const catalogueWidths = {
  OmniWidth.compact: 360.0,
  OmniWidth.medium: 600.0,
  OmniWidth.expanded: 840.0,
};

/// Settings, For developers, Developer, Components
/// (docs/design/ui-system-design.md, The component catalogue page): every
/// design component in each variant, twice side by side, under the light
/// theme and the dark one, with the tokens each reads. A token change can
/// be checked here by eye before it reaches a screen, and the goldens of
/// this page show it as one image diff.
class ComponentsCatalogue extends StatefulWidget {
  const ComponentsCatalogue({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsets padding;

  @override
  State<ComponentsCatalogue> createState() => _ComponentsCatalogueState();
}

class _ComponentsCatalogueState extends State<ComponentsCatalogue> {
  var _scale = 1.0;
  var _width = OmniWidth.compact;

  @override
  Widget build(BuildContext context) => ListView(
    key: const ValueKey('components-catalogue'),
    padding: widget.padding,
    children: [
      CatalogueControls(
        scale: _scale,
        width: _width,
        onScale: (s) => setState(() => _scale = s),
        onWidth: (w) => setState(() => _width = w),
      ),
      CatalogueBody(scale: _scale, width: _width),
    ],
  );
}

/// The text size and width switches at the top of the catalogue.
class CatalogueControls extends StatelessWidget {
  const CatalogueControls({
    super.key,
    required this.scale,
    required this.width,
    required this.onScale,
    required this.onWidth,
  });

  final double scale;
  final OmniWidth width;
  final ValueChanged<double> onScale;
  final ValueChanged<OmniWidth> onWidth;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const OmniSectionHeader('Text size'),
      OmniSegmented<double>(
        key: const ValueKey('components-scale'),
        segments: [
          for (final s in catalogueScales)
            OmniSegment(s, '${(s * 100).round()}%'),
        ],
        selected: scale,
        onChanged: onScale,
      ),
      const OmniSectionHeader('Width'),
      OmniSegmented<OmniWidth>(
        key: const ValueKey('components-width'),
        segments: [
          for (final w in catalogueWidths.keys)
            OmniSegment(w, switch (w) {
              OmniWidth.compact => 'Phone',
              OmniWidth.medium => 'Medium',
              _ => 'Expanded',
            }),
        ],
        selected: width,
        onChanged: onWidth,
      ),
    ],
  );
}

/// Every entry, each drawn in the light and the dark theme side by side
/// at [width]'s size and [scale] text.
class CatalogueBody extends StatelessWidget {
  const CatalogueBody({
    super.key,
    this.scale = 1,
    this.width = OmniWidth.compact,
  });

  final double scale;
  final OmniWidth width;

  @override
  Widget build(BuildContext context) {
    final pane = catalogueWidths[width] ?? 360;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in _entries) ...[
          const SizedBox(height: OmniGap.section),
          Text(e.name, style: OmniText.heading),
          const SizedBox(height: OmniGap.text),
          Text(e.tokens, style: OmniText.captionOf(context)),
          const SizedBox(height: OmniGap.header),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, b) in Brightness.values.reversed.indexed) ...[
                  if (i > 0) const SizedBox(width: OmniGap.item),
                  _Pane(
                    key: ValueKey('components-${e.name}-${b.name}'),
                    brightness: b,
                    width: pane,
                    scale: scale,
                    children: e.build,
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// One entry under one theme.
class _Pane extends StatelessWidget {
  const _Pane({
    super.key,
    required this.brightness,
    required this.width,
    required this.scale,
    required this.children,
  });

  final Brightness brightness;
  final double width;
  final double scale;
  final List<Widget> Function(BuildContext context) children;

  @override
  Widget build(BuildContext context) {
    final theme = omniTheme(brightness: brightness);
    final palette = theme.extension<OmniPalette>()!;
    return Theme(
      data: theme,
      child: MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: Container(
          width: width,
          padding: OmniInset.card,
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(OmniRadii.card),
            border: Border.all(color: palette.outlineVariant),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: DefaultTextStyle.merge(
              style: OmniText.bodyLarge.copyWith(color: palette.text),
              child: Builder(
                builder: (context) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: omniFlow(context, children(context)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _none() {}

final _entries = <_Entry>[
  _Entry(
    'OmniSection and OmniSectionHeader',
    'heading, label, OmniGap.section above, OmniGap.header below, '
        'OmniTarget.min',
    (_) => [
      const OmniSection(
        title: 'Plain',
        children: [OmniCard(child: Text('A block'))],
      ),
      const OmniSection(
        title: 'With an action',
        actionLabel: 'Edit',
        onAction: _none,
        children: [OmniCard(child: Text('A block'))],
      ),
      const OmniSection(
        title: 'With a count',
        count: '3',
        children: [OmniCard(child: Text('A block'))],
      ),
    ],
  ),
  _Entry(
    'OmniListRow',
    'bodyLarge, bodyMedium, OmniIconSize.standard, outlineVariant divider, '
        'accentSoft selected',
    (_) => [
      OmniListGroup.collection(
        children: [
          const OmniListRow(icon: OmniIcons.light, title: 'One line'),
          const OmniListRow(
            icon: OmniIcons.light,
            title: 'Two lines',
            subtitle: 'Not answering since 3 Dec 4:05, on another Wi-Fi',
            chevron: true,
          ),
          const OmniListRow(
            icon: OmniIcons.tv,
            title: 'With a value',
            value: '60%',
          ),
          const OmniListRow(
            icon: OmniIcons.plug,
            title: 'With a status',
            subtitle: 'Not answering',
            dot: StatusKind.offline,
          ),
          const OmniListRow(
            icon: OmniIcons.room,
            title: 'Selected',
            selected: true,
            chevron: true,
          ),
          const OmniListRow(
            icon: OmniIcons.room,
            title: 'Disabled',
            enabled: false,
          ),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniListGroup',
    'card, OmniRadii.card, OmniInset.row; no divider after the last row',
    (_) => [
      const OmniListGroup(
        children: [
          OmniListRow(icon: OmniIcons.room, title: 'Rooms', chevron: true),
          OmniListRow(icon: OmniIcons.place, title: 'Places', chevron: true),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniSwitchRow',
    'OmniListRow with a switch, outline when off',
    (_) => [
      OmniListGroup(
        children: [
          OmniSwitchRow(
            icon: OmniIcons.notifications,
            title: 'On',
            subtitle: 'Applies at once',
            value: true,
            onChanged: (_) {},
          ),
          OmniSwitchRow(
            icon: OmniIcons.notifications,
            title: 'Off',
            value: false,
            onChanged: (_) {},
          ),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniCard',
    'card, OmniInset.card, OmniRadii.card',
    (_) => [
      const OmniCard(title: 'Plain', child: Text('Mixed content')),
      OmniCard(title: 'Tappable', onTap: () {}, child: const Text('Opens')),
      const OmniCard(title: 'Highlighted', highlighted: true),
    ],
  ),
  _Entry(
    'OmniHeroCard',
    'reading, bodyMedium, OmniPalette.lit, OmniRadii.hero, OmniTarget.power',
    (_) => [
      OmniHeroCard(
        title: 'On · 60%',
        subtitle: 'Study',
        trailing: OmniPowerButton(on: true, onPressed: () {}),
      ),
      const OmniHeroCard(
        title: '24.5 °C',
        subtitle: 'Last 24 h',
        tone: HeroTone.plain,
      ),
      const OmniHeroCard(
        title: 'Scan the tag',
        subtitle: 'Hold it to the back of the phone',
        icon: OmniIcons.tag,
        centered: true,
      ),
    ],
  ),
  _Entry(
    'OmniProblem',
    'hero problem tone, one primary, a row group of other fixes',
    (_) => [
      OmniProblem(
        title: 'Not answering',
        cause: 'It may be switched off at the wall, or on another Wi-Fi',
        actionLabel: 'Try again',
        onAction: () {},
        fixes: const [
          OmniListRow(
            icon: OmniIcons.wifi,
            title: 'Find it on the network',
            subtitle: 'If its address changed',
            chevron: true,
          ),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniTile',
    'bodyStrong, bodyMedium, OmniPalette.lit, OmniRadii.tile, OmniGap.grid',
    (_) => [
      Row(
        children: [
          Expanded(
            child: OmniTile(
              icon: OmniIcons.light,
              name: 'Desk lamp',
              state: 'On · 80%',
              on: true,
              onTap: () {},
            ),
          ),
          const SizedBox(width: OmniGap.item),
          Expanded(
            child: OmniTile(
              icon: OmniIcons.light,
              name: 'Hall bulb',
              state: 'Not answering',
              offline: true,
              onTap: () {},
            ),
          ),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniAutomationRow',
    'bodyStrong, bodyMedium, OmniIconSize.box, OmniTarget.min, warn',
    (_) => [
      OmniListGroup(
        children: [
          OmniAutomationRow(
            icon: OmniIcons.automations,
            color: OmniCardColors.teal,
            name: 'At 7 pm turn on the desk lamp',
            summary: const Text('At 7:00 PM'),
            trailing: Switch(value: true, onChanged: (_) {}),
          ),
          OmniAutomationRow(
            icon: OmniIcons.sun,
            color: OmniCardColors.orange,
            name: 'Hall light on at sunset',
            problem: "Off. Needs the home's location",
            trailing: Switch(value: false, onChanged: (_) {}),
          ),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniDisclosure',
    'bodyStrong, bodyMedium, OmniIconSize.standard, OmniMotion.expand',
    (_) => [
      const OmniDisclosure(
        icon: OmniIcons.history,
        title: 'Closed',
        summary: '5 changes today',
        storageId: 'catalogue-closed',
        children: [Text('Inside')],
      ),
      const OmniDisclosure(
        icon: OmniIcons.tune,
        title: 'Open',
        summary: 'Room, name and Remove',
        initiallyOpen: true,
        storageId: 'catalogue-open',
        children: [
          OmniListRow(icon: OmniIcons.room, title: 'Room', chevron: true),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniButton and OmniActionBar',
    'button, OmniTarget.primary, OmniInset.button, outline',
    (_) => [
      OmniButton(label: 'Primary', onPressed: () {}),
      OmniButton.ghost(label: 'Ghost', onPressed: () {}),
      OmniButton.danger(label: 'Remove', onPressed: () {}),
      OmniButton.destructive(label: 'Delete', onPressed: () {}),
      const OmniButton(label: 'Disabled', onPressed: null),
      OmniActionBar(
        missing: 'Pick a room first.',
        secondary: OmniButton.ghost(label: 'Test run', onPressed: () {}),
        primary: const OmniButton(label: 'Save', onPressed: null),
      ),
    ],
  ),
  _Entry(
    'OmniIconAction',
    'OmniIconSize.standard, OmniTarget.min, muted',
    (_) => [
      Row(
        children: [
          OmniIconAction(
            icon: OmniIcons.search,
            label: 'Search',
            onPressed: () {},
          ),
          OmniIconAction(
            icon: OmniIcons.star,
            label: 'Favourite',
            selected: true,
            onPressed: () {},
          ),
          OmniIconAction(
            icon: OmniIcons.notifications,
            label: 'What needs you, 4',
            badge: 4,
            onPressed: () {},
          ),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniTextField, OmniSearchField and OmniFormRow',
    'label, bodyLarge, bodyMedium, outline, OmniRadii.field, full search',
    (_) => [
      const OmniTextField(label: 'Name', hint: 'Desk lamp'),
      const OmniTextField(
        label: 'Brightness',
        kind: OmniFieldKind.number,
        unit: '%',
        helper: '10 to 100',
      ),
      const OmniTextField(
        label: 'Address',
        error: 'Four numbers with dots, like 192.168.1.40',
      ),
      const OmniTextField(label: 'Key', kind: OmniFieldKind.secret),
      const OmniSearchField(hint: 'Find a device'),
      OmniFormRow(label: 'Room', value: 'Study', onTap: () {}),
      OmniFormRow.stepper(
        label: 'Repeat',
        value: '3 times',
        onLess: () {},
        onMore: () {},
      ),
    ],
  ),
  _Entry(
    'Chips: OmniFilterChip, OmniStatusChip and OmniChipRow',
    'label, OmniInset.chip, accentSoft selected with a check',
    (_) => [
      OmniChipRow(
        children: [
          OmniFilterChip(label: 'All', count: 6, selected: true, onTap: () {}),
          OmniFilterChip(
            label: 'Needs you',
            count: 1,
            dot: StatusKind.warning,
            onTap: () {},
          ),
          OmniFilterChip(label: 'Lights', onTap: () {}),
          OmniFilterChip(label: 'Calls, messages', onTap: () {}),
          OmniFilterChip(label: 'Sensors', onTap: () {}),
        ],
      ),
      OmniChipRow.wraps(
        children: [
          for (final (i, d) in const [
            'Mon',
            'Tue',
            'Wed',
            'Thu',
            'Fri',
            'Sat',
            'Sun',
          ].indexed)
            OmniFilterChip(label: d, selected: i < 5, onTap: () {}),
        ],
      ),
      const Align(
        alignment: AlignmentDirectional.centerStart,
        child: OmniStatusChip(label: 'You are home', dot: StatusKind.online),
      ),
    ],
  ),
  _Entry(
    'OmniSegmented',
    'label, OmniInset.chip, outline track, accentSoft selected',
    (_) => [
      OmniSegmented<int>(
        segments: const [
          OmniSegment(0, 'By room'),
          OmniSegment(1, 'By type'),
          OmniSegment(2, 'Needs a look', count: 1),
        ],
        selected: 0,
        onChanged: (_) {},
      ),
    ],
  ),
  _Entry(
    'OmniBanner',
    'bodyMedium, OmniInset.card, OmniRadii.banner',
    (_) => [
      const OmniBanner.info('Nothing was sent.'),
      const OmniBanner.warning('One automation waits for your approval.'),
      OmniBanner.error(
        'Omni Den did not answer.',
        actionLabel: 'Try again',
        onAction: () {},
      ),
    ],
  ),
  _Entry(
    'OmniEmptyState and OmniErrorState',
    'OmniIconSize.feature, heading, bodyMedium',
    (_) => [
      const OmniEmptyState(
        icon: OmniIcons.devices,
        title: 'No devices yet',
        message: 'Add one, and it shows here.',
      ),
      const OmniEmptyState(
        icon: OmniIcons.search,
        title: 'Nothing matches',
        compact: true,
      ),
      OmniErrorState(message: 'It did not answer.', onRetry: () {}),
    ],
  ),
  _Entry(
    'Skeletons',
    'the shapes of the real rows, hero and tiles; raised bones',
    (_) => [
      const OmniListSkeleton(rows: 2),
      const OmniPageSkeleton(rows: 1),
      const OmniTileGridSkeleton(count: 2),
    ],
  ),
  _Entry(
    'OmniLabelledSlider, OmniProgressBar and OmniStepBar',
    'OmniTarget.min, label, bodyMedium, sliderFill',
    (_) => [
      OmniLabelledSlider(
        label: 'Brightness',
        value: 60,
        format: (v) => '${v.round()}%',
        onChangeEnd: (_) {},
      ),
      const OmniProgressBar(value: 0.4),
      const OmniStepBar(count: 4, current: 2),
    ],
  ),
  _Entry(
    'OmniRemoteKey and OmniDPad',
    'OmniTarget.primary, OmniTarget.dpad, OmniIconSize.standard, outline',
    (_) => [
      OmniDPad(onPress: (_, {long = false}) {}),
      OmniRemoteKeyGrid(
        columns: 3,
        children: [
          OmniRemoteKey(label: 'Back', icon: OmniIcons.back, onTap: () {}),
          OmniRemoteKey(label: 'Volume up', text: 'Vol +', onTap: () {}),
          OmniRemoteKey(
            label: 'Number pad',
            text: '123',
            selected: true,
            onTap: () {},
          ),
        ],
      ),
    ],
  ),
  _Entry(
    'OmniToolBar',
    'bar, OmniTarget.min, OmniGap.inline',
    (_) => [
      OmniToolBar(
        leading: const Text('Wiring'),
        children: [
          OmniIconAction(icon: OmniIcons.undo, label: 'Undo', onPressed: () {}),
          OmniIconAction(icon: OmniIcons.redo, label: 'Redo', onPressed: () {}),
          OmniIconAction(icon: OmniIcons.more, label: 'More', onPressed: () {}),
        ],
      ),
    ],
  ),
];
