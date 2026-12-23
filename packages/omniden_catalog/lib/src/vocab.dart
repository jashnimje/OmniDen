/// The words a board file uses, each with the name it is written as.
library;

/// What one GPIO can do, or what the board keeps it for.
enum PinCap {
  digital('digital'),
  inputOnly('input_only'),
  pullup('pullup'),
  pulldown('pulldown'),
  analog('analog'),
  dac('dac'),
  touch('touch'),
  pwm('pwm'),
  servo('servo'),
  strapping('strapping'),
  reserved('reserved'),
  flash('flash'),
  radio('radio'),
  serial('serial'),
  usb('usb'),
  led('led');

  const PinCap(this.wire);

  /// The name in a board file.
  final String wire;

  static PinCap? parse(String wire) {
    for (final c in values) {
      if (c.wire == wire) return c;
    }
    return null;
  }

  /// Pins the board keeps for itself: nothing else may use them.
  static const kept = {reserved, flash, radio};
}

/// What a board has, as a whole.
enum BoardCap {
  gpio('gpio', 'GPIO pins'),
  adc('adc', 'analog inputs'),
  dac('dac', 'DAC'),
  pwm('pwm', 'PWM'),
  touch('touch', 'touch pins'),
  i2c('i2c', 'I2C bus'),
  spi('spi', 'SPI bus'),
  uart('uart', 'UART'),
  timers('timers', 'timers'),
  interrupts('interrupts', 'pin interrupts'),
  wifi('wifi', 'Wi-Fi'),
  ble('ble', 'Bluetooth LE'),
  btClassic('bt_classic', 'classic Bluetooth'),
  thread('thread', 'Thread radio'),
  zigbee('zigbee', 'Zigbee radio'),
  lora('lora', 'LoRa radio'),
  ethernet('ethernet', 'Ethernet'),
  can('can', 'CAN bus'),
  i2s('i2s', 'I2S'),
  deepSleep('deep_sleep', 'deep sleep'),
  nvs('nvs', 'settings storage'),
  eeprom('eeprom', 'EEPROM'),
  usbNative('usb_native', 'native USB'),
  psram('psram', 'PSRAM'),
  pio('pio', 'PIO'),
  rtc('rtc', 'real-time clock'),
  sdio('sdio', 'SDIO'),
  sdCard('sd_card', 'SD card slot'),
  hid('hid', 'USB keyboard and mouse'),
  camera('camera', 'camera'),
  display('display', 'display'),
  nfc('nfc', 'NFC'),
  usbHost('usb_host', 'USB host');

  const BoardCap(this.wire, this.words);

  final String wire;

  /// How a refusal names it: "The Uno has no Wi-Fi."
  final String words;

  static BoardCap? parse(String wire) {
    for (final c in values) {
      if (c.wire == wire) return c;
    }
    return null;
  }

  /// The radios a board file lists under `radios`.
  static const radios = {wifi, ble, btClassic, thread, zigbee, lora};
}

/// The maker steps a capability belongs to, in the order a maker meets
/// them.
enum MakerStep {
  /// Running the program: run, pause, step, reset, speed.
  run('run'),

  /// Working the circuit's parts while it runs.
  input('input'),

  /// The program's serial port and the monitor that shows it.
  serial('serial'),

  /// The network the program reaches.
  network('network'),

  /// The chip's peripherals the program uses.
  peripheral('peripheral'),

  /// Building, flashing and debugging.
  toolchain('toolchain');

  const MakerStep(this.wire);

  final String wire;
}

/// Every control the maker steps touch, as `catalog.support` answers it:
/// at the board, at the target the program runs on, and on the device in
/// hand. A greyed control in the app, a CLI answer and an agent's question
/// all name one of these.
enum MakerCap {
  run('run', MakerStep.run, 'Running the program'),
  pause('pause', MakerStep.run, 'Pause'),
  stepInstruction('step_instruction', MakerStep.run, 'Stepping by instruction'),
  stepMs('step_ms', MakerStep.run, 'Stepping by milliseconds'),
  reset('reset', MakerStep.run, 'Starting again'),
  speed('speed', MakerStep.run, 'Changing the speed'),

  /// A button held down and let go.
  inputPress('input_press', MakerStep.input, 'Pressing a part\'s button'),

  /// A switch turned on or off.
  inputToggle('input_toggle', MakerStep.input, 'Flipping a part\'s switch'),

  /// A knob, a light level, a distance: a value in a range.
  inputRange('input_range', MakerStep.input, 'Turning a part\'s knob'),

  /// Text a part sends, such as a phone over Bluetooth.
  inputText('input_text', MakerStep.input, 'Typing into a part'),

  /// The program's own serial port: what it prints and reads.
  serial('serial', MakerStep.serial, 'Serial'),

