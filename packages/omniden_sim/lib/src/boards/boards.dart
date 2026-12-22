/// The boards a circuit can name, with the electrical facts the solver and
/// the checks need.
///
/// Ids, names and header pins match the app's board maps
/// (`packages/omniden_app/lib/ui/boards/board_maps.dart`), so a circuit names
/// a board and its pins the way the app draws them.
library;

/// How a board's GPIO pins behave electrically. The figures are typical
/// values from each chip's datasheet, read off its output-voltage curves.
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

/// ATmega328P at 5 V: about 0.5 V drop at 20 mA, 40 mA absolute maximum,
/// 20 to 50 kOhm pull-ups.
const avr5v = PinFamily(
  id: 'avr-5v',
  volts: 5,
  outputOhms: 25,
  ratedMilliamps: 20,
  maxMilliamps: 40,
  pullUpOhms: 35000,
);

/// ESP32 family at 3.3 V, default drive strength.
const esp32Pins = PinFamily(
  id: 'esp32-3v3',
  volts: 3.3,
  outputOhms: 33,
  ratedMilliamps: 20,
  maxMilliamps: 40,
  pullUpOhms: 45000,
  pullDownOhms: 45000,
  maxInputVolts: 3.6,
);

/// ESP8266 at 3.3 V: 12 mA drive.
const esp8266Pins = PinFamily(
  id: 'esp8266-3v3',
  volts: 3.3,
  outputOhms: 40,
  ratedMilliamps: 12,
  maxMilliamps: 20,
  pullUpOhms: 50000,
  pullDownOhms: 50000,
  maxInputVolts: 3.6,
);

/// RP2040 and RP2350 at 3.3 V, drive strength set as high as it goes
/// (12 mA). Lower settings are not modelled yet.
const rp2Pins = PinFamily(
  id: 'rp2-3v3',
  volts: 3.3,
  outputOhms: 50,
  ratedMilliamps: 12,
  maxMilliamps: 16,
  pullUpOhms: 50000,
  pullDownOhms: 50000,
  maxInputVolts: 3.6,
);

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

  /// (volts that read 0, volts that read full scale) for attenuation codes
  /// 0 to 3: 0, 2.5, 6 and 11 dB (12 dB on the S3 and C3).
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

/// The ESP32's ADC1 and ADC2: about 0.1 V reads 0, and full scale is
/// 1.1, 1.5, 2.2 and 3.1 V at 0, 2.5, 6 and 11 dB.
const esp32Adc = AdcSpec(
  bits: 12,
  ranges: [(0.1, 1.1), (0.1, 1.5), (0.15, 2.2), (0.15, 3.1)],
);

/// The ESP32-S3's ADC: 0 V reads 0, and full scale is 0.95, 1.25, 1.75
/// and 3.1 V.
const esp32s3Adc = AdcSpec(
  bits: 12,
  ranges: [(0, 0.95), (0, 1.25), (0, 1.75), (0, 3.1)],
);

/// The ESP32-C3's ADC: full scale 0.75, 1.05, 1.3 and 2.5 V.
const esp32c3Adc = AdcSpec(
  bits: 12,
  ranges: [(0, 0.75), (0, 1.05), (0, 1.3), (0, 2.5)],
);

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

  /// PWM output from a hardware timer.
  pwm,
}

class HeaderPin {
  const HeaderPin(this.label, {this.gpio, this.kind = BoardPinKind.other});

  final String label;
  final int? gpio;
  final BoardPinKind kind;
}

class BoardSpec {
  BoardSpec({
    required this.id,
    required this.name,
    required this.family,
    required this.header,
    this.uses = const {},
    this.i2c,
    this.spi,
    this.serialPins,
    this.vinVolts = 4.6,
    this.chip,
    this.aliases = const {},
    this.adc = const AdcSpec.fixed(bits: 10, fullScale: 5),
    this.dacPins = const [],
    this.touchPins = const [],
    this.adc2Pins = const [],
    this.touchRisesWithFinger = false,
  });

  final String id;
  final String name;
  final PinFamily family;

  /// Every header pin, left header then right, as the app draws them.
  final List<HeaderPin> header;

  /// What each GPIO is for, when it is more than plain digital.
  final Map<int, Set<PinUse>> uses;

  /// The default I2C pins (sda, scl).
  final (int, int)? i2c;

  /// The default SPI pins (mosi, miso, sck, ss).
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

  /// The ESP32's second ADC, which cannot read while Wi-Fi is on.
  final List<int> adc2Pins;

