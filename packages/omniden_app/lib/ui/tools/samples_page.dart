import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show MakerCap;

import '../../tools/samples/sample_index.dart';
import '../../state/maker_support.dart';
import '../../state/providers.dart' show devicesProvider;
import '../boards/board_maps.dart';
import '../design/design.dart';
import '../make/make_screen.dart' show boardsIn, lastBoardProvider;
import '../simulator/sample_simulator.dart';
import 'sample_flash.dart';
import 'terminal_screen.dart' show copyText;
import 'tool_providers.dart';

/// The sample programs: search them, read what each needs and how to wire
/// it, see its code, and put it on a board.
class SamplesPage extends ConsumerStatefulWidget {
  const SamplesPage({super.key, this.initialQuery = ''});

  /// What the search starts with, such as "motion" from a part's page.
  final String initialQuery;

  @override
  ConsumerState<SamplesPage> createState() => _SamplesPageState();
}

class _SamplesPageState extends ConsumerState<SamplesPage> {
  late final _query = TextEditingController(text: widget.initialQuery);
  String? _category;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final samples = ref.watch(samplesProvider);
    final all = samples.value ?? const <Sample>[];
    final shown = [
      for (final s in all)
        if ((_category == null || s.category == _category) &&
            s.matches(_query.text))
          s,
    ];
    return ListPage.builder(
      title: 'Sample programs',
      search: OmniSearchField(
        fieldKey: const ValueKey('samples-search'),
        controller: _query,
        onChanged: (_) => setState(() {}),
        hint: 'Search, like temperature or relay',
      ),
      filters: OmniChipRow(
        children: [
          for (final c in [null, ...sampleCategories(all)])
            OmniFilterChip(
              key: ValueKey('samples-cat-${c ?? 'all'}'),
              label: c ?? 'All',
              count: c == null
                  ? all.length
                  : all.where((s) => s.category == c).length,
              selected: _category == c,
              onTap: () => setState(() => _category = c),
            ),
        ],
      ),
      state: OmniLoad.of(
        samples,
        isEmpty: (_) => shown.isEmpty,
        error: 'The samples did not load.',
      ),
      empty: const OmniEmptyState(
        key: ValueKey('samples-none'),
        icon: OmniIcons.search,
        title: 'Nothing matches',
        compact: true,
      ),
      itemCount: shown.length,
      itemBuilder: (context, i) {
        final s = shown[i];
        return OmniListRow(
          key: ValueKey('sample-${s.id}'),
          icon: _iconOf(s.category),
          title: s.title,
          subtitle: s.summary,
          chevron: true,
          divider: i < shown.length - 1,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SamplePage(sample: s)),
          ),
        );
      },
    );
  }
}

IconData _iconOf(String category) => switch (category) {
  'Sensors' => OmniIcons.sensor,
  'Outputs' => OmniIcons.light,
  'Displays' => OmniIcons.screen,
  'Wireless' => OmniIcons.wifi,
  'Power' => OmniIcons.power,
  _ => OmniIcons.board,
};

/// One sample: what it does, its parts and libraries, the wiring for the
/// chosen board, its code, and Install on board.
class SamplePage extends ConsumerStatefulWidget {
  const SamplePage({
    super.key,
    required this.sample,
    this.simulate = false,
    this.fullScreen = false,
  });

  final Sample sample;

  /// Opens the simulator running, and full screen, as a link asks.
  final bool simulate;
  final bool fullScreen;

  @override
  ConsumerState<SamplePage> createState() => _SamplePageState();
}

class _SamplePageState extends ConsumerState<SamplePage> {
  late var _board = defaultSampleBoard(widget.sample, _yours());

