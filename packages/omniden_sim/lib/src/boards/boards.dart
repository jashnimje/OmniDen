/// The boards a circuit can name, with the electrical facts the solver and
/// the checks need. Every board is read from its file in `boards/`
/// through `omniden_catalog`: the ones with a simulator path ready.
library;

import 'package:omniden_catalog/omniden_catalog.dart' as catalog;

/// How a board's GPIO pins behave electrically. The figures are typical
/// values from each chip's datasheet, read off its output-voltage curves,
/// and come from the board file's `electrical` block.
class PinFamily {
  const PinFamily({
    required this.id,
    required this.volts,
    required this.outputOhms,
    required this.ratedMilliamps,
    required this.maxMilliamps,
    required this.pullUpOhms,
    this.pullDownOhms,
    this.maxInputVolts,
  });

  final String id;

  /// The level an output drives high to.
  final double volts;

  /// The resistance behind an output: the drop from [volts] per amp drawn.
  final double outputOhms;

  /// The current the datasheet recommends a pin stays under.
  final double ratedMilliamps;

  /// The absolute maximum current through one pin.
  final double maxMilliamps;
  final double pullUpOhms;

  /// Null on chips with no pull-down.
  final double? pullDownOhms;

  /// The highest voltage a pin takes. Null when the pin takes its own supply
  /// plus the usual 0.5 V.
  final double? maxInputVolts;

  /// Below this an input reads low.
  double get lowBelow => 0.3 * volts;

  /// Above this an input reads high. Between the two it keeps its last value.
  double get highAbove => 0.6 * volts;

  double get inputLimit => maxInputVolts ?? volts + 0.5;
}

/// A board's analog converter: the reading's bits, and for each
/// attenuation the voltage that reads 0 and the voltage that reads full
/// scale. Between them the reading is linear, as each chip's calibrated
/// curve is in its usable range.
class AdcSpec {
  const AdcSpec({
    required this.bits,
    required this.ranges,
    this.defaultAttenuation = 3,
  }) : _fixedFull = null;

  /// One range whatever the setting, for boards with no attenuation.
  const AdcSpec.fixed({required this.bits, required double fullScale})
    : ranges = const [],
      _fixedFull = fullScale,
      defaultAttenuation = 0;

  final int bits;

  /// (volts that read 0, volts that read full scale) for each attenuation
  /// code, in the core's order: 0, 2.5, 6 and 11 dB (12 dB on the S3 and
  /// C3).
  final List<(double, double)> ranges;
  final int defaultAttenuation;
  final double? _fixedFull;

  (double, double) range(int attenuation) {
    if (ranges.isEmpty) return (0, _fixedFull ?? 3.3);
    return ranges[attenuation.clamp(0, ranges.length - 1)];
  }

  /// The raw reading of [volts] with [readBits] of resolution.
  int read(double volts, int attenuation, int readBits) {
    final (lo, hi) = range(attenuation);
    final top = (1 << readBits) - 1;
    if (volts <= lo) return 0;
    if (volts >= hi) return top;
    return ((volts - lo) / (hi - lo) * (top + 1)).floor().clamp(0, top);
  }

  /// What the calibrated `analogReadMilliVolts` gives for [volts]: the
  /// voltage itself inside the range, held at its ends outside it.
  int millivolts(double volts, int attenuation) {
    final (lo, hi) = range(attenuation);
    return (volts.clamp(lo, hi) * 1000).round();
  }
}

/// What a header pin carries.
enum BoardPinKind { gpio, ground, fiveVolt, threeVolt, vin, other }

/// The supply rails a board pin can be. Ground is 0 V.
enum Rail { ground, fiveVolt, threeVolt, vin }

/// What a GPIO is good for, and what it must not be used for.
enum PinUse {
  /// Reads analog voltages.
  analog,

  /// Reads analog only, with no digital function (the Nano's A6 and A7).
  analogOnly,

  /// Input only: it cannot drive an output (ESP32 GPIO 34 to 39).
  inputOnly,

  /// Read at power-on to choose how the chip boots.
  strapping,

  /// Wired to the flash chip. Using it stops the board.
  flash,

  /// The USB serial port's two pins.
  serial,

  /// The chip's own USB pins.
  usb,

  /// Has an LED on the board.
  led,

  /// PWM output from a hardware timer or the LEDC.
  pwm,

  /// Kept by the board for itself: a solder bridge, a debugger's port.
  reserved,

  /// Wired to the radio module.
  radio,
}

/// One pin on a header row.
class HeaderPin {
  const HeaderPin(
    this.label, {
    this.gpio,
    this.kind = BoardPinKind.other,
    this.side = 'left',
    this.place = 0,
  });

