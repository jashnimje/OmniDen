import 'package:omniden_catalog/omniden_catalog.dart' as catalog;

import '../../api/engine_calls.dart' show BoardGpio;
import 'pin_parts.dart';

/// What a header pin carries.
enum HeaderUse { gpio, fiveVolt, threeVolt, ground, other }

/// One pin of a board's header: its place, what is printed by it, and the
/// GPIO it is when it is one.
class HeaderPin {
  const HeaderPin(this.number, this.label, {this.gpio, this.use});

  /// A gap in the header row (the Uno's space between its two headers).
  const HeaderPin.gap() : number = 0, label = '', gpio = null, use = null;

  /// The pin's number on its header, counted from the top as drawn.
  final int number;

  /// What the board's pinout calls it: "GP15", "IO27", "D5", "5V".
  final String label;
  final int? gpio;
  final HeaderUse? use;

  bool get isGap => number == 0;

  HeaderUse get kind =>
      use ?? (gpio != null ? HeaderUse.gpio : HeaderUse.other);
}

/// How the wiring text names a pin: by the board's pin number (the Pico
/// W's 1 to 40), by header side and place (an ESP32 dev board's), or by
/// what is printed next to it (an Uno's).
enum PinNaming { numbered, sides, printed }

/// One side of a header pin.
enum HeaderSide { left, right }

/// The pin capabilities that keep a GPIO from being suggested for a part.
const _held = {
  catalog.PinCap.strapping,
  catalog.PinCap.flash,
  catalog.PinCap.usb,
  catalog.PinCap.serial,
  catalog.PinCap.reserved,
  catalog.PinCap.radio,
};

/// A board's headers as seen from above with the USB socket where
/// [usbAtTop] says, each [left] and [right] row from the top down, and the
/// GPIOs to use first for each kind of part. Every map is drawn from the
/// board's file in `boards/`: its header rows, its `suggest` lists, and
/// what each pin is for.
class BoardMap {
  const BoardMap({
    required this.id,
    required this.name,
    required this.logicVolts,
    required this.left,
    required this.right,
    required this.naming,
    required this.source,
    required this.usbAtTop,
    required this.digital,
    required this.analog,
    this.avoid = const {},
    this.servo,
    this.warnings = const {},
  });

  /// The drawing of [b]'s headers. Null when the board has no header row
  /// down its left or right edge to draw.
  static BoardMap? fromCatalog(catalog.Board b) {
    List<HeaderPin> side(String s) => [
      for (final r in b.physical.rows)
        if (r.side == s && r.location == 'edge')
          for (final e in r.pins)
            e.isGap
                ? const HeaderPin.gap()
                : HeaderPin(
                    e.number!,
                    e.label,
                    gpio: e.gpio,
                    use: switch (e.power) {
                      catalog.PowerRail.gnd => HeaderUse.ground,
                      catalog.PowerRail.v3v3 => HeaderUse.threeVolt,
                      catalog.PowerRail.v5 => HeaderUse.fiveVolt,
                      catalog.PowerRail.vin || null => null,
                    },
                  ),
    ];
    final left = side('left');
    final right = side('right');
    if (left.isEmpty && right.isEmpty) return null;
    final suggest = b.suggest;
    final listed = {...?suggest?.digital, ...?suggest?.analog};
    // A strapping pin the file suggests is offered with its warning: on a
    // board such as the ESP-01 every GPIO is one.
    bool offered(int g) {
      final held = b.pins[g]!.caps.intersection(_held);
      return held.isEmpty ||
          (listed.contains(g) &&
              held.every((c) => c == catalog.PinCap.strapping));
    }

    final avoid = {
      for (final g in b.gpios)
        if (!offered(g)) g,
    };
    final header = b.headerGpios;
    return BoardMap(
      id: b.id,
      name: b.name,
      logicVolts: b.power.logicVolts,
      left: left,
      right: right,
      naming: PinNaming.values.byName(b.physical.naming),
      source: b.source,
      usbAtTop: b.physical.usb == 'top',
      avoid: avoid,
      digital:
          suggest?.digital ??
          [
            for (final g in header)
              if (b.pins[g]!.has(catalog.PinCap.digital) && !avoid.contains(g))
                g,
          ],
      analog:
          suggest?.analog ??
          [
            for (final g in header)
              if (b.readsAnalog(g, wifiOn: true) && !avoid.contains(g)) g,
          ],
      servo: suggest?.servo,
      warnings: {
        for (final g in header)
          if (!avoid.contains(g)) g: ?_warning(b, g),
      },
    );
  }

  final String id;
  final String name;

  /// The level the GPIOs work at: 3.3 or 5.
  final double logicVolts;
  final List<HeaderPin> left;
  final List<HeaderPin> right;
  final PinNaming naming;

  /// The page the board's facts were checked against.
  final String source;
  final bool usbAtTop;

  /// The GPIOs to suggest first for a digital part, best first: away from
  /// boot, serial and bus pins.
  final List<int> digital;
  final List<int> analog;
  final List<int>? servo;

