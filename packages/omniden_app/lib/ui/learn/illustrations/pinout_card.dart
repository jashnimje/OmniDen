/// A board's pinout as a card: its two headers from the board map, top to
/// bottom as the board lies with its USB socket up, with the pins the
/// lesson uses lit and the pins to leave alone marked. Which pins are lit
/// and what each note says come from the engine's `pinout` scene; this
/// lays them on the map.
library;

import 'package:flutter/material.dart';

import '../../boards/board_maps.dart';
import '../../design/design.dart';

/// The drawn map of the board a scene names.
/// A scene names a board by its id or an alias, or by the short names
/// the scene lines use for two of them.
BoardMap? sceneBoardMap(String? board) => switch (board) {
  'd1mini' => d1Mini,
  'pico2w' => pico2W,
  _ => boardMapFor(board),
};

class PinoutCard extends StatelessWidget {
  const PinoutCard({super.key, required this.model});

  /// The `pinout` scene's model.
  final Map<String, Object?> model;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final map = sceneBoardMap(model['board'] as String?);
    final pins = [
      for (final p in model['pins'] as List? ?? const [])
        (p as Map).cast<String, Object?>(),
    ];
    Map<String, Object?>? find(HeaderPin h) {
      if (h.gpio != null) {
        return pins.where((p) => p['gpio'] == h.gpio).firstOrNull;
      }
      return pins
              .where(
                (p) => '${p['label']}'.toUpperCase() == h.label.toUpperCase(),
              )
              .firstOrNull ??
          pins.where((p) => p['kind'] == _kind(h.kind)).firstOrNull;
    }

    Widget cell(HeaderPin h, {required bool right}) {
      if (h.isGap) return const SizedBox(height: OmniSpace.sm);
      final p = find(h);
      final lit = p?['lit'] == true;
      final note = p?['note'] as String?;
      final avoid =
          note != null && (note.contains('never') || note.contains('boot'));
      final tone = switch (h.kind) {
        HeaderUse.ground => palette.muted,
        HeaderUse.fiveVolt || HeaderUse.threeVolt => palette.bad,
        _ => palette.text,
      };
      final label = Text(
        h.label,
        style: OmniText.label.copyWith(
          color: lit ? palette.onAccentSoft : tone,
        ),
      );
      final small = note == null
          ? null
          : Text(
              note,
              style: OmniText.labelSmall.copyWith(
                color: avoid ? palette.bad : palette.muted,
              ),
            );
      return Container(
        key: ValueKey(
          'pinout-${right ? 'R' : 'L'}${h.number}-${h.label}${lit ? '-lit' : ''}',
        ),
        margin: const EdgeInsets.only(bottom: OmniSpace.xs),
        padding: const EdgeInsets.symmetric(
          horizontal: OmniSpace.sm,
          vertical: OmniSpace.xs,
        ),
        decoration: lit
            ? OmniDepth.surface(
                color: palette.accentSoft,
                radius: BorderRadius.circular(OmniRadii.field),
              )
            : null,
        child: Column(
          crossAxisAlignment: right
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          children: [label, ?small],
        ),
      );
    }

    if (map == null) {
      // A board with no drawn map: its pins in header order.
      return Wrap(
        spacing: OmniGap.inline,
        runSpacing: OmniGap.inline,
        children: [
          for (final p in pins)
            Text(
              '${p['label']}',
              style: OmniText.label.copyWith(
                color: p['lit'] == true ? palette.accent : palette.text,
              ),
            ),
        ],
      );
    }
    return IntrinsicHeight(
      key: const ValueKey('pinout-card'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final h in map.left) cell(h, right: false)],
            ),
          ),
          Container(
            width: OmniSpace.xxxl,
            margin: const EdgeInsets.symmetric(horizontal: OmniSpace.sm),
            padding: const EdgeInsets.symmetric(vertical: OmniSpace.md),
            decoration: OmniDepth.surface(
              color: palette.card,
              radius: BorderRadius.circular(OmniRadii.field),
            ),
            child: RotatedBox(
              quarterTurns: 1,
              child: Text(
                map.usbAtTop ? 'USB  ·  ${map.name}' : map.name,
                textAlign: TextAlign.center,
                style: OmniText.labelSmall.copyWith(color: palette.muted),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final h in map.right) cell(h, right: true)],
            ),
          ),
        ],
      ),
    );
  }

  static String _kind(HeaderUse use) => switch (use) {
    HeaderUse.ground => 'ground',
    HeaderUse.fiveVolt => 'fiveVolt',
    HeaderUse.threeVolt => 'threeVolt',
    HeaderUse.gpio => 'gpio',
    HeaderUse.other => 'other',
  };
}
