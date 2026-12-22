/// The simulator's drawing colours, for the light and the dark theme. The
/// parts keep their real colours in both; the breadboard, the holes and
/// the black wire change so they stay visible on either background.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

class SimColors {
  SimColors.of(BuildContext context) : this.from(OmniPalette.of(context));

  SimColors.from(this.palette)
    : breadboard = palette.isDark
          ? const Color(0xFF2E3539)
          : const Color(0xFFF1EEE6),
      breadboardEdge = palette.isDark
          ? const Color(0xFF465056)
          : const Color(0xFFD6D0C3),
      hole = palette.isDark ? const Color(0xFF13181B) : const Color(0xFFADA698),
      label = palette.isDark
          ? const Color(0xFFB6C0C6)
          : const Color(0xFF5E584C),
      blackWire = palette.isDark
          ? const Color(0xFF0E1113)
          : const Color(0xFF24292E),
      wireEdge = palette.isDark
          ? const Color(0xFF8A969E)
          : const Color(0x00000000);

  final OmniPalette palette;
  final Color breadboard;
  final Color breadboardEdge;
  final Color hole;
  final Color label;
  final Color blackWire;

  /// An outline round the black wire in the dark theme.
  final Color wireEdge;

  /// The board's circuit board, with white printing on it (6.2:1).
  /// The layer a hidden or turned-off item is painted through on the
  /// workbench: about a third of its strength.
  static const faint = Color(0x4D000000);

  static const pcb = OmniCardColors.teal;
  static const onPcb = OmniCardColors.onCard;
  static const header = Color(0xFF1B1F22);
  static const chip = Color(0xFF22272B);
  static const plus = Color(0xFFE5484D);
  static const minus = Color(0xFF3E7BFA);
  static const pinHigh = Color(0xFF3FD07A);

  /// The board's USB socket, its gold pin pads, and its own LED on pin 13
  /// lit and dark.
  static const usb = Color(0xFFC9CED3);
  static const pad = Color(0xFFB59A4A);
  static const boardLed = Color(0xFFFFB020);
  static const boardLedOff = Color(0xFF5A4A20);

  /// The ring round a pin seated in a hole, and round one left open.
  static const pinSeated = Color(0xFF2FB463);
  static const pinOpen = Color(0xFFE5484D);

  static const _wires = {
    'red': Color(0xFFE5484D),
    'yellow': Color(0xFFF5C542),
    'green': Color(0xFF2FB463),
    'blue': Color(0xFF3E7BFA),
    'orange': Color(0xFFF0883E),
    'white': Color(0xFFF2F2F2),
    'purple': Color(0xFFA371F7),
    'brown': Color(0xFF8B5A2B),
    'grey': Color(0xFF8C959F),
    'gray': Color(0xFF8C959F),
  };

  static const _signalOrder = [
    'yellow',
    'green',
    'blue',
    'orange',
    'purple',
    'white',
  ];

  /// A wire's colour: the circuit's hint, else black for ground, red for
  /// 5 V, orange for 3.3 V and a cycle of colours for signals.
  Color wire(String? hint, {String? rail, int index = 0}) {
    if (hint == 'black') return blackWire;
    if (hint != null && _wires.containsKey(hint)) return _wires[hint]!;
    return switch (rail) {
      'ground' => blackWire,
      'fiveVolt' || 'vin' => _wires['red']!,
      'threeVolt' => _wires['orange']!,
      _ => _wires[_signalOrder[index % _signalOrder.length]]!,
    };
  }

  /// A breadboard strip's faint group, which shows the holes it joins.
  Color get strip =>
      palette.isDark ? const Color(0x14FFFFFF) : const Color(0x14000000);

  /// The tint of net [n] with Show connections on: a cycle of colours
  /// that read apart on the breadboard in both themes, or for the
  /// supplies ([supplyTint], [threeVoltTint], [groundTint]) the colour of
  /// their wires.
  Color netTint(int n) => switch (n) {
    supplyTint => _wires['red']!,
    threeVoltTint => _wires['orange']!,
    groundTint => palette.isDark ? const Color(0xFFB0B7BE) : blackWire,
    _ => _netTints[n % _netTints.length],
  }.withValues(alpha: palette.isDark ? 0.55 : 0.45);

  static const supplyTint = -1;
  static const threeVoltTint = -2;
  static const groundTint = -3;

  static const _netTints = [
    Color(0xFF3E7BFA),
    Color(0xFF2FB463),
    Color(0xFFA371F7),
    Color(0xFF17B6C4),
    Color(0xFFF5C542),
    Color(0xFFDB61A2),
  ];

  /// The light an LED of [colour] gives.
  static Color ledLight(String? colour) => switch (colour) {
    'orange' => const Color(0xFFFF9F0A),
    'yellow' => const Color(0xFFFFD60A),
    'green' => const Color(0xFF30D158),
    'blue' => const Color(0xFF0A84FF),
    'white' => const Color(0xFFF7F7F2),
    _ => const Color(0xFFFF3B30),
  };
}