  final String label;
  final int? gpio;
  final BoardPinKind kind;

  /// The side of the board its row is on: `left`, `right`, `top`, `bottom`.
  final String side;

  /// Its place down that side, from 0, a gap in the row counting as one.
  final int place;
}

/// A board as the simulator sees it, read from its catalogue entry.
class BoardSpec {
  BoardSpec._({
    required this.source,
    required this.id,
    required this.name,
    required this.family,
    required this.header,
    required this.uses,
    required this.i2c,
    required this.spi,
    required this.serialPins,
    required this.vinVolts,
    required this.chip,
    required this.aliases,
    required this.adc,
    required this.dacPins,
    required this.touchPins,
    required this.adc2Pins,
    required this.touchRisesWithFinger,
  });

  /// The simulator's view of [b]. Throws when the board file gives no
  /// `electrical` block, which every simulated board needs.
  factory BoardSpec.fromCatalog(catalog.Board b) {
    final e = b.electrical;
    if (e == null) {
      throw ArgumentError.value(b.id, 'board', 'has no electrical block');
    }
    final adc = b.adc;
    final spi = b.buses.spi.firstOrNull;
    final i2c = b.buses.i2c.firstOrNull;
    final uart = ([
      ...b.buses.uart,
    ]..sort((x, y) => x.port.compareTo(y.port))).firstOrNull;
    List<int> byChannel(catalog.PinCap cap, int Function(catalog.Pin) of) =>
        b.pinsWith(cap)
          ..sort((x, y) => of(b.pins[x]!).compareTo(of(b.pins[y]!)));
    return BoardSpec._(
      source: b,
      id: b.id,
      name: b.name,
      family: PinFamily(
        id: e.family,
        volts: b.power.logicVolts,
        outputOhms: e.outputOhms,
        ratedMilliamps: e.ratedMa,
        maxMilliamps: e.maxMa,
        pullUpOhms: e.pullUpOhms,
        pullDownOhms: e.pullDownOhms,
        maxInputVolts: e.maxInputVolts,
      ),
      header: _header(b),
      uses: {
        for (final MapEntry(key: g, value: p) in b.pins.entries)
          if (_uses(p).isNotEmpty) g: _uses(p),
      },
      i2c: i2c == null ? null : (i2c.sda, i2c.scl),
      spi: spi == null ? null : (spi.mosi, spi.miso, spi.sck, spi.ss ?? -1),
      serialPins: uart == null ? null : (uart.tx, uart.rx),
      vinVolts: b.power.vinVolts ?? b.power.logicVolts,
      chip: b.simulate.chipModel,
      aliases: b.pinAliases,
      adc: adc == null
          ? const AdcSpec.fixed(bits: 10, fullScale: 5)
          : adc.attenuation.isEmpty
          ? AdcSpec.fixed(bits: adc.bits, fullScale: adc.fullScale ?? 3.3)
          : AdcSpec(
              bits: adc.bits,
              ranges: [for (final r in adc.attenuation) (r.low, r.high)],
              defaultAttenuation: adc.defaultAttenuation,
            ),
      dacPins: byChannel(catalog.PinCap.dac, (p) => p.dac!),
      touchPins: byChannel(catalog.PinCap.touch, (p) => p.touch!),
      adc2Pins: [
        for (final g in b.pinsWith(catalog.PinCap.analog))
          if (b.adcState(g) != catalog.AdcUnitState.ok) g,
      ],
      touchRisesWithFinger: b.touchRisesWithFinger,
    );
  }

  /// The catalogue entry this view is read from.
  final catalog.Board source;

  final String id;
  final String name;
  final PinFamily family;

  /// Every header pin, row by row as the board file lists them, the left
  /// side first. Every supply pin is here, as the board's pinout prints it.
  final List<HeaderPin> header;

  /// What each GPIO is for, when it is more than plain digital. Pins off
  /// the headers are here too, with what holds them.
  final Map<int, Set<PinUse>> uses;

  /// The default I2C pins (sda, scl).
  final (int, int)? i2c;

  /// The default SPI pins (mosi, miso, sck, ss), with ss -1 on a bus that
  /// names none.
  final (int, int, int, int)? spi;

  /// The USB serial pins (tx, rx).
  final (int, int)? serialPins;

  /// What VIN (or VSYS) measures when the board runs from USB.
  final double vinVolts;

  /// The chip model id, or null when the board has no chip model yet.
  final String? chip;

  /// Extra names for GPIOs, upper case: `D9`, `A0` on the Uno and Nano.
  final Map<String, int> aliases;

  /// The analog converter: its bits and its input range at each
  /// attenuation.
  final AdcSpec adc;

