import 'package:flutter/painting.dart';

/// The real colours of the parts the simulator draws on the breadboard:
/// a resistor's tan body and bands, an LCD's green glass, a servo's blue
/// case. They are the parts' own, so they are the same in the dark and
/// the light theme. Only the painters read them.
abstract final class PartColors {
  // Leads and holes.
  static const lead = Color(0xFFA7AFB6);
  static const leadTip = Color(0xFFD2D7DC);
  static const holeMouth = Color(0xFF15181B);

  /// The ten colour code bands, black (0) to white (9), and gold for 5 %.
  static const bands = [
    Color(0xFF000000),
    Color(0xFF7B4A2A),
    Color(0xFFD7263D),
    Color(0xFFF48C06),
    Color(0xFFF7D02C),
    Color(0xFF2E9E44),
    Color(0xFF2F6FDE),
    Color(0xFF8E44AD),
    Color(0xFF8C959F),
    Color(0xFFFFFFFF),
  ];
  static const gold = Color(0xFFC9A227);
  static const resistor = Color(0xFFE4CFA4);

  static const diode = Color(0xFF1F2328);
  static const diodeBand = Color(0xFFC9CED3);

  // An LED's dome: dark when off, a shine, a rim, and a crack when burnt.
  static const unlit = Color(0xFF000000);
  static const domeShine = Color(0x8CFFFFFF);
  static const domeRim = Color(0x59000000);
  static const burnt = Color(0xFF202020);

  static const buttonBase = Color(0xFF3A3F44);
  static const buttonCap = Color(0xFF15181B);
  static const buttonPressed = Color(0xFF2FB463);

  static const knob = Color(0xFF2F6FDE);
  static const knobFace = Color(0xFFE8ECEF);
  static const knobPointer = Color(0xFF1F2328);

  static const daylight = Color(0xFFFFD60A);
  static const lightSensor = Color(0xFFD9A55B);
  static const lightSensorTrace = Color(0xFF7A2E12);

  static const buzzer = Color(0xFF1B1F22);
  static const buzzerHole = Color(0xFF474E55);
  static const buzzerWave = Color(0xFFF5C542);

  static const servo = Color(0xFF2F6FDE);
  static const servoHub = Color(0xFFE8ECEF);
  static const servoArm = Color(0xFFF7F7F2);
  static const servoPin = Color(0xFF8C959F);

  // A 16x2 LCD: its board, its glass lit and dark, the dots of a
  // character and the faint cells behind them.
  static const lcdBoard = Color(0xFF1C6B3A);
  static const lcdLit = Color(0xFF9FE05A);
  static const lcdDark = Color(0xFF41602C);
  static const lcdInkLit = Color(0xFF14320C);
  static const lcdInk = Color(0xFF1C2B14);
  static const lcdCellLit = Color(0xFF8CCB4A);
  static const lcdCell = Color(0xFF3A5527);

  static const dht = Color(0xFFF2F2EE);
  static const dhtGrille = Color(0xFFB8BEC4);
  static const dhtInk = Color(0xFF1F2328);

  /// A blue breakout board (the distance sensor, any module).
  static const module = Color(0xFF1E58C2);
  static const sonarRim = Color(0xFFC9CED3);
  static const sonarCore = Color(0xFF6E7781);

  static const motor = Color(0xFF8C959F);
  static const motorShaft = Color(0xFFE8ECEF);
  static const motorTurn = Color(0xFF2FB463);

  // The OLED: its module board, the black glass and the lit pixels.
  static const oledBoard = Color(0xFF16305C);
  static const oledGlass = Color(0xFF05070A);
  static const oledLit = Color(0xFF8FD3FF);

  // The PIR's white lens and its lit centre while the output is high.
  static const pirDome = Color(0xFFF2F2EE);
  static const pirOn = Color(0xFFE5484D);

  /// A ceramic capacitor's orange disc.
  static const capacitor = Color(0xFFE0A030);

  // Infrared: the dark lens of an IR LED and a receiver, and the violet a
  // phone camera shows when the light is on.
  static const irLens = Color(0xFF2B1B3A);
  static const irGlow = Color(0xFFC77DFF);

  /// The copper of a reader's or a card's antenna coil and a radar's
  /// patches.
  static const coil = Color(0xFFC98A3D);

  /// A mains socket's white case and its dark holes.
  static const socket = Color(0xFFF7F7F2);
  static const socketHole = Color(0xFF3A3F44);

  /// White printing on a part's own board.
  static const onPart = Color(0xFFFFFFFF);

  /// A colour a part reports as `#rrggbb`, black for anything else.
  static Color hex(Object? value) {
    final s = '$value';
    if (!s.startsWith('#') || s.length != 7) return unlit;
    final rgb = int.tryParse(s.substring(1), radix: 16);
    return rgb == null ? unlit : Color(0xFF000000 | rgb);
  }
}