  /// GPIOs never suggested even when the board offers them: flash, USB,
  /// serial, radio and boot pins.
  final Set<int> avoid;

  /// What to know about a GPIO that is offered but shares something: an
  /// on-board LED that lights with it, a boot pin the board has no other
  /// choice than.
  final Map<int, String> warnings;

  bool get is3v3 => logicVolts < 5;

  Iterable<(HeaderSide, HeaderPin)> get pins sync* {
    for (final p in left) {
      if (!p.isGap) yield (HeaderSide.left, p);
    }
    for (final p in right) {
      if (!p.isGap) yield (HeaderSide.right, p);
    }
  }

  (HeaderSide, HeaderPin)? pinForGpio(int gpio) =>
      pins.where((p) => p.$2.gpio == gpio).firstOrNull;

  /// The GPIOs on the headers, in header order.
  List<int> get gpios => [
    for (final (_, p) in pins)
      if (p.gpio != null) p.gpio!,
  ];

  /// The pin that powers a part: 5 V, or the logic voltage.
  (HeaderSide, HeaderPin)? powerPin(PartPower power) {
    final use = switch (power) {
      PartPower.none => null,
      PartPower.fiveVolt => HeaderUse.fiveVolt,
      PartPower.logic => is3v3 ? HeaderUse.threeVolt : HeaderUse.fiveVolt,
    };
    if (use == null) return null;
    return pins.where((p) => p.$2.kind == use).firstOrNull;
  }

  /// The ground pin nearest [near] on the drawing.
  (HeaderSide, HeaderPin) groundNear((HeaderSide, HeaderPin) near) {
    final grounds = pins.where((p) => p.$2.kind == HeaderUse.ground).toList();
    int row((HeaderSide, HeaderPin) p) =>
        (p.$1 == HeaderSide.left ? left : right).indexOf(p.$2);
    int distance((HeaderSide, HeaderPin) g) =>
        (row(g) - row(near)).abs() + (g.$1 == near.$1 ? 0 : 100);
    grounds.sort((a, b) => distance(a).compareTo(distance(b)));
    return grounds.first;
  }

  /// "pin 40 (VBUS 5V)", "left pin 19 (5V)", "5V": where a wire goes, in
  /// the board's own words. [named] adds what the pin is for ground pins
  /// too, when the wire's own end does not already say GND.
  String place((HeaderSide, HeaderPin) at, {bool named = true}) {
    final (side, pin) = at;
    final what = pin.kind == HeaderUse.ground && !named ? null : pin.label;
    return switch (naming) {
      PinNaming.numbered =>
        what == null ? 'pin ${pin.number}' : 'pin ${pin.number} ($what)',
      PinNaming.sides =>
        what == null
            ? '${side.name} pin ${pin.number}'
            : '${side.name} pin ${pin.number} ($what)',
      PinNaming.printed => pin.label,
    };
  }

  /// What a person calls GPIO [gpio] on this board: "GP15", "IO27", "D5".
  String gpioLabel(int gpio) => pinForGpio(gpio)?.$2.label ?? 'GPIO $gpio';
}

/// The warning for offering [gpio] of [b], or null when it needs none.
String? _warning(catalog.Board b, int gpio) {
  final pin = b.pins[gpio]!;
  if (pin.has(catalog.PinCap.led)) {
    return 'GPIO $gpio also drives the board\'s own LED, so the LED lights '
        'with it, and a sensor\'s weak output may not pull it all the way.';
  }
  if (pin.has(catalog.PinCap.strapping)) {
    return 'GPIO $gpio is a boot pin${pin.why == null ? '' : ': ${pin.why}'}. '
        'Keep a part on it from pulling it the wrong way at power on.';
  }
  return null;
}

/// Every board the app can draw, by id: each catalogue board with a header
/// row down its left or right edge.
final Map<String, BoardMap> boardMaps = {
  for (final b in catalog.builtInCatalog.boards) b.id: ?BoardMap.fromCatalog(b),
};

/// The map for a board id or any of its aliases, as a describe reply, a
/// circuit or a lesson names it, or null for a board this app has no
/// drawing of.
BoardMap? boardMapFor(String? board) => board == null
    ? null
    : boardMaps[catalog.builtInCatalog.boardById(board)?.id];

final picoW = boardMaps['pico_w']!;
final pico2W = boardMaps['pico2_w']!;
final esp32DevKitC = boardMaps['esp32']!;
final esp32S3DevKitC1 = boardMaps['esp32s3']!;
final esp32C3DevKitM1 = boardMaps['esp32c3']!;
final nodeMcu = boardMaps['esp8266']!;
final d1Mini = boardMaps['d1_mini']!;
final arduinoUno = boardMaps['uno']!;
final arduinoNano = boardMaps['nano']!;
final esp01 = boardMaps['esp01']!;