  /// The pins with an 8-bit DAC behind them (GPIO 25 and 26 on the ESP32).
  final List<int> dacPins;

  /// The pins with a capacitive touch channel.
  final List<int> touchPins;

  /// The analog pins on a second ADC that does not always read: the
  /// ESP32's, the S3's and the S2's ADC2, which Wi-Fi shares, and the C3's
  /// ADC2, which its errata say not to use.
  final List<int> adc2Pins;

  /// True on the S3, where a finger raises the touch reading; on the ESP32
  /// it lowers it.
  final bool touchRisesWithFinger;

  /// Whether a program runs on a full model of this board's chip.
  bool get hasChipModel => chip != null;

  /// Whether the board has a radio, so a sketch on it joins the circuit's
  /// simulated Wi-Fi.
  bool get hasWifi => source.has(catalog.BoardCap.wifi);

  /// How the simulator runs code on this board, in a line the app shows
  /// beside the simulator.
  String get simulatorNote => hasChipModel
      ? 'Runs the compiled program on a model of the chip.'
      : 'Runs your code, not the real chip. Timing and Wi-Fi are simulated.';

  double get logicVolts => family.volts;
  bool get is3v3 => family.volts < 5;

  /// The GPIO numbers on the headers, lowest first.
  List<int> get gpios {
    final all = {
      for (final p in header)
        if (p.gpio != null) p.gpio!,
    }.toList()..sort();
    return all;
  }

  /// How many places the longer side of the headers has, gaps included.
  int get headerRows {
    final bySide = <String, int>{};
    for (final p in header) {
      bySide[p.side] = (bySide[p.side] ?? 0) > p.place + 1
          ? bySide[p.side]!
          : p.place + 1;
    }
    return bySide.values.fold(0, (a, b) => a > b ? a : b);
  }

  Set<PinUse> usesOf(int gpio) => uses[gpio] ?? const {};

  /// Whether an analog read on [gpio] fails while Wi-Fi is on, and only
  /// then: an ADC unit Wi-Fi shares.
  bool adcBlockedByWifi(int gpio) => source.analogNoWifi(gpio);

  /// Whether an analog read on [gpio] fails whatever the radio does: an
  /// ADC unit the chip's errata say not to use.
  bool adcUnusable(int gpio) =>
      source.adcState(gpio) == catalog.AdcUnitState.unusable;

  /// The header GPIOs that read analog voltages with Wi-Fi on, lowest
  /// first.
  List<int> get analogWithWifi => [
    for (final g in gpios)
      if (source.readsAnalog(g, wifiOn: true)) g,
  ];

  /// What a person calls [gpio] on this board: "D9", "A0", "GP15", "IO27".
  String labelOf(int gpio) {
    for (final p in header) {
      if (p.gpio == gpio) return _displayLabel(p.label, gpio);
    }
    return 'GPIO $gpio';
  }

  String _displayLabel(String label, int gpio) =>
      label.startsWith('pin ') ? 'D$gpio' : label;

  /// Resolves a pin name from a circuit: a printed label, `D<n>`, `A<n>`,
  /// `GP<n>`, `IO<n>`, `GPIO<n>`, a bare GPIO number, or a supply name.
  /// Case does not matter. Null when the board has no such pin.
  BoardPinRef? resolve(String name) {
    final key = name.trim().toUpperCase();
    final rail = _railNames[key];
    if (rail != null) {
      if (rail == Rail.vin && !header.any((p) => p.kind == BoardPinKind.vin)) {
        return null;
      }
      return BoardPinRef.rail(rail, name);
    }
    final alias = aliases[key];
    if (alias != null) return BoardPinRef.gpio(alias, name);
    for (final p in header) {
      if (p.label.toUpperCase() == key) {
        if (p.gpio != null) return BoardPinRef.gpio(p.gpio!, name);
        return switch (p.kind) {
          BoardPinKind.ground => BoardPinRef.rail(Rail.ground, name),
          BoardPinKind.fiveVolt => BoardPinRef.rail(Rail.fiveVolt, name),
          BoardPinKind.threeVolt => BoardPinRef.rail(Rail.threeVolt, name),
          BoardPinKind.vin => BoardPinRef.rail(Rail.vin, name),
          _ => BoardPinRef.other(p.label),
        };
      }
    }
    final m = RegExp(r'^(?:GPIO|GP|IO)?(\d+)$').firstMatch(key);
    if (m != null) {
      final n = int.parse(m.group(1)!);
      if (gpios.contains(n)) return BoardPinRef.gpio(n, name);
    }
    return null;
  }

  double railVolts(Rail rail) => switch (rail) {
    Rail.ground => 0,
    Rail.fiveVolt => 5,
    Rail.threeVolt => 3.3,
    Rail.vin => vinVolts,
  };

