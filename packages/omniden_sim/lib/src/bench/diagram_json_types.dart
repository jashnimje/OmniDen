/// The mapping between the `diagram.json` format online simulators use and
/// this simulator's boards and part kinds: each format type, its pin names
/// and its attributes. The format's own type ids are its identifiers, the
/// way driver ids are, so they are kept here, in this one file, and nowhere
/// else in the code.
///
/// A row with no kind or board is a type this simulator has no model of
/// yet: importing one gives a placeholder that keeps the part as it was.
library;

import '../boards/boards.dart';

/// The value the format's reference gives for its `editor` field.
const diagramEditor = 'wokwi';

/// One board type of the format.
class DiagramBoardType {
  const DiagramBoardType(
    this.type,
    this.board, {
    this.gpioPrefix = '',
    this.analogFrom,
    this.rails = const {},
    this.pins = const {},
    this.gpioNames = const {},
    this.note,
    this.export = false,
  });

  final String type;

  /// Our board id, or null when there is no model of it yet.
  final String? board;

  /// How the format writes a GPIO: `13`, `GP13` or `D13`.
  final String gpioPrefix;

  /// The GPIO of A0 on a board whose analog pins the format writes A0, A1.
  final int? analogFrom;

  /// How the format writes each supply pin.
  final Map<Rail, String> rails;

  /// Format pin names our board reads under another name.
  final Map<String, String> pins;

  /// GPIOs the format writes by a name of their own, such as `TX0`.
  final Map<int, String> gpioNames;

  /// How it is only close to the board it opens as, when it is.
  final String? note;

  /// The type our board is written as.
  final bool export;
}

/// One breadboard type of the format and its size here.
class DiagramBreadboardType {
  const DiagramBreadboardType(this.type, this.size);

  final String type;

  /// none, mini, half or full.
  final String size;
}

/// How an attribute's text reads as a property's value.
enum DiagramValue {
  /// A number, with an SI prefix allowed: `1000`, `4.7k`.
  number,

  /// A whole number, in hex when written `0x27`. Written back in hex.
  hex,

  /// A word, read through [DiagramAttr.choices].
  choice,

  /// 0 to 1023 here, 0 to 1 as our property.
  of1023,

  /// Kilo-ohms in the format, ohms here.
  kilo,

  /// Text, the same both sides.
  text,
}

/// One attribute and the property it sets.
class DiagramAttr {
  const DiagramAttr(
    this.attr,
    this.prop, {
    this.value = DiagramValue.number,
    this.choices = const {},
    this.formatDefault,
  });

  final String attr;
  final String prop;
  final DiagramValue value;

  /// For [DiagramValue.choice]: the format's word to ours.
  final Map<String, String> choices;

  /// What the format takes when the attribute is left out, when it is not
  /// what our property defaults to. The import sets the property to it.
  final String? formatDefault;
}

/// A second part one format part becomes, such as the fixed resistor on a
/// light sensor module.
class DiagramCompanion {
  const DiagramCompanion({
    required this.suffix,
    required this.kind,
    this.props = const {},
    this.pins = const {},
    required this.join,
  });

  /// Added to the part's id for the companion's: `ldr1_r`.
  final String suffix;
  final String kind;
  final Map<String, Object?> props;

  /// Format pins that land on the companion, by its pin names.
  final Map<String, String> pins;

  /// The part's pin and the companion's pin a wire inside the module joins.
  final (String, String) join;
}

/// One part type of the format.
class DiagramPartType {
  const DiagramPartType(
    this.type,
    this.kind, {
    this.pins = const {},
    this.otherPins = const [],
    this.attrs = const [],
    this.props = const {},
    this.when,
    this.companion,
    this.label = false,
    this.note,
    this.export = false,
  });

  final String type;

  /// Our part kind, or null when there is no model of it yet.
  final String? kind;

  /// Format pin to our pin. The first format pin listed for one of ours is
  /// the one an export writes.
  final Map<String, String> pins;

  /// The type's other pins, which have no match here.
  final List<String> otherPins;

  final List<DiagramAttr> attrs;

  /// Properties an import sets, so the part behaves as it does there.
  final Map<String, Object?> props;

