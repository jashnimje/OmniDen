/// The part kinds of the modules, chips and sensors the later Uno lessons
/// and the ESP32 track use. `catalog.dart` lists them with the first set.
library;

import 'bme280.dart';
import 'ds18b20.dart';
import 'hc05.dart';
import 'led_strip.dart';
import 'modules.dart';
import 'part.dart';
import 'shift_register.dart';
import 'ssd1306.dart';

const _in = PinRole.input;
const _out = PinRole.output;
const _vcc = PinRole.power;
const _gnd = PinRole.ground;
const _p = PinRole.passive;

final List<PartKind> moduleKinds = [
  PartKind(
    id: 'pir',
    name: 'PIR motion sensor (HC-SR501)',
    short: 'Motion sensor',
    pins: const [
      PinDef('vcc', _vcc, aliases: ['+', 'vin']),
      PinDef('out', _out, aliases: ['signal', 'sig'], highVolts: 3.3),
      PinDef('gnd', _gnd, aliases: ['-']),
    ],
    props: const [
      PropDef(
        'trigger',
        PropType.choice,
        defaultValue: 'repeat',
        choices: ['repeat', 'single'],
        help: 'The jumper: repeat (H) starts the time again on each movement, single (L) does not.',
      ),
      PropDef(
        'delay_s',
        PropType.number,
        defaultValue: 3,
        min: 0.5,
        max: 300,
        unit: 's',
        help: 'The time pot: how long the output stays high.',
      ),
      PropDef(
        'block_s',
        PropType.number,
        defaultValue: 2.5,
        min: 0,
        max: 10,
        unit: 's',
        help: 'How long it ignores movement after the output falls.',
      ),
      PropDef(
        'warmup_s',
        PropType.number,
        defaultValue: 60,
        min: 0,
        max: 120,
        unit: 's',
        help: 'How long after power-on it holds the output low while it learns the room.',
      ),
    ],
    controls: const [
      ControlDef('motion', ControlKind.toggle, label: 'Someone moving'),
    ],
    supplyMin: 4.5,
    supplyMax: 20,
    create: PirModel.new,
  ),
  PartKind(
    id: 'npn_transistor',
    name: 'NPN transistor',
    short: 'NPN',
    pins: const [
      PinDef('emitter', _p, aliases: ['e']),
      PinDef('base', _p, aliases: ['b']),
      PinDef('collector', _p, aliases: ['c']),
    ],
    props: const [
      PropDef(
        'beta',
        PropType.number,
        defaultValue: 200,
        min: 10,
        max: 1000,
        help: 'The current gain hFE: collector current over base current.',
      ),
      PropDef(
        'vbe',
        PropType.number,
        defaultValue: 0.65,
        min: 0.4,
        max: 0.9,
        unit: 'V',
      ),
      PropDef(
        'vce_sat',
        PropType.number,
        defaultValue: 0.2,
        min: 0.05,
        max: 1,
        unit: 'V',
      ),
      PropDef(
        'max_ma',
        PropType.number,
        defaultValue: 600,
        min: 10,
        max: 10000,
        unit: 'mA',
        help: 'The highest collector current it is rated for.',
      ),
    ],
    create: NpnModel.new,
  ),
  PartKind(
    id: 'relay_module',
    name: 'Relay module',
    short: 'Relay module',
    pins: const [
      PinDef('vcc', _vcc, aliases: ['+', 'dc+']),
      PinDef('gnd', _gnd, aliases: ['-', 'dc-']),
      PinDef('in', _in, aliases: ['in1', 'signal', 's']),
      PinDef('com', _p),
      PinDef('no', _p, optional: true),
      PinDef('nc', _p, optional: true),
    ],
    props: const [
      PropDef(
        'trigger',
        PropType.choice,
        defaultValue: 'low',
        choices: ['low', 'high'],
        help: 'Whether IN switches the relay on while low (the usual modules) or while high.',
      ),
      PropDef(
        'coil_ohms',
        PropType.number,
        defaultValue: 70,
        min: 10,
        max: 10000,
        unit: 'Ohm',
      ),
      PropDef(
        'coil_volts',
        PropType.number,
        defaultValue: 5,
        min: 3,
        max: 24,
        unit: 'V',
      ),
    ],
    supplyMin: 4.0,
    supplyMax: 5.5,
    create: RelayModuleModel.new,
  ),
  PartKind(
    id: 'hc05',
    name: 'Bluetooth serial module (HC-05)',
    short: 'HC-05',
    pins: const [
      PinDef('state', _out, highVolts: 3.3, optional: true),
      PinDef('rxd', _in, aliases: ['rx'], maxVolts: 3.6),
      PinDef('txd', _out, aliases: ['tx'], highVolts: 3.3),
      PinDef('gnd', _gnd),
      PinDef('vcc', _vcc, aliases: ['+5v']),
      PinDef('en', _in, aliases: ['key'], optional: true),
    ],
    props: const [
      PropDef(
        'mode',
        PropType.choice,
        defaultValue: 'data',
        choices: ['data', 'at'],
        help: 'at is as if its button was held at power-on: it answers AT commands at 38400 baud.',
      ),
      PropDef(
        'baud',
        PropType.integer,
        defaultValue: 9600,
        min: 1200,
        max: 1382400,
        help: 'Its data-mode speed.',
      ),
      PropDef('name', PropType.text, defaultValue: 'HC-05'),
      PropDef('pin', PropType.text, defaultValue: '1234'),
    ],
    controls: const [
      ControlDef('connected', ControlKind.toggle, label: 'Phone connected'),
      ControlDef('send', ControlKind.text, label: 'Phone sends'),
    ],
    supplyMin: 3.6,
    supplyMax: 6,
    create: Hc05Model.new,
  ),
  PartKind(
    id: 'shift_register_74hc595',
    name: '74HC595 shift register',
    short: 'Shift reg',
    pins: const [
      PinDef('q1', _out, aliases: ['qb']),
      PinDef('q2', _out, aliases: ['qc']),
      PinDef('q3', _out, aliases: ['qd']),
      PinDef('q4', _out, aliases: ['qe']),
      PinDef('q5', _out, aliases: ['qf']),
      PinDef('q6', _out, aliases: ['qg']),
      PinDef('q7', _out, aliases: ['qh']),
      PinDef('gnd', _gnd),
      PinDef('q7s', _out, aliases: ["q7'", "qh'", 'qhs'], optional: true),
      PinDef('srclr', _in, aliases: ['mr', 'clr']),
      PinDef('srclk', _in, aliases: ['shcp', 'clock', 'clk']),
      PinDef('rclk', _in, aliases: ['stcp', 'latch']),
      PinDef('oe', _in),
      PinDef('ser', _in, aliases: ['ds', 'data']),
      PinDef('q0', _out, aliases: ['qa']),
      PinDef('vcc', _vcc),
    ],
    supplyMin: 2,
    supplyMax: 6,
    create: ShiftRegisterModel.new,
  ),
  PartKind(
    id: 'ds18b20',
    name: 'DS18B20 temperature sensor',
    short: 'Temp probe',
    pins: const [
      PinDef('gnd', _gnd, aliases: ['-']),
      PinDef('dq', PinRole.openDrain, aliases: ['data', 'out']),
      PinDef('vcc', _vcc, aliases: ['vdd', '+']),
    ],
    props: const [
      PropDef(
        'temperature',
        PropType.number,
        defaultValue: 21.5,
        min: -55,
        max: 125,
        unit: 'C',
      ),
      PropDef(
        'resolution',
        PropType.integer,
        defaultValue: 12,
        min: 9,
        max: 12,
        unit: 'bits',
        help: 'What its EEPROM holds at power-on.',
      ),
      PropDef(
        'pullup',
        PropType.boolean,
        defaultValue: false,
        help: 'A module board with its own 4.7 kOhm pull-up on DQ. A bare sensor needs one wired.',
      ),
    ],
    controls: const [
      ControlDef(
        'temperature',
        ControlKind.range,
        min: -55,
        max: 125,
        unit: 'C',
      ),
    ],
    supplyMin: 3.0,
    supplyMax: 5.5,
    create: Ds18b20Model.new,
  ),
  PartKind(
    id: 'bme280',
    name: 'BME280 temperature, humidity and pressure sensor',
    short: 'BME280',
    pins: const [
      PinDef('vcc', _vcc, aliases: ['vin']),
      PinDef('gnd', _gnd),
      PinDef('scl', PinRole.i2cClock, aliases: ['sck']),
      PinDef('sda', PinRole.i2cData, aliases: ['sdi']),
    ],
    props: const [
      PropDef(
        'address',
        PropType.integer,
        defaultValue: 0x76,
        min: 0x76,
        max: 0x77,
      ),
      PropDef(
        'temperature',
        PropType.number,
        defaultValue: 21.5,
        min: -40,
        max: 85,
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
        'pressure',
        PropType.number,
        defaultValue: 101325,
        min: 30000,
        max: 110000,
        unit: 'Pa',
      ),
    ],
    controls: const [
      ControlDef(
        'temperature',
        ControlKind.range,
        min: -40,
        max: 85,
        unit: 'C',
      ),
      ControlDef('humidity', ControlKind.range, min: 0, max: 100, unit: '%'),
      ControlDef(
        'pressure',
        ControlKind.range,
        min: 30000,
        max: 110000,
        unit: 'Pa',
      ),
    ],
    supplyMin: 3.0,
    supplyMax: 5.5,
    create: Bme280Model.new,
  ),
  PartKind(
    id: 'ssd1306',
    name: 'OLED display (SSD1306)',
    short: 'OLED',
    pins: const [
      PinDef('gnd', _gnd),
      PinDef('vcc', _vcc, aliases: ['vdd']),
      PinDef('scl', PinRole.i2cClock, aliases: ['sck']),
      PinDef('sda', PinRole.i2cData),
    ],
    props: const [
      PropDef(
        'address',
        PropType.integer,
        defaultValue: 0x3c,
        min: 0x3c,
        max: 0x3d,
      ),
      PropDef(
        'height',
        PropType.integer,
        defaultValue: 64,
        min: 32,
        max: 64,
        help: '64 for a 128x64 panel, 32 for a 128x32 one.',
      ),
    ],
    supplyMin: 3.0,
    supplyMax: 5.5,
    create: Ssd1306Model.new,
  ),
  PartKind(
    id: 'led_strip',
    name: 'LED strip (WS2812)',
    short: 'LED strip',
    pins: const [
      PinDef('vcc', _vcc, aliases: ['vin', '5v', '+5v', '+']),
      PinDef('din', _in, aliases: ['data', 'di']),
      PinDef('gnd', _gnd, aliases: ['-']),
    ],
    props: const [
      PropDef('count', PropType.integer, defaultValue: 8, min: 1, max: 300),
    ],
    supplyMin: 3.5,
    supplyMax: 5.5,
    create: LedStripModel.new,
  ),
  PartKind(
    id: 'touch_pad',
    name: 'Touch pad',
    short: 'Pad',
    pins: const [
      PinDef('pad', _p, aliases: ['a', 'touch']),
    ],
    props: const [
      PropDef(
        'strength',
        PropType.number,
        defaultValue: 1,
        min: 0,
        max: 1,
        help: 'How firmly the finger presses, 0 to 1.',
      ),
    ],
    controls: const [
      ControlDef('touched', ControlKind.toggle, label: 'Touch'),
      ControlDef('strength', ControlKind.range, label: 'Pressure'),
    ],
    create: TouchPadModel.new,
  ),
];
