/// Lesson scenes: the small drawn illustrations a lesson places in a
/// section with a `### Scene: kind (name: value, ...)` line, as
/// lessons/FORMAT.md says. This file reads and checks those lines, lists
/// every scene kind with its parameters, and works out what each scene
/// shows: the values come from the simulator's own solver, board maps,
/// part models and protocol timings, so a picture never disagrees with the
/// simulator. The app only draws the model [lessonSceneModel] returns.
library;

import 'package:omniden_sim/omniden_sim.dart';

import 'scene_models.dart';

export 'scene_models.dart'
    show
        LessonSceneArgs,
        bytesText,
        countText,
        signalWord,
        spiScenePins,
        ws2812Pin;

/// What a scene shows: an idea in a small circuit, a waveform, a protocol
/// or a timeline, or a board's pins.
enum LessonSceneGroup { concept, timing, system, board }

/// What kind of value a scene parameter takes.
enum LessonSceneParamType {
  /// A number, written with an SI prefix where it helps: `4k7`, `100u`.
  number,

  /// One of a few words.
  choice,

  /// yes or no.
  flag,

  /// A board pin, such as `D9` or `IO25`.
  pin,

  /// Board pins with spaces between: `D9 A0`.
  pins,

  /// Plain text, such as a topic or a letter.
  text,
}

/// One parameter of a scene kind.
class LessonSceneParam {
  const LessonSceneParam(
    this.name,
    this.type, {
    required this.label,
    this.unit,
    this.min,
    this.max,
    this.fallback,
    this.choices = const [],
    this.live = false,
  });

  final String name;
  final LessonSceneParamType type;

  /// What the control under the scene is called.
  final String label;

  /// The unit a number is in: V, Ohm, F, Hz, %, ms, cm.
  final String? unit;
  final num? min;
  final num? max;

  /// The value when the line does not give one, as written in a lesson.
  final String? fallback;
  final List<String> choices;

  /// The learner can change it with a control under the scene.
  final bool live;

  Map<String, Object?> toJson() => {
    'name': name,
    'type': type.name,
    'label': label,
    'unit': ?unit,
    'min': ?min,
    'max': ?max,
    'default': ?fallback,
    if (choices.isNotEmpty) 'choices': choices,
    if (live) 'live': true,
  };
}

/// One kind of scene, with its parameters.
class LessonSceneKind {
  const LessonSceneKind(
    this.id,
    this.group, {
    required this.title,
    required this.summary,
    this.params = const [],
    this.animated = false,
    this.needsLesson = false,
  });

  final String id;
  final LessonSceneGroup group;
  final String title;

  /// What it shows, in one line, for FORMAT.md and `omni learn scenes`.
  final String summary;
  final List<LessonSceneParam> params;

  /// It moves while on screen, and has a still for reduced motion.
  final bool animated;

  /// It draws from the lesson's own run, so it needs the lesson's circuit
  /// and program.
  final bool needsLesson;

  LessonSceneParam? param(String name) =>
      params.where((p) => p.name == name).firstOrNull;

  Map<String, Object?> toJson() => {
    'id': id,
    'group': group.name,
    'title': title,
    'summary': summary,
    'params': [for (final p in params) p.toJson()],
    if (animated) 'animated': true,
    if (needsLesson) 'needsLesson': true,
  };
}

const _volts = LessonSceneParam(
  'volts',
  LessonSceneParamType.number,
  label: 'Supply',
  unit: 'V',
  min: 0,
  max: 12,
  fallback: '5',
  live: true,
);

LessonSceneParam _ohms(
  String name,
  String label,
  String fallback, {
  bool live = true,
  num min = 10,
  num max = 1000000,
}) => LessonSceneParam(
  name,
  LessonSceneParamType.number,
  label: label,
  unit: 'Ohm',
  min: min,
  max: max,
  fallback: fallback,
  live: live,
);

const _color = LessonSceneParam(
  'color',
  LessonSceneParamType.choice,
  label: 'LED colour',
  fallback: 'red',
  choices: ['red', 'orange', 'yellow', 'green', 'blue', 'white'],
);

/// The board a scene is drawn for, when it is not the lesson's own.
const _board = LessonSceneParam(
  'board',
  LessonSceneParamType.text,
  label: 'Board',
);

