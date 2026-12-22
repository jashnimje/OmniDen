import 'hal.dart';

/// The facts about a board that change how a sketch runs: its integer
/// widths, its predefined macros and pin names, and its pin mode numbers.
class Board {
  const Board({
    required this.id,
    required this.name,
    required this.intBits,
    required this.doubleBits,
    required this.pointerBytes,
    required this.charSigned,
    required this.isAvr,
    required this.defines,
    required this.pinNames,
    required this.pinModes,
    required this.interruptModes,
    required this.eepromSize,
    required this.adcBits,
    required this.maxOpsPerMs,
    this.interruptPins,
  });

  /// The id the app uses, such as `uno` or `esp32`.
  final String id;
  final String name;

  /// 16 on AVR boards, 32 on the 32-bit boards.
  final int intBits;

  /// 32 on AVR boards, where `double` is the same as `float`.
  final int doubleBits;

  /// `sizeof` a pointer.
  final int pointerBytes;

  /// Whether plain `char` is signed. It is on AVR and not on the ESP32,
  /// ESP8266 or Pico.
  final bool charSigned;

  /// AVR boards keep `min`, `max`, `abs` and `round` as macros, and have no
  /// `Serial.printf`.
  final bool isAvr;

  /// Macros the board's core defines, such as `ARDUINO_AVR_UNO`.
  final Map<String, String> defines;

  /// Pin names such as `A0`, `LED_BUILTIN` and `D5`, with their numbers.
  final Map<String, int> pinNames;

  /// The number each pin mode macro has on this core.
  final Map<String, int> pinModes;

  /// The numbers of `RISING`, `FALLING` and `CHANGE` on this core.
  final Map<String, int> interruptModes;

  final int eepromSize;

  /// The default `analogRead` resolution.
  final int adcBits;

  /// The instruction cap: how many interpreter steps one simulated
  /// millisecond holds. A loop that never waits still moves simulated time
  /// forward at this rate, so it can never hang the app.
  final int maxOpsPerMs;

  /// On AVR boards `attachInterrupt` takes an interrupt number, and this
  /// maps it to its pin. Null where the number is the pin.
  final List<int>? interruptPins;

  int get longBits => 32;

  /// The ESP32, ESP32-S3 and ESP32-C3, which share one core.
  bool get isEsp32Family => id.startsWith('esp32');

  /// The ESP8266 boards: the NodeMCU and the D1 mini.
  bool get isEsp8266 => id == 'esp8266' || id == 'd1_mini';

  /// The Pico W and Pico 2 W, on the RP2040 and RP2350 core.
  bool get isRp2 => id == 'pico_w' || id == 'pico2_w';

  /// The chip's name, as `ESP.getChipModel()` gives it on the ESP32 family.
  String get chipModel => switch (id) {
    'esp32s3' => 'ESP32-S3',
    'esp32c3' => 'ESP32-C3',
    'esp32' => 'ESP32-D0WD-V3',
    'esp8266' || 'd1_mini' => 'ESP8266',
    'pico2_w' => 'RP2350',
    'pico_w' => 'RP2040',
    _ => name,
  };

  /// The CPU clock in MHz.
  int get cpuMhz => switch (id) {
    'esp32' || 'esp32s3' => 240,
    'esp32c3' => 160,
    'esp8266' || 'd1_mini' => 80,
    'pico2_w' => 150,
    'pico_w' => 133,
    _ => 16,
  };

  /// The GPIOs with a capacitive touch sensor, by touch number: the
  /// ESP32's T0 to T9 and the S3's T1 to T14. None on the C3.
  Map<int, int> get touchPins => switch (id) {
    'esp32' => const {
      0: 4,
      1: 0,
      2: 2,
      3: 15,
      4: 13,
      5: 12,
      6: 14,
      7: 27,
      8: 33,
      9: 32,
    },
    'esp32s3' => {for (var t = 1; t <= 14; t++) t: t},
    _ => const {},
  };

  /// The ESP32's two DAC pins. The S3 and C3 have no DAC.
  List<int> get dacPins => id == 'esp32' ? const [25, 26] : const [];

  /// LEDC PWM channels and their widest resolution, in bits: 16 channels
  /// of up to 20 bits on the ESP32, 8 of 14 on the S3 and 6 of 14 on the
  /// C3.
  (int, int) get ledc => switch (id) {
    'esp32' => (16, 20),
    'esp32s3' => (8, 14),
    'esp32c3' => (6, 14),
    _ => (0, 0),
  };