  /// The attribute and value this row needs, for a type that is two parts:
  /// the 16x2 LCD only with `pins: i2c`.
  final (String, String)? when;

  final DiagramCompanion? companion;

  /// Whether the type's `label` attribute is the part's label.
  final bool label;

  /// How the part here is only close to the format's, when it is.
  final String? note;

  /// The type our kind is written as.
  final bool export;

  /// Every pin the format gives the type.
  Iterable<String> get formatPins => [...pins.keys, ...otherPins];
}

/// The microcontroller boards, from the format's reference list.
const diagramBoardTypes = [
  DiagramBoardType(
    'wokwi-arduino-uno',
    'uno',
    analogFrom: 14,
    rails: {
      Rail.ground: 'GND.1',
      Rail.fiveVolt: '5V',
      Rail.threeVolt: '3.3V',
      Rail.vin: 'VIN',
    },
    export: true,
  ),
  DiagramBoardType(
    'wokwi-arduino-nano',
    'nano',
    analogFrom: 14,
    rails: {
      Rail.ground: 'GND.1',
      Rail.fiveVolt: '5V',
      Rail.threeVolt: '3.3V',
      Rail.vin: 'VIN',
    },
    export: true,
  ),
  DiagramBoardType('wokwi-arduino-mega', null),
  DiagramBoardType('wokwi-attiny85', null),
  DiagramBoardType(
    'wokwi-pi-pico',
    'pico_w',
    gpioPrefix: 'GP',
    rails: {
      Rail.ground: 'GND.1',
      Rail.fiveVolt: 'VBUS',
      Rail.threeVolt: '3V3',
      Rail.vin: 'VSYS',
    },
    note: 'opens as a Pico W, which has the same pins',
  ),
  DiagramBoardType(
    'board-pi-pico-w',
    'pico_w',
    gpioPrefix: 'GP',
    rails: {
      Rail.ground: 'GND.1',
      Rail.fiveVolt: 'VBUS',
      Rail.threeVolt: '3V3',
      Rail.vin: 'VSYS',
    },
    export: true,
  ),
  DiagramBoardType(
    'board-pi-pico-2',
    'pico2_w',
    gpioPrefix: 'GP',
    rails: {
      Rail.ground: 'GND.1',
      Rail.fiveVolt: 'VBUS',
      Rail.threeVolt: '3V3',
      Rail.vin: 'VSYS',
    },
    note: 'opens as a Pico 2 W, which has the same pins',
  ),
  DiagramBoardType(
    'board-pi-pico-2w',
    'pico2_w',
    gpioPrefix: 'GP',
    rails: {
      Rail.ground: 'GND.1',
      Rail.fiveVolt: 'VBUS',
      Rail.threeVolt: '3V3',
      Rail.vin: 'VSYS',
    },
    export: true,
  ),
  DiagramBoardType(
    'board-esp32-devkit-c-v4',
    'esp32',
    rails: {Rail.ground: 'GND.1', Rail.fiveVolt: '5V', Rail.threeVolt: '3V3'},
    export: true,
  ),
  // The older devkit writes its GPIOs D2, D13 and its serial pins TX0 and
  // RX0. Our board's own D2 is a flash pin, so those names are read here.
  DiagramBoardType(
    'wokwi-esp32-devkit-v1',
    'esp32',
    gpioPrefix: 'D',
    rails: {Rail.ground: 'GND.1', Rail.fiveVolt: 'VIN', Rail.threeVolt: '3V3'},
    pins: {'VIN': '5V'},
    gpioNames: {1: 'TX0', 3: 'RX0', 16: 'RX2', 17: 'TX2'},
    note: 'opens as the ESP32 DevKitC, which has the same chip',
  ),
  DiagramBoardType(
    'board-esp32-s3-devkitc-1',
    'esp32s3',
    rails: {Rail.ground: 'GND.1', Rail.fiveVolt: '5V', Rail.threeVolt: '3V3.1'},
    pins: {'G': 'GND'},
    export: true,
  ),
  DiagramBoardType(
    'board-esp32-c3-devkitm-1',
    'esp32c3',
    rails: {
      Rail.ground: 'GND.1',
      Rail.fiveVolt: '5V.1',
      Rail.threeVolt: '3V3.1',
    },
    export: true,
  ),
  DiagramBoardType('board-esp32-c3-rust-1', null),
  DiagramBoardType('board-esp32-c6-devkitc-1', null),
  DiagramBoardType('board-esp32-h2-devkitm-1', null),
  DiagramBoardType('board-esp32-s2-devkitm-1', null),
  DiagramBoardType('board-franzininho-wifi', null),
  DiagramBoardType('board-xiao-esp32-c3', null),
  DiagramBoardType('board-xiao-esp32-c6', null),
  DiagramBoardType('board-xiao-esp32-s3', null),
  DiagramBoardType('board-st-nucleo-c031c6', null),
  DiagramBoardType('board-st-nucleo-l031k6', null),
];

