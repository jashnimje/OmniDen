/// The part kinds that talk over the air: infrared, 433 MHz, RFID and the
/// presence radar. `catalog.dart` lists them with the rest.
library;

import 'ld2410.dart';
import 'part.dart';
import 'radio.dart';
import 'rfid.dart';

const _in = PinRole.input;
const _out = PinRole.output;
const _vcc = PinRole.power;
const _gnd = PinRole.ground;
const _p = PinRole.passive;

final List<PartKind> radioKinds = [
  PartKind(
    id: 'ir_led',
    name: 'IR LED (940 nm)',
    short: 'IR LED',
    pins: const [
      PinDef('anode', _p, aliases: ['+', 'a', 'long']),
      PinDef('cathode', _p, aliases: ['-', 'k', 'c', 'short']),
    ],
    props: const [
      PropDef(
        'vf',
        PropType.number,
        defaultValue: 1.2,
        min: 0.8,
        max: 2,
        unit: 'V',
        help: 'Forward voltage: an infrared LED drops about 1.2 V.',
      ),
      PropDef(
        'max_ma',
        PropType.number,
        defaultValue: 100,
        min: 10,
        max: 1000,
        unit: 'mA',
      ),
    ],
    help: 'Lights in infrared while current flows. Switch it through a transistor so it gets the 30 to 100 mA a useful range takes.',
    create: IrLedModel.new,
  ),
  PartKind(
    id: 'ir_receiver',
    name: 'IR receiver (TSOP38238)',
    short: 'IR receiver',
    pins: const [
      PinDef(
        'out',
        PinRole.openDrain,
        aliases: ['data', 'dat', 's', 'signal'],
        optional: true,
      ),
      PinDef('gnd', _gnd, aliases: ['-']),
      PinDef('vcc', _vcc, aliases: ['+', 'vs']),
    ],
    help: 'OUT goes low while it sees light flashing at 38 kHz, so it hands the board the remote code without the carrier.',
    supplyMin: 2.5,
    supplyMax: 5.5,
    create: IrReceiverModel.new,
  ),
  PartKind(
    id: 'ir_remote',
    name: 'IR remote',
    short: 'IR remote',
    pins: const [],
    props: const [
      PropDef(
        'protocol',
        PropType.choice,
        defaultValue: 'nec',
        choices: ['nec', 'rc5', 'sony'],
      ),
      PropDef(
        'address',
        PropType.integer,
        defaultValue: 0,
        min: 0,
        max: 0xFFFF,
        help: 'The device address its codes carry.',
      ),
    ],
    controls: [
      for (final key in irRemoteKeys.keys)
        ControlDef(key, ControlKind.momentary, label: _keyLabel(key)),
      const ControlDef('send', ControlKind.text, label: 'Send a command (hex)'),
    ],
    help: 'A handheld remote with the 21 keys of the common mini remote. A key sends its code to every IR receiver in the circuit.',
    create: IrRemoteModel.new,
  ),
  PartKind(
    id: 'rf433_transmitter',
    name: '433 MHz transmitter (FS1000A)',
    short: '433 sender',
    pins: const [
      PinDef('data', _in, aliases: ['atad', 'din', 'in']),
      PinDef('vcc', _vcc, aliases: ['+']),
      PinDef('gnd', _gnd, aliases: ['-']),
    ],
    help: 'Sends the 433 MHz carrier while DATA is high. More volts on VCC, up to 12 V, give more range.',
    supplyMin: 3,
    supplyMax: 12,
    create: RfTransmitterModel.new,
  ),
  PartKind(
    id: 'rf433_receiver',
    name: '433 MHz receiver (RXB6)',
    short: '433 receiver',
    pins: const [
      PinDef('vcc', _vcc, aliases: ['+']),
      PinDef('data', _out, aliases: ['dout', 'out']),
      PinDef('gnd', _gnd, aliases: ['-']),
    ],
    help: 'DATA is high while it hears a 433 MHz carrier, so it hands the board each pulse of a remote code.',
    supplyMin: 3,
    supplyMax: 5.5,
    create: RfReceiverModel.new,
  ),
  PartKind(
    id: 'rf433_socket',
    name: 'Remote socket (433 MHz)',
    short: 'Remote socket',
    pins: const [],
    props: const [
      PropDef(
        'on_code',
        PropType.integer,
        defaultValue: 5393,
        min: 1,
        max: 0xFFFFFFFF,
        help: 'The code that switches it on.',
      ),
      PropDef(
        'off_code',
        PropType.integer,
        defaultValue: 5396,
        min: 1,
        max: 0xFFFFFFFF,
        help: 'The code that switches it off.',
      ),
      PropDef('bits', PropType.integer, defaultValue: 24, min: 8, max: 32),
      PropDef(
        'protocol',
        PropType.integer,
        defaultValue: 1,
        min: 1,
        max: 12,
        help: 'The pulse timing, as RCSwitch numbers it.',
      ),
    ],
    controls: const [
      ControlDef('press_on', ControlKind.momentary, label: 'Handset On'),
      ControlDef('press_off', ControlKind.momentary, label: 'Handset Off'),
    ],
    help: 'A mains socket that switches when it hears its codes on 433 MHz, with a handset that sends them.',
    create: RfSocketModel.new,
  ),
  PartKind(
    id: 'rc522',
    name: 'RFID reader (RC522)',
    short: 'RC522',
    pins: const [
      PinDef('sda', _in, aliases: ['ss', 'nss', 'cs', 'sda(ss)']),
      PinDef('sck', _in, aliases: ['clk']),
      PinDef('mosi', _in),
      PinDef('miso', _out),
      PinDef('irq', _out, optional: true),
      PinDef('gnd', _gnd),
      PinDef('rst', _in, aliases: ['nrstpd', 'reset']),
      PinDef('vcc', _vcc, aliases: ['3.3v', '3v3']),
    ],
    help: 'An MFRC522 on SPI that reads and writes 13.56 MHz MIFARE cards. It runs from 3.3 V only.',
    supplyMin: 2.5,
    supplyMax: 3.6,
    create: Mfrc522ReaderModel.new,
  ),
  PartKind(
    id: 'rfid_card',
    name: 'RFID card (MIFARE Classic 1K)',
    short: 'RFID card',
    pins: const [],
    props: const [
      PropDef(
        'uid',
        PropType.text,
        defaultValue: 'DE AD BE EF',
        help: 'The card\'s 4-byte ID, in hex.',
      ),
    ],
    controls: const [
      ControlDef('tapped', ControlKind.toggle, label: 'On the reader'),
    ],
    help: 'A 1 KB card: 16 sectors of 4 blocks, each sector behind key A and key B (FF FF FF FF FF FF from new).',
    create: RfidCardModel.new,
  ),
  PartKind(
    id: 'ld2410',
    name: 'mmWave presence radar (LD2410)',
    short: 'LD2410',
    pins: const [
      PinDef('vcc', _vcc, aliases: ['5v']),
      PinDef('gnd', _gnd),
      PinDef('tx', _out, highVolts: 3.3, optional: true),
      PinDef('rx', _in, maxVolts: 3.6, optional: true),
      PinDef('out', _out, highVolts: 3.3, aliases: ['io', 'ot2']),
    ],
    props: const [
      PropDef(
        'baud',
        PropType.integer,
        defaultValue: 256000,
        min: 9600,
        max: 460800,
      ),
      PropDef(
        'distance',
        PropType.number,
        defaultValue: 150,
        min: 0,
        max: 600,
        unit: 'cm',
      ),
      PropDef(
        'hold_s',
        PropType.number,
        defaultValue: 5,
        min: 0,
        max: 65535,
        unit: 's',
        help: 'How long OUT stays high after the last target: the radar\'s no-one duration.',
      ),
    ],
    controls: const [
      ControlDef('person', ControlKind.toggle, label: 'Someone in the room'),
      ControlDef('walking', ControlKind.toggle, label: 'Walking'),
      ControlDef('distance', ControlKind.range, min: 0, max: 600, unit: 'cm'),
    ],
    help: 'A 24 GHz radar that senses a person moving or sitting still. OUT is high while it senses anyone, and its UART reports the details ten times a second.',
    supplyMin: 4.5,
    supplyMax: 5.5,
    create: Ld2410Model.new,
  ),
];

String _keyLabel(String key) => switch (key) {
  'ch_minus' => 'CH-',
  'ch' => 'CH',
  'ch_plus' => 'CH+',
  'prev' => 'Previous',
  'next' => 'Next',
  'play' => 'Play',
  'vol_minus' => 'Vol-',
  'vol_plus' => 'Vol+',
  'eq' => 'EQ',
  '100_plus' => '100+',
  '200_plus' => '200+',
  _ => key,
};