/// Every scene a lesson can place, by id.
final lessonSceneKinds = <String, LessonSceneKind>{
  for (final k in <LessonSceneKind>[
    LessonSceneKind(
      'loop',
      LessonSceneGroup.concept,
      title: 'A closed loop',
      summary:
          'A supply, a switch, a resistor and an LED in one loop, with the '
          'current flowing only while the loop is closed.',
      animated: true,
      params: [
        _volts,
        _ohms('ohms', 'Resistor', '470'),
        _color,
        const LessonSceneParam(
          'closed',
          LessonSceneParamType.flag,
          label: 'Switch closed',
          fallback: 'yes',
          live: true,
        ),
      ],
    ),
    LessonSceneKind(
      'ohms-law',
      LessonSceneGroup.concept,
      title: 'Ohm\'s law',
      summary: 'One resistor on a supply: change V and R and see I = V / R.',
      animated: true,
      params: [_volts, _ohms('ohms', 'Resistor', '1k')],
    ),
    LessonSceneKind(
      'divider',
      LessonSceneGroup.concept,
      title: 'A voltage divider',
      summary: 'Two resistors in series share the supply in proportion.',
      animated: true,
      params: [
        _volts,
        _ohms('r1', 'Top resistor R1', '10k'),
        _ohms('r2', 'Bottom resistor R2', '10k'),
      ],
    ),
    LessonSceneKind(
      'pull',
      LessonSceneGroup.concept,
      title: 'A pull-up or a pull-down',
      summary:
          'A button on an input pin, held by a pull-up or a pull-down, or '
          'left floating.',
      animated: true,
      params: [
        const LessonSceneParam(
          'mode',
          LessonSceneParamType.choice,
          label: 'Resistor',
          fallback: 'up',
          choices: ['up', 'down', 'none'],
          live: true,
        ),
        _ohms('ohms', 'Pull resistor', '10k', live: false),
        const LessonSceneParam(
          'pressed',
          LessonSceneParamType.flag,
          label: 'Button held',
          fallback: 'no',
          live: true,
        ),
        _board,
      ],
    ),
    LessonSceneKind(
      'led-resistor',
      LessonSceneGroup.concept,
      title: 'An LED and its resistor',
      summary:
          'A board pin drives an LED through a resistor: the LED takes its '
          'forward voltage and the resistor sets the current.',
      animated: true,
      params: [_ohms('ohms', 'Resistor', '220', max: 10000), _color, _board],
    ),
    LessonSceneKind(
      'pwm-brightness',
      LessonSceneGroup.concept,
      title: 'PWM duty and brightness',
      summary:
          'The pin switches on and off fast; the share of time it is on '
          'sets how bright the LED looks.',
      animated: true,
      params: [
        const LessonSceneParam(
          'duty',
          LessonSceneParamType.number,
          label: 'Duty',
          unit: '%',
          min: 0,
          max: 100,
          fallback: '50',
          live: true,
        ),
        const LessonSceneParam(
          'hz',
          LessonSceneParamType.number,
          label: 'Frequency',
          unit: 'Hz',
          min: 1,
          max: 40000,
          fallback: '490',
        ),
        _ohms('ohms', 'Resistor', '220', live: false),
        _board,
      ],
    ),
    LessonSceneKind(
      'adc',
      LessonSceneGroup.concept,
      title: 'An ADC reads a voltage',
      summary:
          'A voltage on an analog pin becomes a number, in steps across the '
          'converter\'s range.',
      params: [
        const LessonSceneParam(
          'volts',
          LessonSceneParamType.number,
          label: 'Voltage on the pin',
          unit: 'V',
          min: 0,
          max: 5,
          fallback: '2.5',
          live: true,
        ),
        const LessonSceneParam(
          'atten',
          LessonSceneParamType.choice,
          label: 'Attenuation',
          fallback: '11db',
          choices: ['0db', '2.5db', '6db', '11db'],
          live: true,
        ),
        _board,
      ],
    ),
    LessonSceneKind(
      'transistor',
      LessonSceneGroup.concept,
      title: 'A transistor as a switch',
      summary:
          'A small base current from a pin lets a large collector current '
          'through the load.',
      animated: true,
      params: [
        _volts,
        _ohms('base', 'Base resistor', '1k', live: false),
        _ohms('load', 'Load', '100', live: false),
        const LessonSceneParam(
          'on',
          LessonSceneParamType.flag,
          label: 'Pin high',
          fallback: 'yes',
          live: true,
        ),
        _board,
      ],
    ),
    LessonSceneKind(
      'relay',
      LessonSceneGroup.concept,
      title: 'A relay',
      summary:
          'A coil pulls a contact closed; a diode across the coil catches '
          'the kick when it lets go.',
      animated: true,
      params: [
        _volts,
        _ohms('coil', 'Coil', '70', live: false),
        const LessonSceneParam(
          'on',
          LessonSceneParamType.flag,
          label: 'Coil on',
          fallback: 'yes',
          live: true,
        ),
        const LessonSceneParam(
          'diode',
          LessonSceneParamType.flag,
          label: 'Flyback diode',
          fallback: 'yes',
          live: true,
        ),
      ],
    ),
    LessonSceneKind(
      'capacitor',
      LessonSceneGroup.concept,
      title: 'A capacitor charging',
      summary:
          'A capacitor charges through a resistor: 63 % of the way in one '
          'time constant, R x C, and nearly full in five.',
      animated: true,
      params: [
        _volts,
        _ohms('ohms', 'Resistor', '10k'),
        const LessonSceneParam(
          'farads',
          LessonSceneParamType.number,
          label: 'Capacitor',
          unit: 'F',
          min: 1e-9,
          max: 0.01,
          fallback: '100u',
          live: true,
        ),
      ],
    ),
    LessonSceneKind(
      'breadboard',
      LessonSceneGroup.concept,
      title: 'Which holes are joined',
      summary:
          'The breadboard\'s strips of five and its rails, with the rails '
          'split in the middle on a full board.',
      params: [
        const LessonSceneParam(
          'size',
          LessonSceneParamType.choice,
          label: 'Board size',
          fallback: 'half',
          choices: ['mini', 'half', 'full'],
        ),
        const LessonSceneParam(
          'rails',
          LessonSceneParamType.choice,
          label: 'Rails',
          fallback: 'split',
          choices: ['split', 'continuous'],
          live: true,
        ),
        const LessonSceneParam(
          'hole',
          LessonSceneParamType.text,
          label: 'Hole',
          fallback: 'a5',
          live: true,
        ),
      ],
    ),
    LessonSceneKind(
      'level-shift',
      LessonSceneGroup.concept,
      title: '3.3 V and 5 V logic',
      summary:
          'A 5 V signal into a 3.3 V pin: straight in, through a divider, '
          'or through a level shifter.',
      params: [
        const LessonSceneParam(
          'mode',
          LessonSceneParamType.choice,
          label: 'Between them',
          fallback: 'divider',
          choices: ['direct', 'divider', 'shifter'],
          live: true,
        ),
        _ohms('r1', 'Top resistor R1', '1k', live: false),
        _ohms('r2', 'Bottom resistor R2', '2k', live: false),
      ],
    ),
    LessonSceneKind(
      'pwm',
      LessonSceneGroup.timing,
      title: 'A PWM signal',
      summary: 'Three periods of PWM with the period and the high time marked.',
      animated: true,
      params: [
        const LessonSceneParam(
          'duty',
          LessonSceneParamType.number,
          label: 'Duty',
          unit: '%',
          min: 0,
          max: 100,
          fallback: '25',
          live: true,
        ),
        const LessonSceneParam(
          'hz',
          LessonSceneParamType.number,
          label: 'Frequency',
          unit: 'Hz',
          min: 1,
          max: 40000,
          fallback: '490',
        ),
        _board,
      ],
    ),
    LessonSceneKind(
      'serial',
      LessonSceneGroup.timing,
      title: 'A serial frame',
      summary:
          'One byte on the serial line: a start bit, eight data bits lowest '
          'first, and a stop bit.',
      params: [
        const LessonSceneParam(
          'byte',
          LessonSceneParamType.text,
          label: 'Byte',
          fallback: 'A',
        ),
        const LessonSceneParam(
          'baud',
          LessonSceneParamType.number,
          label: 'Baud',
          unit: 'baud',
          min: 300,
          max: 2000000,
          fallback: '9600',
        ),
      ],
    ),
    LessonSceneKind(
      'i2c',
      LessonSceneGroup.timing,
      title: 'An I2C start, address and ack',
      summary:
          'SDA and SCL as the board starts a transfer, sends a 7-bit '
          'address and the read or write bit, and the part answers.',
      params: [
        const LessonSceneParam(
          'address',
          LessonSceneParamType.text,
          label: 'Address',
          fallback: '0x27',
        ),
        const LessonSceneParam(
          'rw',
          LessonSceneParamType.choice,
          label: 'Direction',
          fallback: 'write',
          choices: ['write', 'read'],
        ),
        const LessonSceneParam(
          'ack',
          LessonSceneParamType.flag,
          label: 'A part answers',
          fallback: 'yes',
          live: true,
        ),
        const LessonSceneParam(
          'data',
          LessonSceneParamType.text,
          label: 'Data byte',
        ),
      ],
    ),
    LessonSceneKind(
      'onewire',
      LessonSceneGroup.timing,
      title: 'One-wire reset and bits',
      summary:
          'The reset pulse, the sensor\'s presence pulse, then a byte as '
          'write slots: a short low for a 1, a long low for a 0.',
      params: [
        const LessonSceneParam(
          'byte',
          LessonSceneParamType.text,
          label: 'Byte',
          fallback: '0xCC',
        ),
        const LessonSceneParam(
          'presence',
          LessonSceneParamType.flag,
          label: 'A sensor answers',
          fallback: 'yes',
          live: true,
        ),
      ],
    ),
    LessonSceneKind(
      'ultrasonic',
      LessonSceneGroup.timing,
      title: 'An ultrasonic echo',
      summary:
          'A 10 us trigger, the bursts, and the echo pin high for as long as '
          'the sound took there and back.',
      params: [
        const LessonSceneParam(
          'cm',
          LessonSceneParamType.number,
          label: 'Distance',
          unit: 'cm',
          min: 2,
          max: 400,
          fallback: '20',
          live: true,
        ),
        const LessonSceneParam(
          'celsius',
          LessonSceneParamType.number,
          label: 'Air temperature',
          unit: 'C',
          min: -20,
          max: 50,
          fallback: '20',
        ),
      ],
    ),
    LessonSceneKind(
      'bounce',
      LessonSceneGroup.timing,
      title: 'A button bounces',
      summary:
          'The contact chatters as it closes and opens, from the '
          'simulator\'s own button; the debounced line changes once.',
      params: [
        const LessonSceneParam(
          'bounce_ms',
          LessonSceneParamType.number,
          label: 'Bounce',
          unit: 'ms',
          min: 0,
          max: 30,
          fallback: '10',
        ),
        const LessonSceneParam(
          'debounce_ms',
          LessonSceneParamType.number,
          label: 'Debounce wait',
          unit: 'ms',
          min: 0,
          max: 100,
          fallback: '20',
          live: true,
        ),
      ],
    ),
    const LessonSceneKind(
      'timing',
      LessonSceneGroup.timing,
      title: 'The lesson\'s own pins',
      summary:
          'The pins the lesson\'s program drives, from the simulator\'s pin '
          'history of a run of the lesson.',
      needsLesson: true,
      params: [
        LessonSceneParam('pins', LessonSceneParamType.pins, label: 'Pins'),
        LessonSceneParam(
          'from_ms',
          LessonSceneParamType.number,
          label: 'From',
          unit: 'ms',
          min: 0,
          max: 90000,
          fallback: '0',
        ),
        LessonSceneParam(
          'to_ms',
          LessonSceneParamType.number,
          label: 'To',
          unit: 'ms',
          min: 1,
          max: 90000,
          fallback: '2000',
        ),
      ],
    ),
    const LessonSceneKind(
      'wifi-join',
      LessonSceneGroup.system,
      title: 'Joining Wi-Fi',
      summary:
          'The board finds the network, joins with the password, gets an '
          'address and its name on the network.',
      animated: true,
      params: [
        LessonSceneParam(
          'ssid',
          LessonSceneParamType.text,
          label: 'Network',
          fallback: 'Home',
        ),
        LessonSceneParam(
          'name',
          LessonSceneParamType.text,
          label: 'Board name',
          fallback: 'den',
        ),
        LessonSceneParam(
          'mdns',
          LessonSceneParamType.flag,
          label: 'Gives its name on the network',
          fallback: 'yes',
        ),
      ],
    ),
    const LessonSceneKind(
      'web-request',
      LessonSceneGroup.system,
      title: 'A page from the board',
      summary:
          'A browser asks the board for a page and the board answers with '
          'its status and the page.',
      animated: true,
      params: [
        LessonSceneParam(
          'path',
          LessonSceneParamType.text,
          label: 'Path',
          fallback: '/',
        ),
        LessonSceneParam(
          'host',
          LessonSceneParamType.text,
          label: 'Board name',
          fallback: 'den.local',
        ),
      ],
    ),
    const LessonSceneKind(
      'mqtt',
      LessonSceneGroup.system,
      title: 'MQTT publish and subscribe',
      summary:
          'Clients subscribe to a topic at the broker; the board publishes '
          'and the broker hands the message to each subscriber.',
      animated: true,
      params: [
        LessonSceneParam(
          'topic',
          LessonSceneParamType.text,
          label: 'Topic',
          fallback: 'den/temp',
        ),
        LessonSceneParam(
          'payload',
          LessonSceneParamType.text,
          label: 'Message',
          fallback: '21.5',
        ),
      ],
    ),
    const LessonSceneKind(
      'ble',
      LessonSceneGroup.system,
      title: 'Bluetooth LE advertise and connect',
      summary:
          'The board advertises, a phone scans and connects, then writes to '
          'a characteristic and gets notified.',
      animated: true,
      params: [
        LessonSceneParam(
          'name',
          LessonSceneParamType.text,
          label: 'Board name',
          fallback: 'Den lamp',
        ),
        LessonSceneParam(
          'value',
          LessonSceneParamType.text,
          label: 'Written',
          fallback: 'on',
        ),
      ],
    ),
    const LessonSceneKind(
      'deep-sleep',
      LessonSceneGroup.system,
      title: 'Deep sleep and the battery',
      summary:
          'Awake for a moment, asleep the rest: the current over time, the '
          'average, and how long a battery lasts.',
      animated: true,
      params: [
        LessonSceneParam(
          'awake_ms',
          LessonSceneParamType.number,
          label: 'Awake for',
          unit: 'ms',
          min: 1,
          max: 60000,
          fallback: '500',
          live: true,
        ),
        LessonSceneParam(
          'sleep_s',
          LessonSceneParamType.number,
          label: 'Asleep for',
          unit: 's',
          min: 1,
          max: 86400,
          fallback: '60',
          live: true,
        ),
        LessonSceneParam(
          'awake_ma',
          LessonSceneParamType.number,
          label: 'Awake current',
          unit: 'mA',
          min: 1,
          max: 500,
          fallback: '80',
        ),
        LessonSceneParam(
          'sleep_ua',
          LessonSceneParamType.number,
          label: 'Asleep current',
          unit: 'uA',
          min: 1,
          max: 5000,
          fallback: '10',
        ),
        LessonSceneParam(
          'battery_mah',
          LessonSceneParamType.number,
          label: 'Battery',
          unit: 'mAh',
          min: 10,
          max: 20000,
          fallback: '2000',
        ),
      ],
    ),
    const LessonSceneKind(
      'cores',
      LessonSceneGroup.system,
      title: 'Two cores and their tasks',
      summary:
          'Core 0 runs Wi-Fi and one task, core 1 runs loop and another, '
          'each taking turns as tasks wait.',
      animated: true,
      params: [
        LessonSceneParam(
          'tasks',
          LessonSceneParamType.text,
          label: 'Tasks',
          fallback: 'blink sensor',
        ),
        LessonSceneParam(
          'cores',
          LessonSceneParamType.number,
          label: 'Cores',
          min: 1,
          max: 2,
          fallback: '2',
        ),
      ],
    ),
    const LessonSceneKind(
      'pinout',
      LessonSceneGroup.board,
      title: 'The board\'s pins',
      summary:
          'Every header pin of the board from its map, with the lesson\'s '
          'pins lit and the pins to leave alone marked.',
      params: [
        LessonSceneParam('pins', LessonSceneParamType.pins, label: 'Pins'),
        _board,
      ],
    ),
    LessonSceneKind(
      'resistor-bands',
      LessonSceneGroup.concept,
      title: 'Reading the colour bands',
      summary:
          'A resistor\'s colour bands, picked from its value: the digits, '
          'the multiplier and the tolerance.',
      params: [
        _ohms('ohms', 'Value', '10k', min: 1, max: 1e9),
        const LessonSceneParam(
          'bands',
          LessonSceneParamType.choice,
          label: 'Bands',
          fallback: '4',
          choices: ['4', '5'],
          live: true,
        ),
        const LessonSceneParam(
          'tolerance',
          LessonSceneParamType.choice,
          label: 'Tolerance (%)',
          fallback: '5',
          choices: ['0.05', '0.1', '0.25', '0.5', '1', '2', '5', '10'],
        ),
      ],
    ),
    LessonSceneKind(
      'meter',
      LessonSceneGroup.concept,
      title: 'Where the probes go',
      summary:
          'The meter on volts across a part, on current in a gap in the '
          'loop, and on ohms with the power off and a leg lifted.',
      params: [
        const LessonSceneParam(
          'measure',
          LessonSceneParamType.choice,
          label: 'Measure',
          fallback: 'volts',
          choices: ['volts', 'amps', 'ohms'],
          live: true,
        ),
        _volts,
        _ohms('ohms', 'Resistor', '220', live: false),
        _color,
      ],
    ),
    const LessonSceneKind(
      'build-order',
      LessonSceneGroup.system,
      title: 'A safe build order',
      summary:
          'The steps of a build in order, with the board unplugged for '
          'every change and the rails measured first.',
      params: [
        LessonSceneParam(
          'step',
          LessonSceneParamType.number,
          label: 'Step',
          min: 1,
          max: 7,
          fallback: '1',
          live: true,
        ),
      ],
    ),
    const LessonSceneKind(
      'mains-safety',
      LessonSceneGroup.system,
      title: 'Mains: what not to do',
      summary:
          'The mains rules as things never to do, with no live values to '
          'change.',
    ),
    const LessonSceneKind(
      'memory-map',
      LessonSceneGroup.system,
      title: 'The board\'s memory',
      summary:
          'Flash, SRAM and EEPROM on the Uno, and flash, SRAM, PSRAM and the '
          'settings pages on the ESP32, by size.',
      params: [
        LessonSceneParam(
          'scale',
          LessonSceneParamType.choice,
          label: 'Draw',
          fallback: 'readable',
          choices: ['readable', 'to-scale'],
          live: true,
        ),
        LessonSceneParam(
          'globals',
          LessonSceneParamType.number,
          label: 'Global variables',
          unit: 'bytes',
          min: 0,
          max: 2048,
          fallback: '0',
        ),
        _board,
      ],
    ),
    const LessonSceneKind(
      'psram-map',
      LessonSceneGroup.system,
      title: 'Where a buffer goes on the S3',
      summary:
          'The S3\'s internal SRAM and its PSRAM, and which one a buffer of '
          'a given size lands in.',
      params: [
        LessonSceneParam(
          'buffer',
          LessonSceneParamType.number,
          label: 'Buffer',
          unit: 'B',
          min: 1024,
          max: 8388608,
          fallback: '153600',
          live: true,
        ),
        LessonSceneParam(
          'psram',
          LessonSceneParamType.flag,
          label: 'PSRAM on',
          fallback: 'yes',
          live: true,
        ),
      ],
    ),
    const LessonSceneKind(
      'supply-budget',
      LessonSceneGroup.concept,
      title: 'A current budget',
      summary:
          'What every part on a supply can draw at once, added up against '
          'what the supply gives.',
      params: [
        LessonSceneParam(
          'supply',
          LessonSceneParamType.text,
          label: 'Supply',
          fallback: 'USB',
        ),
        LessonSceneParam(
          'limit_ma',
          LessonSceneParamType.number,
          label: 'The supply gives',
          unit: 'mA',
          min: 1,
          max: 10000,
          fallback: '500',
        ),
        LessonSceneParam(
          'loads',
          LessonSceneParamType.text,
          label: 'Parts',
          fallback: 'Uno=50 servo=250',
        ),
        LessonSceneParam(
          'count',
          LessonSceneParamType.number,
          label: 'How many of the last part',
          min: 0,
          max: 8,
          fallback: '1',
          live: true,
        ),
      ],
    ),
    const LessonSceneKind(
      'input-thresholds',
      LessonSceneGroup.concept,
      title: 'What an input reads as HIGH',
      summary:
          'A voltage on an input pin against the levels the chip reads as '
          'LOW and as HIGH, and the band between.',
      params: [
        LessonSceneParam(
          'volts',
          LessonSceneParamType.number,
          label: 'Voltage on the pin',
          unit: 'V',
          min: 0,
          max: 6,
          fallback: '2.5',
          live: true,
        ),
        _board,
      ],
    ),
    const LessonSceneKind(
      'touch',
      LessonSceneGroup.timing,
      title: 'A touch pin over time',
      summary:
          'The touch reading over time as a finger lands and lifts, against '
          'a threshold set from the reading at start-up.',
      animated: true,
      params: [
        LessonSceneParam(
          'touched',
          LessonSceneParamType.flag,
          label: 'A finger touches',
          fallback: 'yes',
          live: true,
        ),
        LessonSceneParam(
          'threshold',
          LessonSceneParamType.number,
          label: 'Threshold, of the start-up reading',
          unit: '%',
          min: 10,
          max: 300,
          fallback: '67',
          live: true,
        ),
        _board,
      ],
    ),
    const LessonSceneKind(
      'dac',
      LessonSceneGroup.timing,
      title: 'A DAC waveform',
      summary:
          'DAC values played out in time as a staircase of voltages: a '
          'steady level, a triangle or a sine.',
      animated: true,
      params: [
        LessonSceneParam(
          'shape',
          LessonSceneParamType.choice,
          label: 'Shape',
          fallback: 'sine',
          choices: ['steady', 'triangle', 'sine'],
          live: true,
        ),
        LessonSceneParam(
          'value',
          LessonSceneParamType.number,
          label: 'Value',
          min: 0,
          max: 255,
          fallback: '128',
          live: true,
        ),
        LessonSceneParam(
          'points',
          LessonSceneParamType.number,
          label: 'Values in a cycle',
          min: 4,
          max: 256,
          fallback: '32',
        ),
        LessonSceneParam(
          'step_ms',
          LessonSceneParamType.number,
          label: 'Time a value',
          unit: 'ms',
          min: 0.01,
          max: 100,
          fallback: '0.5',
        ),
        _board,
      ],
    ),
    const LessonSceneKind(
      'rssi',
      LessonSceneGroup.system,
      title: 'Wi-Fi signal and distance',
      summary:
          'The signal in dBm as the board moves away from the router, from '
          'the reading the lesson\'s network gives.',
      params: [
        LessonSceneParam(
          'metres',
          LessonSceneParamType.number,
          label: 'Distance',
          unit: 'm',
          min: 0.5,
          max: 100,
          fallback: '10',
          live: true,
        ),
        LessonSceneParam(
          'at_m',
          LessonSceneParamType.number,
          label: 'Where the reading was taken',
          unit: 'm',
          min: 0.5,
          max: 50,
          fallback: '2',
        ),
      ],
    ),
    const LessonSceneKind(
      'nvs',
      LessonSceneGroup.system,
      title: 'The settings pages',
      summary:
          'Writes to Preferences filling the five pages of 4 KB in turn, and '
          'how often each page is erased.',
      params: [
        LessonSceneParam(
          'writes',
          LessonSceneParamType.number,
          label: 'Writes',
          min: 0,
          max: 3000,
          fallback: '630',
          live: true,
        ),
      ],
    ),
    const LessonSceneKind(
      'ota',
      LessonSceneGroup.system,
      title: 'Update slots and rollback',
      summary:
          'The flash\'s two program slots as an update arrives, the boot '
          'note changes and the new program is kept or rolled back.',
      params: [
        LessonSceneParam(
          'step',
          LessonSceneParamType.number,
          label: 'Step',
          min: 1,
          max: 5,
          fallback: '1',
          live: true,
        ),
        LessonSceneParam(
          'confirms',
          LessonSceneParamType.flag,
          label: 'The new program says it works',
          fallback: 'yes',
          live: true,
        ),
      ],
    ),
    const LessonSceneKind(
      'gatt',
      LessonSceneGroup.system,
      title: 'The GATT table',
      summary:
          'The board\'s Bluetooth LE services and characteristics with what '
          'a phone may do with each, from a run of the lesson.',
      needsLesson: true,
    ),
    const LessonSceneKind(
      'spi',
      LessonSceneGroup.timing,
      title: 'One SPI byte',
      summary:
          'The clock, data out, data in and chip select for one byte of the '
          'lesson\'s run, from the simulator\'s pin history.',
      needsLesson: true,
      params: [
        LessonSceneParam(
          'byte',
          LessonSceneParamType.number,
          label: 'Byte',
          min: 1,
          max: 100000,
          fallback: '1',
        ),
        LessonSceneParam(
          'from_ms',
          LessonSceneParamType.number,
          label: 'From',
          unit: 'ms',
          min: 0,
          max: 90000,
          fallback: '0',
        ),
        LessonSceneParam(
          'to_ms',
          LessonSceneParamType.number,
          label: 'To',
          unit: 'ms',
          min: 1,
          max: 90000,
          fallback: '2000',
        ),
        LessonSceneParam('cs', LessonSceneParamType.pin, label: 'Chip select'),
      ],
    ),
    const LessonSceneKind(
      'ws2812',
      LessonSceneGroup.timing,
      title: 'A WS2812 frame',
      summary:
          'One LED\'s 24 bits from a frame of the lesson\'s run: green, red '
          'and blue, each bit a long or a short high.',
      needsLesson: true,
      params: [
        LessonSceneParam(
          'frame',
          LessonSceneParamType.number,
          label: 'Frame',
          min: 1,
          max: 100000,
          fallback: '1',
        ),
        LessonSceneParam(
          'led',
          LessonSceneParamType.number,
          label: 'LED',
          min: 1,
          max: 1000,
          fallback: '1',
        ),
        LessonSceneParam('pin', LessonSceneParamType.pin, label: 'Data pin'),
        LessonSceneParam(
          'from_ms',
          LessonSceneParamType.number,
          label: 'From',
          unit: 'ms',
          min: 0,
          max: 90000,
          fallback: '0',
        ),
        LessonSceneParam(
          'to_ms',
          LessonSceneParamType.number,
          label: 'To',
          unit: 'ms',
          min: 1,
          max: 90000,
          fallback: '2000',
        ),
      ],
    ),
  ])
    k.id: k,
};

