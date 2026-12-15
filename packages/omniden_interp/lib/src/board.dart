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

  static const all = [uno, nano, esp32, esp8266, picoW];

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
const _avrEdges = {'CHANGE': 1, 'FALLING': 2, 'RISING': 3};
