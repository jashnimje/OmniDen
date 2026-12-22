/// The board pins a piece of a sketch works, so a tap on an explained
/// block in a lesson's Code section can light what it does on the
/// lesson's circuit.
library;

import 'package:omniden_sim/omniden_sim.dart';

/// Calls whose first argument is a pin.
const _pinCalls = [
  'pinMode',
  'digitalWrite',
  'digitalRead',
  'analogWrite',
  'analogRead',
  'analogReadMilliVolts',
  'tone',
  'noTone',
  'pulseIn',
  'digitalPinToInterrupt',
  'ledcAttach',
  'ledcAttachPin',
  'ledcWrite',
  'touchRead',
  'dacWrite',
  'shiftOut',
  'shiftIn',
  'attach',
  'analogSetPinAttenuation',
  'neopixelWrite',
  'rgbLedWrite',
];

final _call = RegExp(
  '\\b(?:${_pinCalls.join('|')})\\s*\\(\\s*([A-Za-z_][A-Za-z_0-9]*|\\d+)',
);
final _define = RegExp(
  r'^\s*#define\s+([A-Za-z_][A-Za-z_0-9]*)\s+([A-Za-z_0-9]+)\s*$',
  multiLine: true,
);
final _constant = RegExp(
  r'\b(?:const(?:expr)?\s+)?(?:static\s+)?(?:const\s+)?'
  r'(?:int|byte|uint8_t|int8_t|uint16_t|int16_t|unsigned|short|long|gpio_num_t)'
  r'(?:\s+(?:int|long))?\s+([A-Za-z_][A-Za-z_0-9]*)\s*=\s*([A-Za-z_0-9]+)\s*[;,]',
);

/// The board pins [block] (lines of [sketch]) uses on [board], as
/// `board.D9`, lowest GPIO first: each pin a pin call names, by number, by
/// a name such as `A0`, or by a constant the sketch defines; the pins a
/// constant the block declares holds; and the bus pins of `Wire`, an LCD
/// on it, and `SPI`.
List<String> codeBlockPins(String sketch, List<String> block, String board) {
  final b = boardById(board);
  if (b == null) return const [];
  final names = <String, String>{
    for (final m in _define.allMatches(sketch)) m[1]!: m[2]!,
    for (final m in _constant.allMatches(sketch)) m[1]!: m[2]!,
  };
  int? resolve(String token, [int depth = 0]) {
    if (token == 'LED_BUILTIN') {
      return b.gpios.where((g) => b.usesOf(g).contains(PinUse.led)).firstOrNull;
    }
    final r = b.resolve(token);
    if (r?.gpio != null && RegExp(r'^\d+$|^[A-Z]+\d+$').hasMatch(token)) {
      return r!.gpio;
    }
    final next = names[token];
    if (next == null || depth > 4) return null;
    return resolve(next, depth + 1);
  }

  final text = block.join('\n');
  final gpios = <int>{};
  for (final m in _call.allMatches(text)) {
    if (resolve(m[1]!) case final g?) gpios.add(g);
  }
  for (final m in [
    ..._constant.allMatches(text),
    ..._define.allMatches(text),
  ]) {
    final name = m[1]!.toUpperCase();
    final looksLikePin =
        name.contains('PIN') ||
        name.contains('LED') ||
        name.contains('BUTTON') ||
        name.contains('BTN');
    if (looksLikePin) {
      if (resolve(m[2]!) case final g?) gpios.add(g);
    }
  }
  if (b.i2c case (final sda, final scl)
      when text.contains('Wire.') || RegExp(r'\blcd\.').hasMatch(text)) {
    gpios.addAll([sda, scl]);
  }
  if (b.spi case (final mosi, _, final sck, _) when text.contains('SPI.')) {
    gpios.addAll([mosi, sck]);
  }
  return [for (final g in gpios.toList()..sort()) 'board.${b.labelOf(g)}'];
}