/// One scene placed in a lesson: its kind and the values the line gives.
class LessonSceneSpec {
  const LessonSceneSpec(this.kind, this.args, {this.line = ''});

  final String kind;

  /// The values as written: `{r1: 10k, r2: 4k7}`.
  final Map<String, String> args;

  /// The whole line, for messages.
  final String line;

  Map<String, Object?> toJson() => {'kind': kind, 'args': args};

  static LessonSceneSpec fromJson(Map<String, Object?> j) =>
      LessonSceneSpec('${j['kind']}', {
        for (final e in (j['args'] as Map? ?? const {}).entries)
          '${e.key}': '${e.value}',
      });
}

final _sceneLine = RegExp(r'^### Scene:\s*([a-z0-9-]+)\s*(?:\((.*)\))?\s*$');

/// Whether [line] is a scene line, written or not.
bool isLessonSceneLine(String line) =>
    line.trimRight().startsWith('### Scene:');

/// Reads a `### Scene: kind (name: value, ...)` line. Null when [line] is
/// not one, or is one written wrong ([sceneLineProblem] says how).
LessonSceneSpec? parseLessonSceneLine(String line) {
  final m = _sceneLine.firstMatch(line.trimRight());
  if (m == null) return null;
  final args = <String, String>{};
  final body = m.group(2)?.trim() ?? '';
  if (body.isNotEmpty) {
    for (final part in body.split(',')) {
      final colon = part.indexOf(':');
      if (colon <= 0) return null;
      final name = part.substring(0, colon).trim();
      final value = part.substring(colon + 1).trim();
      if (name.isEmpty || value.isEmpty || args.containsKey(name)) return null;
      args[name] = value;
    }
  }
  return LessonSceneSpec(m.group(1)!, args, line: line.trim());
}