const diagramBreadboardTypes = [
  DiagramBreadboardType('wokwi-breadboard', 'full'),
  DiagramBreadboardType('wokwi-breadboard-half', 'half'),
  DiagramBreadboardType('wokwi-breadboard-mini', 'mini'),
];

const _ledStripAttrs = [DiagramAttr('pixels', 'count', formatDefault: '8')];

/// The parts, from the format's part reference pages.
const diagramPartTypes = [
  DiagramPartType(
    'wokwi-resistor',
    'resistor',
    pins: {'1': 'a', '2': 'b'},
    attrs: [DiagramAttr('value', 'ohms', formatDefault: '1000')],
    export: true,
  ),
  DiagramPartType(
    'wokwi-led',
    'led',
    pins: {'A': 'anode', 'C': 'cathode'},
    attrs: [DiagramAttr('color', 'color', value: DiagramValue.text)],
    label: true,
    export: true,
  ),
  DiagramPartType(
    'wokwi-rgb-led',
    'rgb_led',
    pins: {'R': 'r', 'G': 'g', 'B': 'b', 'COM': 'common'},
    attrs: [
      DiagramAttr(
        'common',
        'common',
        value: DiagramValue.choice,
        choices: {'anode': 'anode', 'cathode': 'cathode'},
        formatDefault: 'anode',
      ),
    ],
    export: true,
  ),
  // Each contact has a leg on the left and one on the right, always joined.
  DiagramPartType(
    'wokwi-pushbutton',
    'button',
    pins: {'1.l': 'a', '1.r': 'a', '2.l': 'b', '2.r': 'b'},
    label: true,
    export: true,
  ),
  DiagramPartType(
    'wokwi-pushbutton-6mm',
    'button',
    pins: {'1.l': 'a', '1.r': 'a', '2.l': 'b', '2.r': 'b'},
    label: true,
  ),
  // At 0 the wiper is at GND, as analogRead reads 0.
  DiagramPartType(
    'wokwi-potentiometer',
    'knob',
    pins: {'GND': 'a', 'SIG': 'wiper', 'VCC': 'b'},
    attrs: [
      DiagramAttr(
        'value',
        'position',
        value: DiagramValue.of1023,
        formatDefault: '0',
      ),
    ],
    export: true,
  ),
  DiagramPartType(
    'wokwi-slide-potentiometer',
    'knob',
    pins: {'GND': 'a', 'SIG': 'wiper', 'VCC': 'b'},
    attrs: [
      DiagramAttr(
        'value',
        'position',
        value: DiagramValue.of1023,
        formatDefault: '0',
      ),
    ],
  ),
  // The module is a light sensor from AO to GND under a 10 kOhm resistor
  // from VCC, so it becomes the two parts. Its DO comparator output has no
  // model.
  DiagramPartType(
    'wokwi-photoresistor-sensor',
    'light_sensor',
    pins: {'AO': 'a', 'GND': 'b'},
    otherPins: ['DO'],
    attrs: [
      DiagramAttr('lux', 'lux', formatDefault: '500'),
      DiagramAttr('rl10', 'r10', value: DiagramValue.kilo, formatDefault: '50'),
      DiagramAttr('gamma', 'gamma'),
    ],
    companion: DiagramCompanion(
      suffix: '_r',
      kind: 'resistor',
      props: {'ohms': 10000},
      pins: {'VCC': 'a'},
      join: ('a', 'b'),
    ),
    note: 'its DO output has no model',
    export: true,
  ),
  DiagramPartType(
    'wokwi-buzzer',
    'buzzer',
    pins: {'2': 'pos', '1': 'neg'},
    export: true,
  ),
  DiagramPartType(
    'wokwi-servo',
    'servo',
    pins: {'PWM': 'signal', 'V+': 'vcc', 'GND': 'gnd'},
    export: true,
  ),
  DiagramPartType(
    'wokwi-lcd1602',
    'lcd1602_i2c',
    when: ('pins', 'i2c'),
    pins: {'GND': 'gnd', 'VCC': 'vcc', 'SDA': 'sda', 'SCL': 'scl'},
    attrs: [
      DiagramAttr(
        'i2cAddress',
        'address',
        value: DiagramValue.hex,
        formatDefault: '0x27',
      ),
    ],
    export: true,
  ),
  // The parallel 16x2 LCD has no model yet.
  DiagramPartType('wokwi-lcd1602', null),
  DiagramPartType('wokwi-lcd2004', null),
  DiagramPartType(
    'wokwi-dht22',
    'dht22',
    pins: {'VCC': 'vcc', 'SDA': 'data', 'GND': 'gnd'},
    otherPins: ['NC'],
    attrs: [
      DiagramAttr('temperature', 'temperature', formatDefault: '24'),
      DiagramAttr('humidity', 'humidity', formatDefault: '40'),
    ],
    export: true,
  ),
  DiagramPartType(
    'wokwi-hc-sr04',
    'hcsr04',
    pins: {'VCC': 'vcc', 'TRIG': 'trig', 'ECHO': 'echo', 'GND': 'gnd'},
    attrs: [DiagramAttr('distance', 'distance_cm', formatDefault: '400')],
    export: true,
  ),
  DiagramPartType(
    'wokwi-pir-motion-sensor',
    'pir',
    pins: {'VCC': 'vcc', 'OUT': 'out', 'GND': 'gnd'},
    attrs: [
      DiagramAttr('delayTime', 'delay_s', formatDefault: '5'),
      DiagramAttr('inhibitTime', 'block_s', formatDefault: '1.2'),
      DiagramAttr(
        'retrigger',
        'trigger',
        value: DiagramValue.choice,
        choices: {'0': 'single', '': 'repeat', '1': 'repeat'},
      ),
    ],
    export: true,
  ),
  // npn switches the relay while IN is high, pnp while it is low.
  DiagramPartType(
    'wokwi-relay-module',
    'relay_module',
    pins: {
      'VCC': 'vcc',
      'GND': 'gnd',
      'IN': 'in',
      'COM': 'com',
      'NO': 'no',
      'NC': 'nc',
    },
    attrs: [
      DiagramAttr(
        'transistor',
        'trigger',
        value: DiagramValue.choice,
        choices: {'npn': 'high', 'pnp': 'low'},
        formatDefault: 'npn',
      ),
    ],
    export: true,
  ),
  DiagramPartType(
    'wokwi-74hc595',
    'shift_register_74hc595',
    pins: {
      'DS': 'ser',
      'SHCP': 'srclk',
      'STCP': 'rclk',
      'OE': 'oe',
      'Q0': 'q0',
      'Q1': 'q1',
      'Q2': 'q2',
      'Q3': 'q3',
      'Q4': 'q4',
      'Q5': 'q5',
      'Q6': 'q6',
      'Q7': 'q7',
      'Q7S': 'q7s',
      'MR': 'srclr',
      'GND': 'gnd',
      'VCC': 'vcc',
    },
    export: true,
  ),
  // The sensor there answers without a pull-up on DQ, so it gets the one a
  // module board has.
  DiagramPartType(
    'wokwi-ds18b20',
    'ds18b20',
    pins: {'VCC': 'vcc', 'DQ': 'dq', 'GND': 'gnd'},
    attrs: [DiagramAttr('temperature', 'temperature', formatDefault: '22')],
    props: {'pullup': true},
    export: true,
  ),
  DiagramPartType(
    'board-ssd1306',
    'ssd1306',
    pins: {'GND': 'gnd', 'VCC': 'vcc', 'SCL': 'scl', 'SDA': 'sda'},
    attrs: [
      DiagramAttr(
        'i2cAddress',
        'address',
        value: DiagramValue.hex,
        formatDefault: '0x3c',
      ),
    ],
    export: true,
  ),
  DiagramPartType(
    'wokwi-ssd1306',
    'ssd1306',
    pins: {'GND': 'gnd', 'VIN': 'vcc', 'CLK': 'scl', 'DATA': 'sda'},
    otherPins: ['DC', 'RST', 'CS', '3V3'],
    attrs: [
      DiagramAttr(
        'i2cAddress',
        'address',
        value: DiagramValue.hex,
        formatDefault: '0x3c',
      ),
    ],
  ),
  // A strip's second VDD and VSS are joined to its first inside it.
  DiagramPartType(
    'wokwi-led-strip',
    'led_strip',
    pins: {
      'VDD': 'vcc',
      'DIN': 'din',
      'VSS': 'gnd',
      'VDD.2': 'vcc',
      'VSS.2': 'gnd',
    },
    otherPins: ['DOUT'],
    attrs: _ledStripAttrs,
    export: true,
  ),
  DiagramPartType(
    'wokwi-neopixel',
    'led_strip',
    pins: {'VDD': 'vcc', 'DIN': 'din', 'VSS': 'gnd'},
    otherPins: ['DOUT'],
    props: {'count': 1},
  ),
  DiagramPartType(
    'wokwi-led-ring',
    'led_strip',
    pins: {'VCC': 'vcc', 'DIN': 'din', 'GND': 'gnd'},
    otherPins: ['DOUT'],
    attrs: [DiagramAttr('pixels', 'count', formatDefault: '16')],
    note: 'its pixels are drawn in a row',
  ),
  // No model yet. Each row is the slot to fill in when the part kind is
  // added, with the format's pins.
  DiagramPartType('wokwi-slide-switch', null, otherPins: ['1', '2', '3']),
  DiagramPartType(
    'wokwi-7segment',
    null,
    otherPins: [
      'A', 'B', 'C', 'D', 'E', 'F', 'G', 'DP', 'COM', //
      'DIG1', 'DIG2', 'DIG3', 'DIG4', 'CLN',
    ],
  ),
  DiagramPartType(
    'wokwi-tm1637-7segment',
    null,
    otherPins: ['CLK', 'DIO', 'VCC', 'GND'],
  ),
  DiagramPartType(
    'wokwi-membrane-keypad',
    null,
    otherPins: ['R1', 'R2', 'R3', 'R4', 'C1', 'C2', 'C3', 'C4'],
  ),
  DiagramPartType(
    'wokwi-ky-040',
    null,
    otherPins: ['CLK', 'DT', 'SW', 'VCC', 'GND'],
  ),
  DiagramPartType(
    'wokwi-ir-receiver',
    'ir_receiver',
    pins: {'GND': 'gnd', 'VCC': 'vcc', 'DAT': 'out'},
    export: true,
  ),
  DiagramPartType('wokwi-ir-remote', 'ir_remote', export: true),
];

/// The board types by type id.
final Map<String, DiagramBoardType> diagramBoardByType = {
  for (final b in diagramBoardTypes) b.type: b,
};

/// The breadboard types by type id.
final Map<String, DiagramBreadboardType> diagramBreadboardByType = {
  for (final b in diagramBreadboardTypes) b.type: b,
};

/// The rows for a type: most types have one, the 16x2 LCD two.
List<DiagramPartType> diagramRowsOf(String type) => [
  for (final t in diagramPartTypes)
    if (t.type == type) t,
];

/// The type our board is written as, or null when the format has none.
DiagramBoardType? diagramTypeOfBoard(String board) =>
    diagramBoardTypes.where((b) => b.board == board && b.export).firstOrNull;

/// The type our part kind is written as, or null when the format has none.
DiagramPartType? diagramTypeOfKind(String kind) =>
    diagramPartTypes.where((t) => t.kind == kind && t.export).firstOrNull;

/// The breadboard type of a size, or null for none.
DiagramBreadboardType? diagramTypeOfBreadboard(String size) =>
    diagramBreadboardTypes.where((b) => b.size == size).firstOrNull;