  static const _railNames = {
    'GND': Rail.ground,
    'G': Rail.ground,
    'AGND': Rail.ground,
    '5V': Rail.fiveVolt,
    '+5V': Rail.fiveVolt,
    'VBUS': Rail.fiveVolt,
    'VBUS 5V': Rail.fiveVolt,
    'VIN 5V': Rail.fiveVolt,
    '3V3': Rail.threeVolt,
    '3.3V': Rail.threeVolt,
    '+3V3': Rail.threeVolt,
    'VIN': Rail.vin,
    'VSYS': Rail.vin,
  };
}

/// What the simulator does with each pin capability a board file gives.
Set<PinUse> _uses(catalog.Pin p) => {
  if (p.has(catalog.PinCap.analog)) PinUse.analog,
  if (p.analogOnly) PinUse.analogOnly,
  if (p.has(catalog.PinCap.inputOnly)) PinUse.inputOnly,
  if (p.has(catalog.PinCap.strapping)) PinUse.strapping,
  if (p.has(catalog.PinCap.flash)) PinUse.flash,
  if (p.has(catalog.PinCap.serial)) PinUse.serial,
  if (p.has(catalog.PinCap.usb)) PinUse.usb,
  if (p.has(catalog.PinCap.led)) PinUse.led,
  if (p.has(catalog.PinCap.pwm)) PinUse.pwm,
  if (p.has(catalog.PinCap.reserved)) PinUse.reserved,
  if (p.has(catalog.PinCap.radio)) PinUse.radio,
};

/// The header rows of [b], each entry with its side and place.
List<HeaderPin> _header(catalog.Board b) {
  final out = <HeaderPin>[];
  final placed = <String, int>{};
  for (final row in b.physical.rows) {
    var place = placed[row.side] ?? 0;
    for (final e in row.pins) {
      if (!e.isGap) {
        out.add(
          HeaderPin(
            e.label,
            gpio: e.gpio,
            kind: e.gpio != null
                ? BoardPinKind.gpio
                : switch (e.power) {
                    catalog.PowerRail.gnd => BoardPinKind.ground,
                    catalog.PowerRail.v3v3 => BoardPinKind.threeVolt,
                    catalog.PowerRail.v5 => BoardPinKind.fiveVolt,
                    catalog.PowerRail.vin => BoardPinKind.vin,
                    null => BoardPinKind.other,
                  },
            side: row.side,
            place: place,
          ),
        );
      }
      place++;
    }
    placed[row.side] = place;
  }
  return List.unmodifiable(out);
}

/// A resolved board pin: a GPIO, a supply rail, or a pin the simulator does
/// not model (RESET, AREF, EN).
class BoardPinRef {
  const BoardPinRef.gpio(int this.gpio, this.name)
    : rail = null,
      unmodelled = null;
  const BoardPinRef.rail(Rail this.rail, this.name)
    : gpio = null,
      unmodelled = null;
  const BoardPinRef.other(String this.unmodelled)
    : gpio = null,
      rail = null,
      name = unmodelled;

  final int? gpio;
  final Rail? rail;
  final String? unmodelled;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is BoardPinRef &&
      other.gpio == gpio &&
      other.rail == rail &&
      other.unmodelled == unmodelled;

  @override
  int get hashCode => Object.hash(gpio, rail, unmodelled);
}

/// Every board a circuit can name, by id: each catalogue board with a
/// simulator path ready.
final Map<String, BoardSpec> boards = Map.unmodifiable({
  for (final b in catalog.builtInCatalog.boards)
    if (b.simulate.ready.isNotEmpty) b.id: BoardSpec.fromCatalog(b),
});

/// GPIO numbers in words, runs of three or more joined: `0, 2, 4, 12 to
/// 15 and 25 to 27`.
String gpioWords(List<int> gpios) {
  final sorted = [...gpios]..sort();
  final runs = <String>[];
  for (var i = 0; i < sorted.length; i++) {
    var j = i;
    while (j + 1 < sorted.length && sorted[j + 1] == sorted[j] + 1) {
      j++;
    }
    if (j > i + 1) {
      runs.add('${sorted[i]} to ${sorted[j]}');
    } else {
      runs.addAll(['${sorted[i]}', if (j > i) '${sorted[j]}']);
    }
    i = j;
  }
  if (runs.length < 2) return runs.join();
  return '${runs.take(runs.length - 1).join(', ')} and ${runs.last}';
}

/// The board for [id], or null.
BoardSpec? boardById(String id) => boards[id];

/// The ESP32 family's pin model at 3.3 V, default drive strength.
final PinFamily esp32Pins = boards['esp32']!.family;