/// Every scene line in [markdown], outside code blocks, in order.
List<String> lessonSceneLinesIn(String markdown) {
  final out = <String>[];
  var inCode = false;
  for (final line in markdown.split('\n')) {
    if (line.trimLeft().startsWith('```')) inCode = !inCode;
    if (!inCode && isLessonSceneLine(line)) out.add(line.trim());
  }
  return out;
}

/// The scenes in [markdown], in order. A line written wrong is left out.
List<LessonSceneSpec> lessonScenesIn(String markdown) => [
  for (final l in lessonSceneLinesIn(markdown)) ?parseLessonSceneLine(l),
];

/// What is wrong with scene line [line] on [board] in a lesson with
/// [circuit] (the circuit's text), or an empty list when nothing is.
List<String> lessonSceneLineProblems(
  String line, {
  required String board,
  String? circuit,
}) {
  final spec = parseLessonSceneLine(line);
  if (spec == null) {
    return [
      'Write a scene as ### Scene: kind (name: value, name: value), such as '
          '### Scene: divider (r1: 10k, r2: 4k7). Each name once.',
    ];
  }
  final kind = lessonSceneKinds[spec.kind];
  if (kind == null) {
    return [
      'There is no scene "${spec.kind}". Scenes: '
          '${lessonSceneKinds.keys.join(', ')}.',
    ];
  }
  final out = <String>[];
  final b = boardById(spec.args['board'] ?? board);
  if (b == null) out.add('There is no board "${spec.args['board']}".');
  for (final MapEntry(key: name, :value) in spec.args.entries) {
    final p = kind.param(name);
    if (p == null) {
      out.add(
        '${kind.id} has no "$name". It takes '
        '${kind.params.map((p) => p.name).join(', ')}.',
      );
      continue;
    }
    final why = _valueProblem(p, value, b);
    if (why != null) out.add('$name: $why');
  }
  if (out.isNotEmpty) return out;
  try {
    final m = lessonSceneModel(spec, board: board, circuit: circuit);
    if (m['problem'] case final String why) out.add(why);
  } on ArgumentError catch (e) {
    out.add('${e.message}');
  }
  return out;
}

