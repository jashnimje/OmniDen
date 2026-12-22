/// The parts the simulator models, searchable and grouped by kind, as
/// tiles several to a row. A tap drops a part in the middle of the view,
/// already selected; a part can also be dragged out onto the bench.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../design/design.dart';

/// A part kind in the library: its group and the words a search matches.
class LibraryEntry {
  const LibraryEntry(this.kind, this.group, this.words, this.icon);

  final String kind;
  final String group;
  final String words;
  final IconData icon;

  /// The part's full name, for the tooltip, the screen reader and search.
  String get name => partKindById[kind]?.name ?? kind;

  /// The part's short name, which its tile shows.
  String get shortName => partKindById[kind]?.shortName ?? kind;
}

const libraryGroups = [
  'Lights',
  'Inputs',
  'Sensors',
  'Sound and motion',
  'Displays',
  'Passives',
  'Switching',
  'Wireless',
];

const libraryEntries = [
  LibraryEntry(
    'led',
    'Lights',
    'led light diode lamp',
    Symbols.lightbulb_rounded,
  ),
  LibraryEntry(
    'rgb_led',
    'Lights',
    'rgb led colour color light',
    Symbols.palette_rounded,
  ),
  LibraryEntry(
    'led_strip',
    'Lights',
    'led strip neopixel ws2812 addressable rgb',
    Symbols.gradient_rounded,
  ),
  LibraryEntry(
    'button',
    'Inputs',
    'button push switch press',
    Symbols.radio_button_checked_rounded,
  ),
  LibraryEntry(
    'knob',
    'Inputs',
    'knob potentiometer pot dial variable resistor',
    Symbols.tune_rounded,
  ),
  LibraryEntry(
    'light_sensor',
    'Sensors',
    'light sensor ldr photoresistor brightness',
    Symbols.light_mode_rounded,
  ),
  LibraryEntry(
    'dht22',
    'Sensors',
    'dht22 temperature humidity sensor',
    Symbols.thermostat_rounded,
  ),
  LibraryEntry(
    'hcsr04',
    'Sensors',
    'ultrasonic distance sonar sensor',
    Symbols.sensors_rounded,
  ),
  LibraryEntry(
    'pir',
    'Sensors',
    'pir motion sensor movement presence',
    Symbols.directions_walk_rounded,
  ),
  LibraryEntry(
    'ds18b20',
    'Sensors',
    'ds18b20 temperature probe one-wire onewire',
    Symbols.device_thermostat_rounded,
  ),
  LibraryEntry(
    'bme280',
    'Sensors',
    'bme280 temperature humidity pressure i2c',
    Symbols.air_rounded,
  ),
  LibraryEntry(
    'touch_pad',
    'Inputs',
    'touch pad capacitive sensor',
    Symbols.touch_app_rounded,
  ),
  LibraryEntry(
    'buzzer',
    'Sound and motion',
    'buzzer piezo sound tone beep speaker',
    Symbols.volume_up_rounded,
  ),
  LibraryEntry(
    'servo',
    'Sound and motion',
    'servo motor arm angle',
    Symbols.settings_backup_restore_rounded,
  ),
  LibraryEntry(
    'motor',
    'Sound and motion',
    'dc motor fan spin',
    Symbols.mode_fan_rounded,
  ),
  LibraryEntry(
    'lcd1602_i2c',
    'Displays',
    'lcd display screen 16x2 i2c text',
    Symbols.tv_rounded,
  ),
  LibraryEntry(
    'ssd1306',
    'Displays',
    'oled display screen ssd1306 i2c 128x64',
    Symbols.smart_display_rounded,
  ),
  LibraryEntry(
    'resistor',
    'Passives',
    'resistor ohm resistance',
    Symbols.power_input_rounded,
  ),
  LibraryEntry(
    'diode',
    'Passives',
    'diode rectifier flyback',
    Symbols.arrow_right_alt_rounded,
  ),
  LibraryEntry(
    'capacitor',
    'Passives',
    'capacitor cap ceramic electrolytic farad decoupling filter',
    Symbols.pause_rounded,
  ),
  LibraryEntry(
    'relay',
    'Switching',
    'relay switch coil',
    Symbols.toggle_on_rounded,
  ),
  LibraryEntry(
    'relay_module',
    'Switching',
    'relay module board switch',
    Symbols.toggle_on_rounded,
  ),
  LibraryEntry(
    'npn_transistor',
    'Switching',
    'npn transistor bjt 2n2222 switch',
    Symbols.swap_vert_rounded,
  ),
  LibraryEntry(
    'shift_register_74hc595',
    'Switching',
    'shift register 74hc595 outputs expander',
    Symbols.view_week_rounded,
  ),
  LibraryEntry(
    'level_shifter',
    'Switching',
    'logic level shifter converter bss138 3.3 v 5 v i2c',
    Symbols.swap_horiz_rounded,
  ),
  LibraryEntry(
    'hc05',
    'Wireless',
    'hc-05 hc05 bluetooth serial module',
    Symbols.bluetooth_rounded,
  ),
  LibraryEntry(
    'ir_led',
    'Wireless',
    'ir led infrared 940 nm emitter remote send',
    Symbols.highlight_rounded,
  ),
  LibraryEntry(
    'ir_receiver',
    'Wireless',
    'ir receiver infrared tsop38238 vs1838b remote',
    Symbols.sensors_rounded,
  ),
  LibraryEntry(
    'ir_remote',
    'Wireless',
    'ir remote control infrared handset nec rc5 sony',
    Symbols.settings_remote_rounded,
  ),
  LibraryEntry(
    'rf433_transmitter',
    'Wireless',
    '433 mhz rf transmitter fs1000a radio',
    Symbols.cell_tower_rounded,
  ),
  LibraryEntry(
    'rf433_receiver',
    'Wireless',
    '433 mhz rf receiver rxb6 radio',
    Symbols.settings_input_antenna_rounded,
  ),
  LibraryEntry(
    'rf433_socket',
    'Wireless',
    '433 mhz remote socket plug outlet handset rcswitch',
    Symbols.power_rounded,
  ),
  LibraryEntry(
    'rc522',
    'Wireless',
    'rfid nfc reader rc522 mfrc522 13.56 mhz spi',
    Symbols.nfc_rounded,
  ),
  LibraryEntry(
    'rfid_card',
    'Wireless',
    'rfid nfc card tag key fob mifare',
    Symbols.credit_card_rounded,
  ),
  LibraryEntry(
    'ld2410',
    'Sensors',
    'ld2410 mmwave radar presence human sensor',
    Symbols.radar_rounded,
  ),
];