  /// The chip of the board the page opened on, scrolled into view, as it
  /// can sit past the edge of the row.
  final _chosenChip = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _chosenChip.currentContext;
      if (!mounted || chip == null || !chip.mounted) return;
      // Only the row scrolls, not the page round it.
      final box = chip.findRenderObject();
      final row = Scrollable.maybeOf(chip);
      if (box != null && row != null && row.position.axis == Axis.horizontal) {
        unawaited(row.position.ensureVisible(box, alignment: 0.5));
      }
    });
  }

  /// The user's boards as sample boards, the one used last first.
  List<String> _yours() {
    final boards = boardsIn(ref.read(devicesProvider).value ?? const []);
    final last = ref.read(lastBoardProvider);
    boards.sort((a, b) => (b.id == last ? 1 : 0) - (a.id == last ? 1 : 0));
    return [for (final d in boards) ?sampleBoardOf(d.json)];
  }

  Sample get _s => widget.sample;

  @override
  Widget build(BuildContext context) {
    final wires = _s.wiring[_board] ?? const [];
    final map = boardMapFor(_board);
    final libraries = _s.librariesFor(_board);
    // The sample goes on with Omni Den's flasher, or, on a computer, built
    // and uploaded with arduino-cli: the engine answers both.
    final support = supportOf(ref, (board: _board, target: null));
    final flashWhy = support.whyNot(MakerCap.flash);
    final canFlash = flashWhy == null || support.can(MakerCap.build);
    return DetailPage(
      title: _s.title,
      // The title is the page's own, so the hero says which board the
      // page is for and whether it runs here.
      hero: OmniHeroCard(
        key: const ValueKey('sample-hero'),
        title: sampleBoards[_board]?.name ?? _board,
        subtitle: simulates(_board)
            ? 'Runs in the simulator below'
            : 'Install it on the board to run it',
        tone: HeroTone.plain,
      ),
      bottom: OmniActionBar(
        secondary: OmniButton.ghost(
          key: const ValueKey('sample-code'),
          label: 'See the code',
          icon: OmniIcons.terminal,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SampleCodePage(sample: _s)),
          ),
        ),
        primary: OmniButton(
          key: const ValueKey('sample-flash'),
          label: 'Install on board',
          icon: OmniIcons.upload,
          why: canFlash ? null : flashWhy,
          onPressed: canFlash
              ? () => showSampleFlashSheet(context, sample: _s, board: _board)
              : null,
        ),
        missing: canFlash ? null : flashWhy,
      ),
      children: (context) => [
        OmniSection(
          children: [
            Text(
              _s.about,
              style: OmniText.bodyLarge.copyWith(
                color: OmniPalette.of(context).text,
              ),
            ),
          ],
        ),
        OmniSection(
          title: 'Board',
          children: [
            OmniChipRow(
              children: [
                for (final b in _s.boards)
                  KeyedSubtree(
                    key: _board == b ? _chosenChip : null,
                    child: OmniFilterChip(
                      key: ValueKey('sample-board-$b'),
                      label: sampleBoards[b]?.name ?? b,
                      selected: _board == b,
                      onTap: () => setState(() => _board = b),
                    ),
                  ),
              ],
            ),
            if (_s.wifi)
              OmniBanner.info(
                'Put your Wi-Fi name and password at the top of the code '
                'before it is built. The ready-built copy has none, so it '
                'only prints that it cannot join.',
                key: const ValueKey('sample-wifi-note'),
              ),
          ],
        ),
        OmniSection(
          title: 'Simulator',
          children: [
            SampleSimulator(
              sample: _s,
              board: _board,
              start: widget.simulate,
              fullScreen: widget.fullScreen,
            ),
          ],
        ),
        OmniSection(
          title: 'Parts',
          children: [
            if (_s.parts.isEmpty)
              Text(
                'Nothing but the board.',
                style: OmniText.captionOf(context),
              ),
            for (final p in _s.parts)
              OmniListRow(title: p, icon: partIconOf(p), divider: false),
          ],
        ),
        OmniSection(
          title: 'Wiring on the ${sampleBoards[_board]?.name ?? _board}',
          children: [
            if (wires.isEmpty)
              Text(
                'No wires: it uses what is on the board.',
                style: OmniText.captionOf(context),
              ),
            for (final (i, w) in wires.indexed)
              OmniListRow(
                key: ValueKey('sample-wire-$i'),
                title: w.part,
                subtitle: 'to ${wirePlace(map, w)}',
                divider: i < wires.length - 1,
              ),
          ],
        ),
        OmniSection(
          title: 'Libraries',
          children: [
            if (libraries.isEmpty)
              Text(
                'None beyond what comes with the board.',
                style: OmniText.captionOf(context),
              ),
            for (final l in libraries)
              OmniListRow(
                title: l.name,
                subtitle: 'Version ${l.version}',
                divider: false,
              ),
          ],
        ),
      ],
    );
  }
}