String? _valueProblem(LessonSceneParam p, String value, BoardSpec? b) {
  switch (p.type) {
    case LessonSceneParamType.number:
      final n = parseSi(value);
      if (n == null) return '"$value" is not a number.';
      if (p.min != null && n < p.min!) return 'is below ${p.min} ${p.unit}.';
      if (p.max != null && n > p.max!) return 'is above ${p.max} ${p.unit}.';
    case LessonSceneParamType.choice:
      if (!p.choices.contains(value)) {
        return 'is one of ${p.choices.join(', ')}.';
      }
    case LessonSceneParamType.flag:
      if (!const {'yes', 'no', 'true', 'false'}.contains(value)) {
        return 'is yes or no.';
      }
    case LessonSceneParamType.pin:
    case LessonSceneParamType.pins:
      for (final pin in value.split(RegExp(r'\s+'))) {
        if (b != null && b.resolve(pin) == null) {
          return '${b.name} has no pin $pin.';
        }
      }
    case LessonSceneParamType.text:
      if (p.name == 'board' && boardById(value) == null) {
        return 'there is no board "$value".';
      }
  }
  return null;
}

/// The values a scene runs with: the line's, then [values] the learner
/// set with the controls, then each parameter's default.
Map<String, String> lessonSceneValues(
  LessonSceneSpec spec, {
  Map<String, Object?> values = const {},
}) {
  final kind = lessonSceneKinds[spec.kind];
  if (kind == null) throw ArgumentError('There is no scene "${spec.kind}".');
  return {
    for (final p in kind.params)
      if (values[p.name] ?? spec.args[p.name] ?? p.fallback case final v?)
        p.name: '$v',
  };
}