  /// The default pins of a hardware serial port, as (rx, tx), or null
  /// where the core leaves them to the sketch. Port 0 is the USB one.
  (int, int)? serialPinsOf(int port) => switch ((id, port)) {
    ('esp32', 0) => (3, 1),
    ('esp32', 1) => (26, 27),
    ('esp32', 2) => (4, 25),
    ('esp32s3', 0) => (44, 43),
    ('esp32s3', 1) => (15, 16),
    ('esp32s3', 2) => (19, 20),
    ('esp32c3', 0) => (20, 21),
    ('esp32c3', 1) => (18, 19),
    ('pico_w' || 'pico2_w', 1) => (1, 0),
    ('pico_w' || 'pico2_w', 2) => (9, 8),
    ('esp8266' || 'd1_mini', 0) => (3, 1),
    _ => null,
  };

  /// The HAL pin mode for a mode number the sketch passed.
  PinMode? pinModeFor(int value) {
    for (final e in pinModes.entries) {
      if (e.value == value) {
        return switch (e.key) {
          'INPUT' => PinMode.input,
          'OUTPUT' => PinMode.output,
          'INPUT_PULLUP' => PinMode.inputPullup,
          'INPUT_PULLDOWN' => PinMode.inputPulldown,
          _ => null,
        };
      }
    }
    return null;
  }

  /// The HAL edge for an interrupt mode number.
  InterruptMode? interruptModeFor(int value) {
    for (final e in interruptModes.entries) {
      if (e.value == value) {
        return switch (e.key) {
          'RISING' => InterruptMode.rising,
          'FALLING' => InterruptMode.falling,
          'CHANGE' => InterruptMode.change,
          'LOW' || 'ONLOW' => InterruptMode.low,
          'HIGH' || 'ONHIGH' => InterruptMode.high,
          _ => null,
        };
      }
    }
    return null;
  }

  static const uno = Board(
    id: 'uno',
    name: 'Uno',
    intBits: 16,
    doubleBits: 32,
    pointerBytes: 2,
    charSigned: true,
    isAvr: true,
    defines: {
      'ARDUINO': '10819',
      'ARDUINO_AVR_UNO': '1',
      'ARDUINO_ARCH_AVR': '1',
      '__AVR__': '1',
      '__AVR_ATmega328P__': '1',
      'F_CPU': '16000000L',
    },
    pinNames: _unoPins,
    pinModes: _avrModes,
    interruptModes: _avrEdges,
    eepromSize: 1024,
    adcBits: 10,
    maxOpsPerMs: 4000,
    interruptPins: [2, 3],
  );

  static const nano = Board(
    id: 'nano',
    name: 'Nano',
    intBits: 16,
    doubleBits: 32,
    pointerBytes: 2,
    charSigned: true,
    isAvr: true,
    defines: {
      'ARDUINO': '10819',
      'ARDUINO_AVR_NANO': '1',
      'ARDUINO_ARCH_AVR': '1',
      '__AVR__': '1',
      '__AVR_ATmega328P__': '1',
      'F_CPU': '16000000L',
    },
    pinNames: {..._unoPins, 'A6': 20, 'A7': 21},
    pinModes: _avrModes,
    interruptModes: _avrEdges,
    eepromSize: 1024,
    adcBits: 10,
    maxOpsPerMs: 4000,
    interruptPins: [2, 3],
  );

  static const esp32 = Board(
    id: 'esp32',
    name: 'ESP32',
    intBits: 32,
    doubleBits: 64,
    pointerBytes: 4,
    charSigned: false,
    isAvr: false,
    defines: {
      'ARDUINO': '10819',
      'ESP32': '1',
      'ARDUINO_ARCH_ESP32': '1',
      'ARDUINO_ESP32_DEV': '1',
      'ESP_PLATFORM': '1',
    },
    pinNames: {
      'LED_BUILTIN': 2,
      'A0': 36,
      'A3': 39,
      'A4': 32,
      'A5': 33,
      'A6': 34,
      'A7': 35,
      'SDA': 21,
      'SCL': 22,
      'SS': 5,
      'MOSI': 23,
      'MISO': 19,
      'SCK': 18,
      'TX': 1,
      'RX': 3,
      'T0': 4,
      'T1': 0,
      'T2': 2,
      'T3': 15,
      'T4': 13,
      'T5': 12,
      'T6': 14,
      'T7': 27,
      'T8': 33,
      'T9': 32,
      'DAC1': 25,
      'DAC2': 26,
    },
    pinModes: {
      'INPUT': 0x01,
      'OUTPUT': 0x03,
      'INPUT_PULLUP': 0x05,
      'INPUT_PULLDOWN': 0x09,
    },
    interruptModes: {
      'RISING': 1,
      'FALLING': 2,
      'CHANGE': 3,
      'ONLOW': 4,
      'ONHIGH': 5,
    },
    eepromSize: 4096,
    adcBits: 12,
    maxOpsPerMs: 16000,
  );

