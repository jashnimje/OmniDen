import 'package:flutter/painting.dart';

/// The plotter's line colours, in series order: lighter tones on the dark
/// card, deeper ones on the light card, each 4:1 or more there.
abstract final class PlotColors {
  static const dark = [
    Color(0xFF64B5F6),
    Color(0xFFFFB74D),
    Color(0xFF81C784),
    Color(0xFFF48FB1),
    Color(0xFFB39DDB),
    Color(0xFF4DD0E1),
  ];

  static const light = [
    Color(0xFF1565C0),
    Color(0xFFC43E00),
    Color(0xFF2E7D32),
    Color(0xFFAD1457),
    Color(0xFF5E35B1),
    Color(0xFF00737D),
  ];
}
