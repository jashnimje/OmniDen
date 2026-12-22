/// Every kind of part a circuit can declare, with its pins, properties and
/// controls. `FORMAT.md` lists the same, for people.
library;

import 'actuators.dart';
import 'catalog_modules.dart';
import 'catalog_radio.dart';
import 'level_shifter.dart';
import 'inputs.dart';
import 'lcd.dart';
import 'leds.dart';
import 'part.dart';
import 'passives.dart';
import 'placeholder.dart';
import 'sensors.dart';

const _p = PinRole.passive;

final List<PartKind> partKinds = [
  PartKind(
    id: 'resistor',
    name: 'Resistor',
    short: 'Resistor',
    pins: const [
      PinDef('a', _p, aliases: ['1']),
      PinDef('b', _p, aliases: ['2']),
    ],
    props: const [
      PropDef(
        'ohms',
        PropType.number,
        required: true,
        min: 0.01,
        max: 1e9,
        unit: 'Ohm',
      ),
    ],
    create: ResistorModel.new,
  ),
  PartKind(
    id: 'led',
    name: 'LED',
    short: 'LED',
    pins: const [
      PinDef('anode', _p, aliases: ['+', 'a', 'long']),
      PinDef('cathode', _p, aliases: ['-', 'k', 'c', 'short']),
    ],
    props: [
      PropDef(
        'color',
        PropType.choice,
        defaultValue: 'red',
        choices: ledColours.keys.toList(),
      ),
      const PropDef(
        'vf',
        PropType.number,
        min: 0.5,
        max: 5,
        unit: 'V',
        help: 'Forward voltage at the knee. Defaults by colour.',
      ),
      const PropDef(
        'rs',
        PropType.number,
        min: 0,
        max: 1000,
        unit: 'Ohm',
        help: 'Series resistance above the knee. Defaults by colour.',
      ),
      const PropDef(
        'max_ma',
        PropType.number,
        defaultValue: 20,
        min: 1,
        max: 1000,
        unit: 'mA',
      ),
    ],
    create: LedModel.new,
  ),
  PartKind(
    id: 'rgb_led',
    name: 'RGB LED',
    short: 'RGB LED',
    pins: const [
      PinDef('r', _p, aliases: ['red']),
      PinDef('g', _p, aliases: ['green']),
      PinDef('b', _p, aliases: ['blue']),
      PinDef('common', _p, aliases: ['com']),
    ],
    props: const [
      PropDef(
        'common',
        PropType.choice,
        defaultValue: 'cathode',
        choices: ['cathode', 'anode'],
      ),
      PropDef(
        'max_ma',
        PropType.number,
        defaultValue: 20,
        min: 1,
        max: 1000,
        unit: 'mA',
      ),
    ],
    create: RgbLedModel.new,
  ),
  PartKind(
    id: 'button',
    name: 'Push button',
    short: 'Button',
    pins: const [
      PinDef('a', _p, aliases: ['1']),
      PinDef('b', _p, aliases: ['2']),
    ],
    props: const [
      PropDef(
        'bounce_ms',
        PropType.number,
        defaultValue: 0,
        min: 0,
        max: 50,
        unit: 'ms',
        help: 'How long the contacts chatter on each press and release.',
      ),
    ],
    controls: const [
      ControlDef('pressed', ControlKind.momentary, label: 'Press'),
    ],
    create: ButtonModel.new,
  ),
  PartKind(
    id: 'knob',
    name: 'Knob (potentiometer)',
    short: 'Knob',
    pins: const [
      PinDef('a', _p, aliases: ['1']),
      PinDef('wiper', _p, aliases: ['w', '2']),
      PinDef('b', _p, aliases: ['3']),
    ],
    props: const [
      PropDef(
        'ohms',
        PropType.number,
        defaultValue: 10000,
        min: 10,
        max: 1e7,
        unit: 'Ohm',
      ),
      PropDef('position', PropType.number, defaultValue: 0.5, min: 0, max: 1),
    ],
    controls: const [ControlDef('position', ControlKind.range, label: 'Turn')],
    create: KnobModel.new,
  ),
  PartKind(
    id: 'light_sensor',
    name: 'Light sensor (photoresistor)',
    short: 'Light sensor',
    pins: const [
      PinDef('a', _p, aliases: ['1']),
      PinDef('b', _p, aliases: ['2']),
    ],
    props: const [
      PropDef(
        'lux',
        PropType.number,
        defaultValue: 300,
        min: 0,
        max: 100000,
        unit: 'lx',
      ),
      PropDef(
        'r10',
        PropType.number,
        defaultValue: 10000,
        min: 100,
        max: 1e6,
        unit: 'Ohm',
        help: 'Resistance at 10 lux.',
      ),
      PropDef('gamma', PropType.number, defaultValue: 0.7, min: 0.3, max: 1.2),
      PropDef(
        'dark_ohms',
        PropType.number,
        defaultValue: 1e6,
        min: 1000,
        max: 1e8,
        unit: 'Ohm',
      ),
    ],
    controls: const [
      ControlDef(
        'lux',
        ControlKind.range,
        max: 100000,
        unit: 'lx',
        label: 'Light',
      ),
    ],
    create: LightSensorModel.new,
  ),
  PartKind(
    id: 'buzzer',
    name: 'Buzzer',
    short: 'Buzzer',
    pins: const [
      PinDef('pos', _p, aliases: ['+']),
      PinDef('neg', _p, aliases: ['-']),
    ],
    props: const [
      PropDef(
        'type',
        PropType.choice,
        defaultValue: 'passive',
        choices: ['passive', 'active'],
      ),
      PropDef(
        'drive',
        PropType.choice,
        defaultValue: 'piezo',
        choices: ['piezo', 'magnetic'],
      ),
      PropDef(
        'frequency',
        PropType.number,
        defaultValue: 2300,
        min: 100,
        max: 10000,
        unit: 'Hz',
        help: 'The tone of an active buzzer.',
      ),
    ],
    create: BuzzerModel.new,
  ),
  PartKind(
    id: 'servo',
    name: 'Servo',
    short: 'Servo',
    pins: const [
      PinDef('signal', PinRole.input, aliases: ['sig', 'pwm']),
      PinDef('vcc', PinRole.power, aliases: ['+', 'v+']),
      PinDef('gnd', PinRole.ground, aliases: ['-']),
    ],
    props: const [
      PropDef(
        'min_us',
        PropType.number,
        defaultValue: 544,
        min: 100,
        max: 3000,
        unit: 'us',
      ),
      PropDef(
        'max_us',
        PropType.number,
        defaultValue: 2400,
        min: 100,
        max: 3000,
        unit: 'us',
      ),
      PropDef(
        'angle',
        PropType.number,
        defaultValue: 90,
        min: 0,
        max: 180,
        unit: 'degrees',
      ),
      PropDef(
        'degrees_per_second',
        PropType.number,
        defaultValue: 600,
        min: 10,
        max: 10000,
      ),
    ],
    supplyMin: 4.0,
    supplyMax: 6.0,
    create: ServoModel.new,
  ),
  PartKind(
    id: 'lcd1602_i2c',
    name: '16x2 LCD with I2C backpack',
    short: 'LCD 16x2',
    pins: const [
      PinDef('gnd', PinRole.ground),
      PinDef('vcc', PinRole.power),
      PinDef('sda', PinRole.i2cData),
      PinDef('scl', PinRole.i2cClock),
    ],
    props: const [
      PropDef(
        'address',
        PropType.integer,
        defaultValue: 0x27,
        min: 0x20,
        max: 0x3f,
      ),
      PropDef('columns', PropType.integer, defaultValue: 16, min: 8, max: 40),
      PropDef('rows', PropType.integer, defaultValue: 2, min: 1, max: 4),
    ],
    supplyMin: 4.5,
    supplyMax: 5.5,
    create: LcdI2cModel.new,
  ),
  PartKind(
    id: 'dht22',
    name: 'DHT22 temperature and humidity sensor',
    short: 'DHT22',
    pins: const [
      PinDef('vcc', PinRole.power, aliases: ['+']),
      PinDef('data', PinRole.openDrain, aliases: ['out', 'sda']),
      PinDef('gnd', PinRole.ground, aliases: ['-']),
    ],
    props: const [
      PropDef(
        'temperature',
        PropType.number,
        defaultValue: 22.5,
        min: -40,
        max: 80,
        unit: 'C',
      ),
      PropDef(
        'humidity',
        PropType.number,
        defaultValue: 45,
        min: 0,
        max: 100,
        unit: '%',
      ),
      PropDef(
        'pullup',
        PropType.boolean,
        defaultValue: true,
        help: 'The module has its own 10 kOhm pull-up on data. A bare sensor does not.',
      ),
    ],
    controls: const [
      ControlDef(
        'temperature',
        ControlKind.range,
        min: -40,
        max: 80,
        unit: 'C',
      ),
      ControlDef('humidity', ControlKind.range, min: 0, max: 100, unit: '%'),
    ],
    supplyMin: 3.3,
    supplyMax: 6.0,
    create: Dht22Model.new,
  ),
  PartKind(
    id: 'hcsr04',
    name: 'HC-SR04 ultrasonic distance sensor',
    short: 'Distance sensor',
    pins: const [
      PinDef('vcc', PinRole.power),
      PinDef('trig', PinRole.input),
      PinDef('echo', PinRole.output),
      PinDef('gnd', PinRole.ground),
    ],
    props: const [
      PropDef(
        'distance_cm',
        PropType.number,
        defaultValue: 100,
        min: 0,
        max: 1000,
        unit: 'cm',
      ),
      PropDef(
        'air_temperature',
        PropType.number,
        defaultValue: 20,
        min: -20,
        max: 50,
        unit: 'C',
      ),
    ],
    controls: const [
      ControlDef(
        'distance_cm',
        ControlKind.range,
        min: 2,
        max: 400,
        unit: 'cm',
      ),
    ],
    supplyMin: 4.5,
    supplyMax: 5.5,
    create: HcSr04Model.new,
  ),
  PartKind(
    id: 'diode',
    name: 'Diode',
    short: 'Diode',
    pins: const [
      PinDef('anode', _p, aliases: ['a', '+']),
      PinDef('cathode', _p, aliases: ['k', 'c', '-']),
    ],
    props: const [
      PropDef(
        'model',
        PropType.choice,
        defaultValue: '1n4007',
        choices: ['1n4148', '1n4007', '1n5819'],
      ),
    ],
    create: DiodeModel.new,
  ),
  PartKind(
    id: 'capacitor',
    name: 'Capacitor',
    short: 'Capacitor',
    pins: const [
      PinDef('a', _p, aliases: ['+', '1']),
      PinDef('b', _p, aliases: ['-', '2']),
    ],
    props: const [
      PropDef(
        'farads',
        PropType.number,
        defaultValue: 100e-9,
        min: 1e-12,
        max: 1,
        unit: 'F',
      ),
    ],
    create: CapacitorModel.new,
  ),
  PartKind(
    id: 'motor',
    name: 'DC motor',
    short: 'DC motor',
    pins: const [
      PinDef('a', _p, aliases: ['+', '1']),
      PinDef('b', _p, aliases: ['-', '2']),
    ],
    props: const [
      PropDef(
        'ohms',
        PropType.number,
        defaultValue: 10,
        min: 0.5,
        max: 10000,
        unit: 'Ohm',
        help: 'Winding resistance: the stall current is the supply over this.',
      ),
      PropDef(
        'rated_volts',
        PropType.number,
        defaultValue: 5,
        min: 1,
        max: 48,
        unit: 'V',
      ),
      PropDef('rpm', PropType.number, defaultValue: 10000, min: 1, max: 100000),
    ],
    create: MotorModel.new,
  ),
  PartKind(
    id: 'relay',
    name: 'Relay (bare)',
    short: 'Relay',
    pins: const [
      PinDef('coil1', _p, aliases: ['coil+']),
      PinDef('coil2', _p, aliases: ['coil-']),
      PinDef('com', _p),
      PinDef('no', _p, optional: true),
      PinDef('nc', _p, optional: true),
    ],
    props: const [
      PropDef(
        'coil_ohms',
        PropType.number,
        defaultValue: 70,
        min: 1,
        max: 100000,
        unit: 'Ohm',
      ),
      PropDef(
        'coil_volts',
        PropType.number,
        defaultValue: 5,
        min: 1,
        max: 48,
        unit: 'V',
      ),
    ],
    create: RelayModel.new,
  ),
  ...moduleKinds,
  ...radioKinds,
  levelShifterKind,
];

/// The kinds by id, with the placeholder an import holds for a part with no
/// model yet, which is not in [partKinds] and so not in the library.
final Map<String, PartKind> partKindById = {
  for (final k in [...partKinds, placeholderKind]) k.id: k,
};

/// What a person calls a part: its own [label] when it has one, else its
/// kind and its number ("LED 1", "Push button 2", "Knob 1"), never the
/// circuit's id ("led1", "btn1"). Problems and the app both name parts
/// with it.
String partDisplayName(String id, {String? kind, String? label}) {
  if (label != null && label.trim().isNotEmpty) return label.trim();
  final kindName = partKindById[kind]?.name;
  // "Knob (potentiometer)" reads as "Knob" beside a number.
  final name = kindName?.replaceAll(RegExp(r'\s*\(.*\)$'), '') ?? 'Part';
  final number = RegExp(r'(\d+)$').firstMatch(id)?.group(1);
  return number == null ? name : '$name $number';
}

/// Kinds whose pins carry a coil or winding: driving them straight from a
/// pin is an inductive-load problem.
const inductivePins = {
  'motor': ['a', 'b'],
  'relay': ['coil1', 'coil2'],
};