  static const esp8266 = Board(
    id: 'esp8266',
    name: 'ESP8266',
    intBits: 32,
    doubleBits: 64,
    pointerBytes: 4,
    charSigned: false,
    isAvr: false,
    defines: {
      'ARDUINO': '10819',
      'ESP8266': '1',
      'ARDUINO_ARCH_ESP8266': '1',
      'ARDUINO_ESP8266_NODEMCU_ESP12E': '1',
    },
    pinNames: {
      'LED_BUILTIN': 2,
      'D0': 16,
      'D1': 5,
      'D2': 4,
      'D3': 0,
      'D4': 2,
      'D5': 14,
      'D6': 12,
      'D7': 13,
      'D8': 15,
      'A0': 17,
      'SDA': 4,
      'SCL': 5,
    },
    pinModes: {'INPUT': 0, 'OUTPUT': 1, 'INPUT_PULLUP': 2},
    interruptModes: {
      'RISING': 1,
      'FALLING': 2,
      'CHANGE': 3,
      'ONLOW': 4,
      'ONHIGH': 5,
    },
    eepromSize: 4096,
    adcBits: 10,
    maxOpsPerMs: 12000,
  );

  static const picoW = Board(
    id: 'pico_w',
    name: 'Pico W',
    intBits: 32,
    doubleBits: 64,
    pointerBytes: 4,
    charSigned: false,
    isAvr: false,
    defines: {
      'ARDUINO': '10819',
      'ARDUINO_ARCH_RP2040': '1',
      'ARDUINO_RASPBERRY_PI_PICO_W': '1',
      'PICO_RP2040': '1',
    },
    pinNames: {'LED_BUILTIN': 64, 'A0': 26, 'A1': 27, 'A2': 28, 'A3': 29},
    pinModes: {'INPUT': 0, 'OUTPUT': 1, 'INPUT_PULLUP': 2, 'INPUT_PULLDOWN': 3},
    interruptModes: {'CHANGE': 2, 'FALLING': 3, 'RISING': 4},
    eepromSize: 4096,
    adcBits: 10,
    maxOpsPerMs: 12000,
  );

  /// The ESP32-S3 DevKitC-1. The core's LED_BUILTIN is the RGB LED on
  /// GPIO 48 of the first boards; the simulator's board map puts it on
  /// GPIO 38, as the current DevKitC-1 does, so LED_BUILTIN is 38 here.
  static const esp32s3 = Board(
    id: 'esp32s3',
    name: 'ESP32-S3',
    intBits: 32,
    doubleBits: 64,
    pointerBytes: 4,
    charSigned: false,
    isAvr: false,
    defines: {
      'ARDUINO': '10819',
      'ESP32': '1',
      'ARDUINO_ARCH_ESP32': '1',
      'ARDUINO_ESP32S3_DEV': '1',
      'CONFIG_IDF_TARGET_ESP32S3': '1',
      'ESP_PLATFORM': '1',
      'F_CPU': '240000000L',
    },
    pinNames: {
      'LED_BUILTIN': 38,
      'RGB_BUILTIN': 38,
      'TX': 43,
      'RX': 44,
      'SDA': 8,
      'SCL': 9,
      'SS': 10,
      'MOSI': 11,
      'MISO': 13,
      'SCK': 12,
      'A0': 1,
      'A1': 2,
      'A2': 3,
      'A3': 4,
      'A4': 5,
      'A5': 6,
      'A6': 7,
      'A7': 8,
      'A8': 9,
      'A9': 10,
      'A10': 11,
      'A11': 12,
      'A12': 13,
      'A13': 14,
      'A14': 15,
      'A15': 16,
      'A16': 17,
      'A17': 18,
      'A18': 19,
      'A19': 20,
      'T1': 1,
      'T2': 2,
      'T3': 3,
      'T4': 4,
      'T5': 5,
      'T6': 6,
      'T7': 7,
      'T8': 8,
      'T9': 9,
      'T10': 10,
      'T11': 11,
      'T12': 12,
      'T13': 13,
      'T14': 14,
    },
    pinModes: _esp32Modes,
    interruptModes: _esp32Edges,
    eepromSize: 4096,
    adcBits: 12,
    maxOpsPerMs: 16000,
  );