  /// True on the S3, where a finger raises the touch reading; on the ESP32
  /// it lowers it.
  final bool touchRisesWithFinger;

  /// Whether a program runs on a full model of this board's chip.
  bool get hasChipModel => chip != null;

  /// Whether the board has a radio, so a sketch on it joins the circuit's
  /// simulated Wi-Fi: every board here but the AVR ones.
  bool get hasWifi => family != avr5v;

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

  Set<PinUse> usesOf(int gpio) => uses[gpio] ?? const {};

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

const _g = BoardPinKind.ground;
const _v5 = BoardPinKind.fiveVolt;
const _v3 = BoardPinKind.threeVolt;

HeaderPin _gp(int n) => HeaderPin('GP$n', gpio: n);
HeaderPin _io(int n) => HeaderPin('IO$n', gpio: n);
HeaderPin _d(int n) => HeaderPin('pin $n', gpio: n);
HeaderPin _a(int n) => HeaderPin('A$n', gpio: 14 + n);

Map<int, Set<PinUse>> _merge(List<(Iterable<int>, PinUse)> parts) {
  final out = <int, Set<PinUse>>{};
  for (final (pins, use) in parts) {
    for (final p in pins) {
      out.putIfAbsent(p, () => {}).add(use);
    }
  }
  return out;
}

Map<String, int> _arduinoAliases(int analogCount) => {
  for (var n = 0; n <= 13; n++) 'D$n': n,
  for (var n = 0; n < analogCount; n++) 'A$n': 14 + n,
};

Iterable<int> _range(int from, int to) => [for (var i = from; i <= to; i++) i];

final _uno = BoardSpec(
  id: 'uno',
  name: 'Uno',
  family: avr5v,
  chip: 'atmega328p',
  header: [
    const HeaderPin('NC'),
    const HeaderPin('IOREF'),
    const HeaderPin('RESET'),
    const HeaderPin('3.3V', kind: _v3),
    const HeaderPin('5V', kind: _v5),
    const HeaderPin('GND', kind: _g),
    const HeaderPin('VIN', kind: BoardPinKind.vin),
    for (var n = 0; n <= 5; n++) _a(n),
    const HeaderPin('SCL', gpio: 19),
    const HeaderPin('SDA', gpio: 18),
    const HeaderPin('AREF'),
    for (var n = 13; n >= 0; n--) _d(n),
  ],
  aliases: _arduinoAliases(6),
  uses: _merge([
    (_range(14, 19), PinUse.analog),
    ([0, 1], PinUse.serial),
    ([13], PinUse.led),
    ([3, 5, 6, 9, 10, 11], PinUse.pwm),
  ]),
  i2c: (18, 19),
  spi: (11, 12, 13, 10),
  serialPins: (1, 0),
);

final _nano = BoardSpec(
  id: 'nano',
  name: 'Nano',
  family: avr5v,
  chip: 'atmega328p',
  header: [
    _d(13),
    const HeaderPin('+3V3', kind: _v3),
    const HeaderPin('AREF'),
    for (var n = 0; n <= 7; n++) _a(n),
    const HeaderPin('+5V', kind: _v5),
    const HeaderPin('RESET'),
    const HeaderPin('GND', kind: _g),
    const HeaderPin('VIN', kind: BoardPinKind.vin),
    for (var n = 12; n >= 2; n--) _d(n),
    _d(0),
    _d(1),
  ],
  aliases: _arduinoAliases(8),
  uses: _merge([
    (_range(14, 21), PinUse.analog),
    ([20, 21], PinUse.analogOnly),
    ([0, 1], PinUse.serial),
    ([13], PinUse.led),
    ([3, 5, 6, 9, 10, 11], PinUse.pwm),
  ]),
  i2c: (18, 19),
  spi: (11, 12, 13, 10),
  serialPins: (1, 0),
);

List<HeaderPin> _picoHeader() => [
  for (final n in [0, 1]) _gp(n),
  const HeaderPin('GND', kind: _g),
  for (final n in [2, 3, 4, 5]) _gp(n),
  for (final n in [6, 7, 8, 9]) _gp(n),
  for (final n in [10, 11, 12, 13]) _gp(n),
  for (final n in [14, 15]) _gp(n),
  const HeaderPin('VBUS 5V', kind: _v5),
  const HeaderPin('VSYS', kind: BoardPinKind.vin),
  const HeaderPin('3V3_EN'),
  const HeaderPin('3V3', kind: _v3),
  const HeaderPin('ADC_VREF'),
  _gp(28),
  _gp(27),
  _gp(26),
  const HeaderPin('RUN'),
  _gp(22),
  for (final n in [21, 20, 19, 18, 17, 16]) _gp(n),
];

BoardSpec _pico(String id, String name) => BoardSpec(
  id: id,
  name: name,
  family: rp2Pins,
  header: _picoHeader(),
  vinVolts: 4.7,
  uses: _merge([
    ([26, 27, 28], PinUse.analog),
    (_range(0, 22).followedBy([26, 27, 28]), PinUse.pwm),
  ]),
  i2c: (4, 5),
  spi: (19, 16, 18, 17),
  serialPins: (0, 1),
  adc: const AdcSpec.fixed(bits: 12, fullScale: 3.3),
);

final _esp32 = BoardSpec(
  id: 'esp32',
  name: 'ESP32 DevKitC',
  family: esp32Pins,
  vinVolts: 5,
  header: [
    const HeaderPin('3V3', kind: _v3),
    const HeaderPin('EN'),
    const HeaderPin('VP', gpio: 36),
    const HeaderPin('VN', gpio: 39),
    for (final n in [34, 35, 32, 33, 25, 26, 27, 14, 12]) _io(n),
    const HeaderPin('GND', kind: _g),
    _io(13),
    const HeaderPin('D2', gpio: 9),
    const HeaderPin('D3', gpio: 10),
    const HeaderPin('CMD', gpio: 11),
    const HeaderPin('5V', kind: _v5),
    _io(23),
    _io(22),
    const HeaderPin('TX', gpio: 1),
    const HeaderPin('RX', gpio: 3),
    _io(21),
    for (final n in [19, 18, 5, 17, 16, 4, 0, 2, 15]) _io(n),
    const HeaderPin('D1', gpio: 8),
    const HeaderPin('D0', gpio: 7),
    const HeaderPin('CLK', gpio: 6),
  ],
  uses: _merge([
    (
      [32, 33, 34, 35, 36, 39, 0, 2, 4, 12, 13, 14, 15, 25, 26, 27],
      PinUse.analog,
    ),
    ([34, 35, 36, 39], PinUse.inputOnly),
    ([0, 2, 5, 12, 15], PinUse.strapping),
    (_range(6, 11), PinUse.flash),
    ([1, 3], PinUse.serial),
  ]),
  i2c: (21, 22),
  spi: (23, 19, 18, 5),
  serialPins: (1, 3),
  adc: esp32Adc,
  dacPins: const [25, 26],
  touchPins: const [4, 0, 2, 15, 13, 12, 14, 27, 33, 32],
  adc2Pins: const [0, 2, 4, 12, 13, 14, 15, 25, 26, 27],
);

HeaderPin _s3(int n) => HeaderPin('$n', gpio: n);

final _esp32s3 = BoardSpec(
  id: 'esp32s3',
  name: 'ESP32-S3 DevKitC-1',
  family: esp32Pins,
  vinVolts: 5,
  header: [
    const HeaderPin('3V3', kind: _v3),
    const HeaderPin('RST'),
    for (final n in [4, 5, 6, 7, 15, 16, 17, 18, 8, 3, 46, 9, 10, 11, 12, 13])
      _s3(n),
    _s3(14),
    const HeaderPin('5V', kind: _v5),
    const HeaderPin('G', kind: _g),
    const HeaderPin('TX', gpio: 43),
    const HeaderPin('RX', gpio: 44),
    for (final n in [1, 2, 42, 41, 40, 39, 38, 37, 36, 35, 0, 45, 48, 47])
      _s3(n),
    for (final n in [21, 20, 19]) _s3(n),
  ],
  uses: _merge([
    (_range(1, 20), PinUse.analog),
    ([0, 3, 45, 46], PinUse.strapping),
    ([35, 36, 37], PinUse.flash),
    ([19, 20], PinUse.usb),
    ([38], PinUse.led),
    ([43, 44], PinUse.serial),
  ]),
  i2c: (8, 9),
  spi: (11, 13, 12, 10),
  serialPins: (43, 44),
  adc: esp32s3Adc,
  touchPins: const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14],
  adc2Pins: _range(11, 20).toList(),
  touchRisesWithFinger: true,
);