/// The library entries a search for [query] finds: parts whose name starts
/// with it first, then names that hold it, then the other search words, in
/// library order within each.
List<LibraryEntry> searchLibrary(String query) {
  final q = query.toLowerCase().trim();
  final words = q.split(RegExp(r'\s+'))..removeWhere((w) => w.isEmpty);
  int? rank(LibraryEntry e) {
    final name = e.name.toLowerCase();
    if (!words.every((w) => e.words.contains(w) || name.contains(w))) {
      return null;
    }
    if (q.isEmpty) return 0;
    if (name.startsWith(q)) return 0;
    if (name.contains(q)) return 1;
    return 2;
  }

  final found = [
    for (final (i, e) in libraryEntries.indexed)
      if (rank(e) case final r?) (r, i, e),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return [for (final (_, _, e) in found) e];
}

/// The library as a panel beside or under the bench.
class PartLibrary extends StatefulWidget {
  const PartLibrary({super.key, required this.onPick, this.onClose});

  /// A tap on a part.
  final ValueChanged<String> onPick;
  final VoidCallback? onClose;

  @override
  State<PartLibrary> createState() => _PartLibraryState();
}

class _PartLibraryState extends State<PartLibrary> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final found = searchLibrary(_search.text);
    return Container(
      key: const ValueKey('workbench-library'),
      color: palette.sheet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OmniGap.field,
              OmniGap.item,
              OmniGap.inline,
              OmniGap.inline,
            ),
            child: Row(
              children: [
                Expanded(
                  child: OmniSearchField(
                    fieldKey: const ValueKey('workbench-library-search'),
                    controller: _search,
                    hint: 'Search parts',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (widget.onClose != null)
                  OmniIconAction(
                    key: const ValueKey('workbench-library-close'),
                    icon: Symbols.close_rounded,
                    label: 'Close the parts',
                    onPressed: widget.onClose,
                  ),
              ],
            ),
          ),
          Expanded(
            child: found.isEmpty
                ? Padding(
                    padding: OmniInset.card,
                    child: Text(
                      'No part matches "${_search.text}".',
                      style: OmniText.captionOf(context),
                    ),
                  )
                : CustomScrollView(
                    key: const ValueKey('workbench-library-list'),
                    slivers: [
                      // While searching, the best match comes first.
                      if (_search.text.trim().isNotEmpty)
                        _grid(context, found)
                      else
                        for (final g in libraryGroups)
                          if (found.any((e) => e.group == g)) ...[
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: OmniGap.field,
                              ),
                              sliver: SliverToBoxAdapter(
                                child: OmniSectionHeader(g),
                              ),
                            ),
                            _grid(context, [
                              for (final e in found)
                                if (e.group == g) e,
                            ]),
                          ],
                      const SliverToBoxAdapter(
                        child: SizedBox(height: OmniGap.field),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// The parts as tiles, several to a row, so a phone's short panel shows
  /// a good few at once. Each tile grows with the text size.
  Widget _grid(BuildContext context, List<LibraryEntry> entries) {
    final scaler = MediaQuery.textScalerOf(context);
    final nameHeight = scaler.scale(OmniText.label.fontSize!) * _nameLines;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: OmniGap.field),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: _tileWidth * scaler.scale(1).clamp(1, 1.6),
          mainAxisExtent:
              OmniIconSize.standard + nameHeight * _lineHeight + _tilePadding,
          mainAxisSpacing: OmniGap.inline,
          crossAxisSpacing: OmniGap.inline,
        ),
        delegate: SliverChildListDelegate([
          for (final e in entries) _Entry(entry: e, onPick: widget.onPick),
        ]),
      ),
    );
  }

  /// A tile's widest, and what it holds besides its icon and name.
  static const _tileWidth = 120.0;
  static const _nameLines = 2;
  static const _lineHeight = 1.3;
  static const _tilePadding = OmniGap.item * 2 + OmniGap.inline;
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.onPick});

  final LibraryEntry entry;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final row = Semantics(
      button: true,
      label: entry.name,
      excludeSemantics: true,
      child: Material(
        color: palette.raised,
        borderRadius: BorderRadius.circular(OmniRadii.field),
        child: Tooltip(
          message: entry.name,
          child: InkWell(
            key: ValueKey('workbench-part-${entry.kind}'),
            borderRadius: BorderRadius.circular(OmniRadii.field),
            onTap: () => onPick(entry.kind),
            child: Padding(
              padding: const EdgeInsets.all(OmniGap.inline),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(entry.icon, color: palette.accent),
                  const SizedBox(height: OmniGap.inline),
                  Text(
                    entry.shortName,
                    key: ValueKey('workbench-part-name-${entry.kind}'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: OmniText.label.copyWith(color: palette.text),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // A short hold picks the part up, so the list still scrolls.
    return LongPressDraggable<String>(
      data: entry.kind,
      delay: const Duration(milliseconds: 250),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(OmniGap.inline),
          decoration: BoxDecoration(
            color: palette.accentSoft,
            borderRadius: BorderRadius.circular(OmniRadii.field),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(entry.icon, color: palette.onAccentSoft),
              const SizedBox(width: OmniGap.inline),
              Text(
                entry.shortName,
                style: OmniText.label.copyWith(color: palette.onAccentSoft),
              ),
            ],
          ),
        ),
      ),
      child: row,
    );
  }
}