  /// The ESP32-C3 DevKitM-1, a single RISC-V core. Its LED_BUILTIN is the
  /// RGB LED on GPIO 8, given here as the GPIO itself.
  static const esp32c3 = Board(
    id: 'esp32c3',
    name: 'ESP32-C3',
    intBits: 32,
    doubleBits: 64,
    pointerBytes: 4,
    charSigned: false,
    isAvr: false,
    defines: {
      'ARDUINO': '10819',
      'ESP32': '1',
      'ARDUINO_ARCH_ESP32': '1',
      'ARDUINO_ESP32C3_DEV': '1',
      'CONFIG_IDF_TARGET_ESP32C3': '1',
      'ESP_PLATFORM': '1',
      'F_CPU': '160000000L',
    },
    pinNames: {
      'LED_BUILTIN': 8,
      'RGB_BUILTIN': 8,
      'TX': 21,
      'RX': 20,
      'SDA': 8,
      'SCL': 9,
      'SS': 7,
      'MOSI': 6,
      'MISO': 5,
      'SCK': 4,
      'A0': 0,
      'A1': 1,
      'A2': 2,
      'A3': 3,
      'A4': 4,
      'A5': 5,
    },
    pinModes: _esp32Modes,
    interruptModes: _esp32Edges,
    eepromSize: 4096,
    adcBits: 12,
    maxOpsPerMs: 12000,
  );

  /// The D1 mini: the ESP8266 core with the same D pin names.
  static const d1Mini = Board(
    id: 'd1_mini',
    name: 'D1 mini',
    intBits: 32,
    doubleBits: 64,
    pointerBytes: 4,
    charSigned: false,
    isAvr: false,
    defines: {
      'ARDUINO': '10819',
      'ESP8266': '1',
      'ARDUINO_ARCH_ESP8266': '1',
      'ARDUINO_ESP8266_WEMOS_D1MINI': '1',
    },
    pinNames: _esp8266Pins,
    pinModes: {'INPUT': 0, 'OUTPUT': 1, 'INPUT_PULLUP': 2},
    interruptModes: _esp32Edges,
    eepromSize: 4096,
    adcBits: 10,
    maxOpsPerMs: 12000,
  );

  /// The Pico 2 W, on the RP2350 in its Arm mode.
  static const pico2W = Board(
    id: 'pico2_w',
    name: 'Pico 2 W',
    intBits: 32,
    doubleBits: 64,
    pointerBytes: 4,
    charSigned: false,
    isAvr: false,
    defines: {
      'ARDUINO': '10819',
      'ARDUINO_ARCH_RP2040': '1',
      'ARDUINO_RASPBERRY_PI_PICO_2W': '1',
      'PICO_RP2350': '1',
      'F_CPU': '150000000L',
    },
    pinNames: {'LED_BUILTIN': 64, 'A0': 26, 'A1': 27, 'A2': 28, 'A3': 29},
    pinModes: {'INPUT': 0, 'OUTPUT': 1, 'INPUT_PULLUP': 2, 'INPUT_PULLDOWN': 3},
    interruptModes: {'CHANGE': 2, 'FALLING': 3, 'RISING': 4},
    eepromSize: 4096,
    adcBits: 10,
    maxOpsPerMs: 14000,
  );

  static const all = [
    uno,
    nano,
    esp32,
    esp32s3,
    esp32c3,
    esp8266,
    d1Mini,
    picoW,
    pico2W,
  ];

  /// The board with [id], or null.
  static Board? byId(String id) {
    for (final b in all) {
      if (b.id == id) return b;
    }
    return null;
  }
}

const _unoPins = {
  'LED_BUILTIN': 13,
  'A0': 14,
  'A1': 15,
  'A2': 16,
  'A3': 17,
  'A4': 18,
  'A5': 19,
  'SDA': 18,
  'SCL': 19,
  'SS': 10,
  'MOSI': 11,
  'MISO': 12,
  'SCK': 13,
};

const _avrModes = {'INPUT': 0, 'OUTPUT': 1, 'INPUT_PULLUP': 2};
const _esp32Modes = {
  'INPUT': 0x01,
  'OUTPUT': 0x03,
  'INPUT_PULLUP': 0x05,
  'INPUT_PULLDOWN': 0x09,
};
const _esp32Edges = {
  'RISING': 1,
  'FALLING': 2,
  'CHANGE': 3,
  'ONLOW': 4,
  'ONHIGH': 5,
};
const _esp8266Pins = {
  'LED_BUILTIN': 2,
  'D0': 16,
  'D1': 5,
  'D2': 4,
  'D3': 0,
  'D4': 2,
  'D5': 14,
  'D6': 12,
  'D7': 13,
  'D8': 15,
  'A0': 17,
  'SDA': 4,
  'SCL': 5,
};
const _avrEdges = {'CHANGE': 1, 'FALLING': 2, 'RISING': 3};