final _esp32c3 = BoardSpec(
  id: 'esp32c3',
  name: 'ESP32-C3 DevKitM-1',
  family: esp32Pins,
  vinVolts: 5,
  header: [
    const HeaderPin('GND', kind: _g),
    const HeaderPin('3V3', kind: _v3),
    _io(2),
    _io(3),
    const HeaderPin('RST'),
    _io(0),
    _io(1),
    _io(10),
    const HeaderPin('5V', kind: _v5),
    const HeaderPin('TX', gpio: 21),
    const HeaderPin('RX', gpio: 20),
    for (final n in [9, 8, 7, 6, 5, 4, 18, 19]) _io(n),
  ],
  uses: _merge([
    ([0, 1, 2, 3, 4, 5], PinUse.analog),
    ([2, 8, 9], PinUse.strapping),
    ([8], PinUse.led),
    (_range(12, 17), PinUse.flash),
    ([18, 19], PinUse.usb),
    ([20, 21], PinUse.serial),
  ]),
  i2c: (8, 9),
  spi: (6, 5, 4, 7),
  serialPins: (21, 20),
  adc: esp32c3Adc,
);

final _esp8266Uses = _merge([
  ([17], PinUse.analog),
  ([17], PinUse.analogOnly),
  ([0, 2, 15], PinUse.strapping),
  (_range(6, 11), PinUse.flash),
  ([1, 3], PinUse.serial),
  ([2], PinUse.led),
]);