/// What `learn.trace` is asked for, past the lesson's id, to draw scene
/// [spec] on [board] in a lesson with [circuit]: null for a scene that
/// does not run the lesson. A timing scene asks for its pins over its
/// window, an spi scene for its byte with the bus pins, a ws2812 scene for
/// the frames on its data pin, and a gatt scene for the board's Bluetooth
/// LE table at the end of the run.
Map<String, Object?>? lessonSceneTraceArgs(
  LessonSceneSpec spec, {
  String board = 'uno',
  String? circuit,
}) {
  final kind = lessonSceneKinds[spec.kind];
  if (kind == null || !kind.needsLesson) return null;
  final a = LessonSceneArgs(lessonSceneValues(spec));
  final b = boardById(a.raw['board'] ?? board) ?? boardById('uno')!;
  final from = a.number('from_ms').round();
  final to = a.number('to_ms', 2000).round();
  return switch (kind.id) {
    'timing' => {'pins': a.pins('pins'), 'from_ms': from, 'to_ms': to},
    'spi' => {
      'pins': spiScenePins(b, a.raw['cs']),
      'from_ms': from,
      'to_ms': to,
      'spi': a.number('byte', 1).round(),
    },
    'ws2812' => {
      'pins': [?ws2812Pin(a.raw['pin'], circuit)],
      'from_ms': from,
      'to_ms': to,
      'frames': true,
    },
    'gatt' => {'pins': const <String>[], 'ble': true},
    _ => null,
  };
}

