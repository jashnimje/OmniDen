import 'package:omniden_catalog/omniden_catalog.dart' as catalog;

import 'hal.dart';

/// The facts about a board that change how a sketch runs: its integer
/// widths, its predefined macros and pin names, and its pin mode numbers.
/// Every board here is read from its file in `boards/`, the interpreter
/// facts from its `interp` block and the rest from its pins, buses and
/// chip.
class Board {
  const Board({
    required this.id,
    required this.name,
    required this.family,
    required this.intBits,
    required this.longBits,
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
    required this.chipModel,
    required this.cpuMhz,
    required this.cores,
    this.interruptPins,
    this.touchPins = const {},
    this.dacPins = const [],
    this.ledc = (0, 0),
    this.serialPins = const {},
    this.touchRisesWithFinger = false,
    this.serialPorts = const [0],
    this.touchBits = 16,
    this.adcWidths = const [],
    this.deepSleepWakeups = const [],
    this.ledcGroups = 1,
    this.gpioCount = 0,
  });

  /// The interpreter's view of [b], from its `interp` block. Throws when
  /// the board has no interpreter path ready.
  factory Board.fromCatalog(catalog.Board b) {
    final f = b.interp;
    if (f == null || !b.simulate.has(catalog.SimPath.interp)) {
      throw ArgumentError.value(b.id, 'board', 'has no interpreter path');
    }
    final pwm = b.pwm;
    return Board(
      id: b.id,
      name: f.name!,
      family: b.mcu.family,
      intBits: f.intBits!,
      longBits: f.longBits!,
      doubleBits: f.doubleBits!,
      pointerBytes: f.pointerBytes!,
      charSigned: f.charSigned!,
      isAvr: b.mcu.arch == 'avr',
      defines: f.defines,
      pinNames: f.pinNames,
      pinModes: f.pinModes,
      interruptModes: f.interruptModes,
      eepromSize: f.eepromBytes!,
      adcBits: f.adcBits!,
      maxOpsPerMs: f.maxOpsPerMs!,
      interruptPins: f.interruptPins,
      chipModel: f.chipModel!,
      cpuMhz: b.mcu.clockMhz.round(),
      cores: b.mcu.cores,
      touchPins: {
        for (final g in b.pinsWith(catalog.PinCap.touch)) b.pins[g]!.touch!: g,
      },
      dacPins: b.pinsWith(catalog.PinCap.dac),
      ledc: pwm != null && pwm.kind == 'ledc'
          ? (pwm.channels ?? 0, pwm.maxBits ?? 0)
          : (0, 0),
      serialPins: {
        if (f.serialDefaults)
          for (final u in b.buses.uart) u.port: (u.rx, u.tx),
      },
      touchRisesWithFinger: b.touchRisesWithFinger,
      serialPorts: f.serialPorts!,
      touchBits: f.touchBits ?? 16,
      adcWidths: f.adcWidths,
      deepSleepWakeups: f.deepSleepWakeups,
      ledcGroups: pwm?.kind == 'ledc' ? pwm!.groups : 1,
      gpioCount: b.gpios.isEmpty ? 0 : b.gpios.last + 1,
    );
  }

  /// The id the app uses, such as `uno` or `esp32`.
  final String id;
  final String name;

  /// The chip family the board file names: `avr`, `esp32`, `esp8266`,
  /// `rp2`.
  final String family;

  /// 16 on AVR boards, 32 on the 32-bit boards.
  final int intBits;
  final int longBits;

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

  /// The chip's name, as `ESP.getChipModel()` gives it on the ESP32 family.
  final String chipModel;

  /// The CPU clock in MHz.
  final int cpuMhz;

  /// How many CPU cores the chip has.
  final int cores;

  /// The GPIOs with a capacitive touch sensor, by touch number: the
  /// ESP32's T0 to T9 and the S3's T1 to T14.
  final Map<int, int> touchPins;

  /// The GPIOs with a DAC behind them, by DAC channel.
  final List<int> dacPins;

  /// LEDC PWM channels and their widest resolution, in bits, or (0, 0) on
  /// a chip with no LEDC.
  final (int, int) ledc;

  /// The default pins of each hardware serial port the core sets up, as
  /// (rx, tx), by port number.
  final Map<int, (int, int)> serialPins;

  /// Whether a finger raises the touch reading (the S3) or lowers it.
  final bool touchRisesWithFinger;

  /// The hardware serial objects the core defines: 0 is `Serial`, 1
  /// `Serial1`, 2 `Serial2`.
  final List<int> serialPorts;

  /// The width of a `touchRead` reading, `touch_value_t`, in bits.
  final int touchBits;

  /// The resolutions `analogSetWidth` takes, empty where the core has no
  /// `analogSetWidth`.
  final List<int> adcWidths;

  /// What can wake the chip from deep sleep: `timer`, `ext0`, `ext1`,
  /// `touch`, `gpio`, `ulp`.
  final List<String> deepSleepWakeups;

  /// The groups the LEDC channels split into, each with its own four
  /// timers: two on the classic ESP32.
  final int ledcGroups;

  /// The GPIO numbers the chip has, the highest plus one, as
  /// `SOC_GPIO_PIN_COUNT` gives it.
  final int gpioCount;

  /// The ESP32 family, which shares one core.
  bool get isEsp32Family => family == 'esp32';

  /// The ESP8266 boards: the NodeMCU and the D1 mini.
  bool get isEsp8266 => family == 'esp8266';

  /// The RP2040 and RP2350 boards.
  bool get isRp2 => family == 'rp2';

  /// The default pins of a hardware serial port, as (rx, tx), or null
  /// where the core leaves them to the sketch. Port 0 is the USB one.
  (int, int)? serialPinsOf(int port) => serialPins[port];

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

  static final uno = byId('uno')!;
  static final nano = byId('nano')!;
  static final esp32 = byId('esp32')!;
  static final esp32s3 = byId('esp32s3')!;
  static final esp32c3 = byId('esp32c3')!;
  static final esp8266 = byId('esp8266')!;
  static final d1Mini = byId('d1_mini')!;
  static final picoW = byId('pico_w')!;
  static final pico2W = byId('pico2_w')!;

  /// Every board the interpreter runs: each catalogue board with an
  /// interpreter path ready.
  static final List<Board> all = List.unmodifiable([
    for (final b in catalog.builtInCatalog.boards)
      if (b.simulate.has(catalog.SimPath.interp)) Board.fromCatalog(b),
  ]);

  static final Map<String, Board> _byId = {for (final b in all) b.id: b};

  /// The board with [id], or null.
  static Board? byId(String id) => _byId[id];
}