final _nodeMcu = BoardSpec(
  id: 'esp8266',
  name: 'ESP8266 NodeMCU',
  family: esp8266Pins,
  vinVolts: 5,
  header: [
    const HeaderPin('A0', gpio: 17),
    const HeaderPin('RSV'),
    const HeaderPin('SD3', gpio: 10),
    const HeaderPin('SD2', gpio: 9),
    const HeaderPin('SD1', gpio: 8),
    const HeaderPin('CMD', gpio: 11),
    const HeaderPin('SD0', gpio: 7),
    const HeaderPin('CLK', gpio: 6),
    const HeaderPin('GND', kind: _g),
    const HeaderPin('3V3', kind: _v3),
    const HeaderPin('EN'),
    const HeaderPin('RST'),
    const HeaderPin('Vin 5V', kind: _v5),
    const HeaderPin('D0', gpio: 16),
    const HeaderPin('D1', gpio: 5),
    const HeaderPin('D2', gpio: 4),
    const HeaderPin('D3', gpio: 0),
    const HeaderPin('D4', gpio: 2),
    const HeaderPin('D5', gpio: 14),
    const HeaderPin('D6', gpio: 12),
    const HeaderPin('D7', gpio: 13),
    const HeaderPin('D8', gpio: 15),
    const HeaderPin('RX', gpio: 3),
    const HeaderPin('TX', gpio: 1),
  ],
  uses: _esp8266Uses,
  i2c: (4, 5),
  spi: (13, 12, 14, 15),
  serialPins: (1, 3),
  adc: const AdcSpec.fixed(bits: 10, fullScale: 3.2),
);

final _d1Mini = BoardSpec(
  id: 'd1_mini',
  name: 'D1 mini',
  family: esp8266Pins,
  vinVolts: 5,
  header: [
    const HeaderPin('RST'),
    const HeaderPin('A0', gpio: 17),
    const HeaderPin('D0', gpio: 16),
    const HeaderPin('D5', gpio: 14),
    const HeaderPin('D6', gpio: 12),
    const HeaderPin('D7', gpio: 13),
    const HeaderPin('D8', gpio: 15),
    const HeaderPin('3V3', kind: _v3),
    const HeaderPin('TX', gpio: 1),
    const HeaderPin('RX', gpio: 3),
    const HeaderPin('D1', gpio: 5),
    const HeaderPin('D2', gpio: 4),
    const HeaderPin('D3', gpio: 0),
    const HeaderPin('D4', gpio: 2),
    const HeaderPin('GND', kind: _g),
    const HeaderPin('5V', kind: _v5),
  ],
  uses: _esp8266Uses,
  i2c: (4, 5),
  spi: (13, 12, 14, 15),
  serialPins: (1, 3),
  adc: const AdcSpec.fixed(bits: 10, fullScale: 3.2),
);

/// Every board a circuit can name, by id.
final Map<String, BoardSpec> boards = {
  for (final b in [
    _uno,
    _nano,
    _pico('pico_w', 'Pico W'),
    _pico('pico2_w', 'Pico 2 W'),
    _esp32,
    _esp32s3,
    _esp32c3,
    _nodeMcu,
    _d1Mini,
  ])
    b.id: b,
};

/// The board for [id], or null.
BoardSpec? boardById(String id) => boards[id];