/// The free, safe pin to suggest for [part] on [map]: one the board offers
/// for the part's job ([gpios] from its describe, every header GPIO when it
/// did not answer), not used by another pin, not a boot pin and not one
/// the map avoids, the map's preferred order first. Null when none is left.
int? suggestPin({
  required BoardMap? map,
  required PinPart part,
  required List<BoardGpio> gpios,
  Set<int> used = const {},
  Set<int> boot = const {},
}) {
  final needed = part.capability;
  // Firmware that names no pull-ups takes any input for in_pullup.
  final pullups = gpios.any((g) => g.caps.contains('pullup'));
  final want = needed == 'pullup' && !pullups ? 'in' : needed;
  final offered = {
    for (final g in gpios)
      if (g.caps.contains(want)) g.pin,
  };
  bool fits(int pin) =>
      (gpios.isEmpty
          ? (map?.gpios.contains(pin) ?? false)
          : offered.contains(pin)) &&
      !used.contains(pin) &&
      !boot.contains(pin) &&
      !(map?.avoid.contains(pin) ?? false);
  final preferred = switch (part) {
    PinPart.light => map?.analog,
    PinPart.servo => map?.servo ?? map?.digital,
    _ => map?.digital,
  };
  final rest = gpios.isEmpty
      ? (map?.gpios ?? const <int>[])
      : [for (final g in gpios) g.pin];
  for (final pin in [...?preferred, ...rest]) {
    if (fits(pin)) return pin;
  }
  return null;
}

/// The wiring of [part] on [map] with its signal on GPIO [gpio], one line
/// per wire: "PIR VCC -> pin 40 (VBUS 5V)", "GND -> pin 38", "OUT -> pin
/// 20 (GP15)". The ground is the one nearest the power pin when the part
/// takes power, else the one nearest the signal, so the wires sit together.
List<String> wiringLines(BoardMap map, PinPart part, int gpio) {
  final signal = map.pinForGpio(gpio);
  final power = map.powerPin(part.power);
  final ground = map.groundNear(power ?? signal ?? map.pins.first);
  final lines = <String>[];
  for (final (i, w) in part.wires.indexed) {
    final end = i == 0 ? '${part.wireName} ${w.end}' : w.end;
    final at = switch (w.to) {
      BoardEnd.power => power == null ? null : map.place(power),
      BoardEnd.ground => map.place(ground, named: w.end != 'GND'),
      BoardEnd.signal => signal == null ? 'GPIO $gpio' : map.place(signal),
    };
    if (at != null) lines.add('$end -> $at');
  }
  return lines;
}

/// The header pins to light up in the picture for [part] on GPIO [gpio].
({HeaderPin? power, HeaderPin ground, HeaderPin? signal}) wiringPins(
  BoardMap map,
  PinPart part,
  int gpio,
) {
  final signal = map.pinForGpio(gpio);
  final power = map.powerPin(part.power);
  return (
    power: power?.$2,
    ground: map.groundNear(power ?? signal ?? map.pins.first).$2,
    signal: signal?.$2,
  );
}

/// What to know about the voltages of [part] on [map], each line with
/// whether it is a warning. A PIR's output is 3.3 V, so it needs none.
List<({bool warn, String text})> voltageNotes(BoardMap map, PinPart part) => [
  if (part == PinPart.relay && map.is3v3)
    (
      warn: true,
      text:
          'This board\'s pins give 3.3 V. Most 5 V relay boards still switch '
          'from that. If yours does not click, use a relay board made for '
          '3.3 V.',
    ),
  if (part == PinPart.light && map.is3v3)
    (
      warn: true,
      text:
          'Use the 3.3 V pin, not 5 V. More than 3.3 V on an analog pin can '
          'damage this board.',
    ),
  if (part == PinPart.servo)
    (
      warn: false,
      text:
          'A small servo runs from the 5 V pin. A bigger one needs its own 5 V '
          'supply, with its ground joined to the board\'s.',
    ),
  if (part.power == PartPower.fiveVolt &&
      (map.powerPin(part.power)?.$2.label.startsWith('VBUS') ?? false))
    (
      warn: false,
      text: 'VBUS gives 5 V while the ${map.name} is powered over USB.',
    ),
];

/// The wiring of [part] with its signal on GPIO [gpio] for a board with no
/// map: each wire to the kind of pin it needs.
List<String> genericWiringLines(PinPart part, int gpio) => [
  for (final (i, w) in part.wires.indexed)
    '${i == 0 ? '${part.wireName} ${w.end}' : w.end} -> ${switch (w.to) {
      BoardEnd.power => part.power == PartPower.logic ? 'a 3.3V pin' : 'a 5V pin',
      BoardEnd.ground => 'a GND pin',
      BoardEnd.signal => 'GPIO $gpio',
    }}',
];

/// What to know about putting a part on GPIO [gpio] of [map]: the
/// warning for a pin that is offered but shares something.
List<({bool warn, String text})> pinNotes(BoardMap map, int gpio) => [
  if (map.warnings[gpio] case final w?) (warn: true, text: w),
];