/// The icon of a sample's part, by what the part is ("A DHT22 sensor"
/// is a sensor, "A 220 ohm resistor" a small part), checked in order so
/// "a supply for bigger servos" is power and "an LDR" a sensor.
IconData partIconOf(String part) {
  final p = part.toLowerCase();
  for (final (words, icon) in _partIcons) {
    if (words.any(p.contains)) return icon;
  }
  return OmniIcons.handyman;
}

const _partIcons = <(List<String>, IconData)>[
  (['supply', 'cell', 'regulator'], OmniIcons.power),
  (
    [
      'sensor', 'probe', 'pir', 'radar', 'ldr', 'bme280', 'ultrasonic', //
      'encoder',
    ],
    OmniIcons.sensor,
  ),
  (['oled', 'lcd', 'display'], OmniIcons.screen),
  (['led', 'strip'], OmniIcons.light),
  (['button', 'switch', 'contact'], Symbols.radio_button_checked_rounded),
  (['relay'], Symbols.toggle_on_rounded),
  (['servo'], Symbols.rotate_right_rounded),
  (['buzzer'], Symbols.volume_up_rounded),
  (
    [
      'receiver', 'transmitter', 'antenna', 'nfc', 'sim', 'mhz', //
    ],
    OmniIcons.wifi,
  ),
  (['resistor', 'capacitor', 'transistor', 'shifter'], Symbols.memory_rounded),
  (['magnet'], Symbols.adjust_rounded),
];

/// Where a wire goes, in the board's own words: "left pin 11 (IO27)",
/// "pin 36 (3V3)", or the pin name when the board has no drawing.
String wirePlace(BoardMap? map, SampleWire w) {
  if (map == null) {
    return w.gpio != null ? 'GPIO ${w.gpio}' : _powerWords(w.power);
  }
  if (w.gpio case final gpio?) {
    final at = map.pinForGpio(gpio);
    return at == null ? 'GPIO $gpio' : map.place(at);
  }
  final use = switch (w.power) {
    'gnd' => HeaderUse.ground,
    '3v3' => HeaderUse.threeVolt,
    _ => HeaderUse.fiveVolt,
  };
  final at = map.pins.where((p) => p.$2.kind == use).firstOrNull;
  return at == null ? _powerWords(w.power) : map.place(at);
}

String _powerWords(String? power) => switch (power) {
  'gnd' => 'GND',
  '3v3' => '3.3 V',
  _ => '5 V',
};

/// A sample's whole source, to read, copy or share.
class SampleCodePage extends ConsumerWidget {
  const SampleCodePage({super.key, required this.sample});

  final Sample sample;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(_sourceProvider(sample.asset));
    return ListPage.custom(
      title: '${sample.id}.ino',
      actions: [
        OmniIconAction(
          key: const ValueKey('code-copy'),
          icon: Symbols.content_copy_rounded,
          label: 'Copy the code',
          onPressed: source.value == null
              ? null
              : () => copyText(context, source.value!, 'The code'),
        ),
        OmniIconAction(
          key: const ValueKey('code-share'),
          icon: Symbols.share_rounded,
          label: 'Share the code',
          onPressed: source.value == null
              ? null
              : () => ref.read(shareTextProvider)(
                  source.value!,
                  '${sample.id}.ino',
                ),
        ),
      ],
      state: OmniLoad.of(source, error: 'The code did not load.'),
      body: (context, padding) => SingleChildScrollView(
        padding: padding,
        child: SelectableText(
          source.value ?? '',
          key: const ValueKey('code-text'),
          style: OmniText.bodySmall.copyWith(
            fontFamily: 'monospace',
            fontFamilyFallback: const ['Menlo', 'Consolas', 'Roboto Mono'],
          ),
        ),
      ),
    );
  }
}

final _sourceProvider = FutureProvider.family<String, String>(
  (ref, asset) => ref.read(sampleBundleProvider).loadString(asset),
);