  /// Watching that port and typing into it from the app.
  serialMonitor('serial_monitor', MakerStep.serial, 'The serial monitor'),
  wifi('wifi', MakerStep.network, 'Wi-Fi', board: BoardCap.wifi),
  mqtt('mqtt', MakerStep.network, 'MQTT'),
  http('http', MakerStep.network, 'HTTP'),
  ble('ble', MakerStep.network, 'Bluetooth LE', board: BoardCap.ble),
  gpio('gpio', MakerStep.peripheral, 'GPIO', board: BoardCap.gpio),
  adc('adc', MakerStep.peripheral, 'Analog input', board: BoardCap.adc),
  dac('dac', MakerStep.peripheral, 'DAC', board: BoardCap.dac),
  pwm('pwm', MakerStep.peripheral, 'PWM', board: BoardCap.pwm),
  touch('touch', MakerStep.peripheral, 'Touch', board: BoardCap.touch),
  i2c('i2c', MakerStep.peripheral, 'I2C', board: BoardCap.i2c),
  spi('spi', MakerStep.peripheral, 'SPI', board: BoardCap.spi),
  uart('uart', MakerStep.peripheral, 'UART', board: BoardCap.uart),
  i2s('i2s', MakerStep.peripheral, 'I2S', board: BoardCap.i2s),
  can('can', MakerStep.peripheral, 'CAN', board: BoardCap.can),

  /// Turning the sketch into the program the board runs.
  build('build', MakerStep.toolchain, 'Building'),

  /// Writing a built program to the real board.
  flash('flash', MakerStep.toolchain, 'Flashing'),

  /// Breakpoints and registers on the real chip, through a debug probe.
  debug('debug', MakerStep.toolchain, 'Debugging');

  const MakerCap(this.wire, this.step, this.words, {this.board});

  /// The name `catalog.support` takes.
  final String wire;
  final MakerStep step;

  /// What it is, at the start of a sentence: "Pause needs the simulator."
  final String words;

  /// The board capability behind it, for a network or peripheral one the
  /// board file lists.
  final BoardCap? board;

  static MakerCap? parse(String wire) {
    for (final c in values) {
      if (c.wire == wire) return c;
    }
    return null;
  }

  /// The ones a running session's controls use: what `session.open`
  /// answers with.
  static List<MakerCap> get session => [
    for (final c in values)
      if (c.step == MakerStep.run ||
          c.step == MakerStep.input ||
          c.step == MakerStep.serial ||
          c.step == MakerStep.network)
        c,
  ];
}

/// Where a program runs, as a session or `catalog.support` names it: a
/// simulator target, or a real board on a port (`board:usb:1a86:7523`), or
/// one under a debug probe (`probe:<id>`). The real-board and probe
/// targets answer what they are declared to do before their sessions are
/// built.
enum TargetKind {
  simChip('sim.chip', 'cycle'),
  simInterp('sim.interp', 'source'),
  board('board', 'hardware'),
  probe('probe', 'hardware');

  const TargetKind(this.wire, this.fidelity);

  /// The target id, or for a real board the part before its `:`.
  final String wire;

  /// How exact it is: `cycle` on the Uno's chip model, `source` on the
  /// interpreter, `hardware` on a real board.
  final String fidelity;

  /// The simulator path it takes on a board, for a simulator target.
  SimPath? get path => switch (this) {
    simChip => SimPath.chip,
    simInterp => SimPath.interp,
    _ => null,
  };

  bool get real => this == board || this == probe;

  /// The kind of [target]: `sim.chip`, `sim.interp`, `board`, `board:PORT`,
  /// `probe` or `probe:ID`. Null for anything else.
  static TargetKind? parse(String target) {
    for (final k in values) {
      if (target == k.wire) return k;
      if (k.real && target.startsWith('${k.wire}:')) return k;
    }
    return null;
  }
}

/// The flash methods Omni Den writes a board with itself: the ESP ROM
/// loader and STK500 in the engine, and a UF2 file on the RPI-RP2 drive a
/// Pico shows while BOOTSEL is held.
const omniFlashMethods = {'esp_rom', 'stk500', 'uf2'};

/// The UF2 drive Omni Den's drive writer knows.
const omniUf2Volume = 'RPI-RP2';

/// Whether an ADC unit reads.
enum AdcUnitState {
  ok('ok'),

  /// It reads only while Wi-Fi is off.
  blockedByWifi('blocked_by_wifi'),

  /// The chip's errata say not to use it.
  unusable('unusable');

  const AdcUnitState(this.wire);

  final String wire;

  static AdcUnitState? parse(String wire) {
    for (final s in values) {
      if (s.wire == wire) return s;
    }
    return null;
  }
}