/// What scene [spec] shows on [board] with the learner's [values]: its
/// title, the controls with their values, readouts, a sentence for a
/// screen reader, and what to draw. Throws [ArgumentError] for a scene
/// that is not in [lessonSceneKinds].
///
/// The `timing` scene draws a run of the lesson: [circuit] is the lesson's
/// circuit and [lessonTrace] the pin history the app fetched with
/// `learn.trace`, which this places on the scene.
Map<String, Object?> lessonSceneModel(
  LessonSceneSpec spec, {
  String board = 'uno',
  String? circuit,
  Map<String, Object?> values = const {},
  Map<String, Object?>? lessonTrace,
}) {
  final kind = lessonSceneKinds[spec.kind];
  if (kind == null) throw ArgumentError('There is no scene "${spec.kind}".');
  final v = lessonSceneValues(spec, values: values);
  final b = boardById(v['board'] ?? board) ?? boardById('uno')!;
  final model = buildLessonSceneModel(
    kind.id,
    LessonSceneArgs(v),
    b,
    circuit: circuit,
    trace: lessonTrace,
  );
  return {
    'kind': kind.id,
    'group': kind.group.name,
    'title': kind.title,
    'animated': kind.animated,
    'board': b.id,
    'controls': [
      for (final p in kind.params)
        if (p.live &&
            !(model['hideControls'] as List? ?? const []).contains(p.name))
          {...p.toJson(), 'value': v[p.name]},
    ],
    ...model,
    // A scene that cannot draw says why, to a screen reader too.
    if (model['problem'] case final String why
        when '${model['describe'] ?? ''}'.isEmpty)
      'describe': why,
  };
}