/// A supply pin's rail.
enum PowerRail {
  gnd('gnd'),
  v3v3('3v3'),
  v5('5v'),
  vin('vin');

  const PowerRail(this.wire);

  final String wire;

  static PowerRail? parse(String wire) {
    for (final r in values) {
      if (r.wire == wire) return r;
    }
    return null;
  }
}

/// How a simulated program runs.
enum SimPath {
  /// The compiled program on a model of the chip.
  chip('chip'),

  /// The sketch's source on the interpreter.
  interp('interp');

  const SimPath(this.wire);

  final String wire;

  static SimPath? parse(String wire) {
    for (final p in values) {
      if (p.wire == wire) return p;
    }
    return null;
  }
}

/// How exact a simulator path is.
enum Fidelity {
  cycle('cycle'),
  instruction('instruction'),
  source('source');

  const Fidelity(this.wire);

  final String wire;

  static Fidelity? parse(String wire) {
    for (final f in values) {
      if (f.wire == wire) return f;
    }
    return null;
  }
}

/// The values a few small keys take.
const mcuFamilies = {
  'avr',
  'megaavr',
  'sam',
  'nxp',
  'ch32v',
  'linux',
  'esp32',
  'esp8266',
  'rp2',
  'stm32',
  'nrf52',
  'samd',
  'renesas',
  'other',
};
const mcuArchs = {'avr', 'xtensa', 'riscv', 'arm', 'other'};

/// The C type widths a toolchain gives: `int`, `long` and `double` in bits,
/// a pointer in bytes, and whether plain `char` is signed.
typedef Widths = ({
  int intBits,
  int longBits,
  int doubleBits,
  int pointerBytes,
  bool charSigned,
});

/// avr-gcc 7.3 as the Arduino AVR cores ship it, for every AVR chip: GCC's
/// avr.h sets a 16-bit int and pointer and a signed char, and the build's
/// default double is 32 bits.
const avrWidths = (
  intBits: 16,
  longBits: 32,
  doubleBits: 32,
  pointerBytes: 2,
  charSigned: true,
);

/// The 32-bit microcontroller toolchains: arm-none-eabi-gcc (Arm, the RP2040
/// and the RP2350's Arm cores), the Xtensa ESP toolchains and riscv32 (the
/// ESP C, H and P chips, the RP2350's RISC-V cores, the CH32V003). The Arm
/// AAPCS, GCC's xtensa.h and the RISC-V psABI each make plain char
/// unsigned.
const mcu32Widths = (
  intBits: 32,
  longBits: 32,
  doubleBits: 64,
  pointerBytes: 4,
  charSigned: false,
);

/// The widths a board's toolchain gives, from its arch, or null for a board
/// whose widths depend on the system image it runs (a Linux board).
Widths? toolchainWidths({required String arch, required String family}) {
  if (family == 'linux') return null;
  return switch (arch) {
    'avr' => avrWidths,
    'arm' || 'xtensa' || 'riscv' => mcu32Widths,
    _ => null,
  };
}

const flashMethods = {
  'esp_rom',
  'stk500',
  'uf2',
  'picotool',
  'bossac',
  'dfu',
  'openocd',
  'stlink',
  'jlink',
  'nrfutil',
  'halfkay',
  'micronucleus',
  'stk500v2',
  'avr109',
  'updi',
  'isp',
  'mass_storage',
  'sdi',
  'cmsis_dap',
  'ssh',
};
const flashEntries = {
  'auto_reset',
  'touch_1200',
  'double_tap',
  'boot_button',
  'bootsel',
  'power_on',
  'manual',
  'none',
};
const usbModes = {'app', 'bootloader', 'both'};
const pinNumberings = {'gpio', 'board'};
const rowLocations = {'edge', 'icsp', 'back', 'connector'};
const usbPorts = {'native', 'bridge', 'debugger'};
const artifacts = {'hex', 'bin', 'uf2', 'elf', 'zip'};
const pwmKinds = {'ledc', 'timer', 'slice', 'software'};
const rowSides = {'left', 'right', 'top', 'bottom'};
const pinNamings = {'numbered', 'sides', 'printed'};
const usbSides = {'top', 'bottom'};
const ledKinds = {'plain', 'rgb'};
const ledLevels = {'high', 'low'};

/// The firmware features a build can leave out to fit its board, each with
/// the macro `omni_core.h` gates it on.
const firmwareFeatures = {'nfc_rc522': 'OMNI_HAS_RC522'};

/// What can wake a chip from deep sleep, as its core's sleep calls name
/// them: a timer, one RTC pin (ext0), several (ext1), a touch pad, any GPIO
/// (the C3's esp_deep_sleep_enable_gpio_wakeup) and the ULP coprocessor.
const deepSleepWakeups = {'timer', 'ext0', 'ext1', 'touch', 'gpio', 'ulp'};
