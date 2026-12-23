/// One board, as its file in `boards/` describes it. `boards/FORMAT.md`
/// says what each field means.
library;

import 'vocab.dart';

/// A chip erratum that changes what a board can do, by silicon stepping.
class Erratum {
  const Erratum({required this.id, required this.note, this.stepping});

  final String id;

  /// The stepping it applies to, `A2`. Null when it applies to every one.
  final String? stepping;
  final String note;
}

class Mcu {
  const Mcu({
    required this.part,
    required this.chip,
    required this.family,
    required this.arch,
    required this.clockMhz,
    this.core,
    this.cores = 1,
    this.stepping,
    this.errata = const [],
  });

  final String part;
  final String chip;
  final String family;
  final String arch;
  final String? core;
  final int cores;
  final double clockMhz;

  /// The silicon stepping boards ship with, where it matters.
  final String? stepping;
  final List<Erratum> errata;
}

class ModuleVariant {
  const ModuleVariant({
    required this.id,
    required this.part,
    this.board,
    this.note,
  });

  final String id;
  final String part;

  /// The board file that covers this module, when one does.
  final String? board;
  final String? note;
}

class Module {
  const Module({
    required this.id,
    required this.part,
    this.variants = const [],
  });

  final String id;
  final String part;
  final List<ModuleVariant> variants;
}

class Memory {
  const Memory({this.flashKb, this.sramKb, this.psramKb, this.eepromBytes});

  final int? flashKb;

  /// Kilobytes, 2.5 on an ATmega32U4.
  final double? sramKb;
  final int? psramKb;

  /// A real EEPROM. A core's emulated one is [InterpFacts.eepromBytes].
  final int? eepromBytes;
}

class Power {
  const Power({
    required this.logicVolts,
    this.vinVolts,
    this.inputVolts,
    this.fiveVoltTolerant = false,
  });

  final double logicVolts;

  /// What VIN or VSYS measures on USB power.
  final double? vinVolts;
  final (double, double)? inputVolts;

  /// Whether every GPIO takes 5 V. A pin can say otherwise for itself.
  final bool fiveVoltTolerant;
}

/// The simulator's model of how a pin drives and loads a circuit.
class Electrical {
  const Electrical({
    required this.family,
    required this.outputOhms,
    required this.ratedMa,
    required this.maxMa,
    required this.pullUpOhms,
    this.pullDownOhms,
    this.maxInputVolts,
  });

  final String family;
  final double outputOhms;
  final double ratedMa;
  final double maxMa;
  final double pullUpOhms;
  final double? pullDownOhms;
  final double? maxInputVolts;
}

/// One attenuation setting: its dB and the volts that read 0 and full
/// scale.
typedef AdcRange = ({double db, double low, double high});

class Adc {
  const Adc({
    required this.bits,
    required this.units,
    this.attenuation = const [],
    this.defaultAttenuation = 0,
    this.fullScale,
    this.inputOhms,
  });

  final int bits;
  final Map<int, AdcUnitState> units;
  final List<AdcRange> attenuation;
  final int defaultAttenuation;

  /// The one full-scale voltage of a converter with no attenuation.
  final double? fullScale;

  /// The load an analog header pin puts on a circuit, where the board
  /// scales it down for the converter (the NodeMCU's 220 kOhm over
  /// 100 kOhm on A0), in ohms.
  final double? inputOhms;
}

class Pwm {
  const Pwm({required this.kind, this.channels, this.maxBits, this.groups = 1});

  final String kind;
  final int? channels;
  final int? maxBits;

  /// How many groups the channels split into, each with timers of its own
  /// (the classic ESP32's LEDC has a high and a low speed group).
  final int groups;
}

class I2cBus {
  const I2cBus({required this.sda, required this.scl});

  final int sda;
  final int scl;
}

class SpiBus {
  const SpiBus({
    required this.mosi,
    required this.miso,
    required this.sck,
    this.ss,
    this.ssOutput = false,
  });

  final int mosi;
  final int miso;
  final int sck;
  final int? ss;

  /// An SPI master that must keep [ss] an output (the AVR).
  final bool ssOutput;
}

class Uart {
  const Uart({
    required this.port,
    required this.tx,
    required this.rx,
    this.console = false,
  });

  final int port;
  final int tx;
  final int rx;

  /// The UART behind the board's USB serial bridge.
  final bool console;
}

class Buses {
  const Buses({this.i2c = const [], this.spi = const [], this.uart = const []});

  final List<I2cBus> i2c;
  final List<SpiBus> spi;
  final List<Uart> uart;
}

/// One GPIO and what it can do.
class Pin {
  const Pin({
    required this.gpio,
    required this.caps,
    this.adcUnit,
    this.adcChannel,
    this.touch,
    this.dac,
    this.port,
    this.why,
    this.fiveVoltTolerant,
    this.maxMa,
    this.wiredTo,
  });

  final int gpio;
  final Set<PinCap> caps;
  final int? adcUnit;
  final int? adcChannel;
  final int? touch;
  final int? dac;

  /// The chip's own name for the pin, `PB5`.
  final String? port;

  /// Why a strapping, reserved, flash or radio pin is what it is.
  final String? why;

  /// Whether it takes 5 V, when it differs from the board's
  /// [Power.fiveVoltTolerant].
  final bool? fiveVoltTolerant;

  /// The most current it sources or sinks, where it is below the chip's
  /// usual limit.
  final double? maxMa;

  /// The part on the board it is wired to: a solder bridge, the debugger's
  /// serial port, an LED matrix.
  final String? wiredTo;

  bool has(PinCap cap) => caps.contains(cap);

  /// Whether the board keeps it for itself.
  bool get kept => caps.any(PinCap.kept.contains);

  /// An analog pin with no digital function: the Nano's A6.
  bool get analogOnly =>
      has(PinCap.analog) && !has(PinCap.digital) && !has(PinCap.inputOnly);
}

class Led {
  const Led({
    required this.kind,
    required this.active,
    this.gpio,
    this.radioPin,
    this.enableGpio,
    this.note,
  });

  final int? gpio;

  /// The radio chip's own GPIO, for an LED wired there (the Pico W's).
  final int? radioPin;

  /// A GPIO that powers the LED, which must be driven before it lights.
  final int? enableGpio;
  final String kind;
  final String active;
  final String? note;
}

class Button {
  const Button({required this.name, this.gpio});

  final String name;
  final int? gpio;
}

/// One place on a header row.
class HeaderEntry {
  const HeaderEntry({
    required this.number,
    required this.label,
    this.gpio,
    this.power,
  });

  const HeaderEntry.gap()
    : number = null,
      label = '',
      gpio = null,
      power = null;

  /// Its pin number on the row, or null for a gap.
  final int? number;
  final String label;
  final int? gpio;
  final PowerRail? power;

  bool get isGap => number == null;
}

class HeaderRow {
  const HeaderRow({
    required this.id,
    required this.side,
    required this.pins,
    required this.count,
    this.location = 'edge',
  });

  final String id;
  final String side;
  final List<HeaderEntry> pins;

  /// How many pins the row has, gaps aside.
  final int count;

  /// `edge`, `icsp`, `back` or `connector`.
  final String location;
}

class Breadboard {
  const Breadboard({required this.straddles, required this.freeHoles});

  final bool straddles;
  final (int, int) freeHoles;
}

class Physical {
  const Physical({
    required this.rows,
    required this.usb,
    required this.naming,
    this.sizeMm,
    this.pitchMm,
    this.rowSpacingIn,
    this.breadboard,
  });

  final List<HeaderRow> rows;
  final String usb;
  final String naming;
  final (double, double)? sizeMm;
  final double? pitchMm;
  final double? rowSpacingIn;
  final Breadboard? breadboard;

  Iterable<HeaderEntry> get entries sync* {
    for (final r in rows) {
      for (final p in r.pins) {
        if (!p.isGap) yield p;
      }
    }
  }
}

class ArduinoToolchain {
  const ArduinoToolchain({
    required this.package,
    required this.version,
    required this.fqbn,
    required this.artifact,
    this.index,
    this.charSigned,
    this.pinNumbering,
  });

  final String package;
  final String version;
  final String fqbn;
  final String artifact;
  final String? index;

  /// Whether plain `char` is signed with this core's compiler.
  final bool? charSigned;

  /// How the core numbers pins in a sketch: `gpio` or `board`.
  final String? pinNumbering;

  /// `esp32:esp32@3.3.13`, as arduino-cli installs it.
  String get core => '$package@$version';
}

/// A toolchain other than the Arduino core: PlatformIO, MicroPython,
/// CircuitPython or a vendor SDK.
class Toolchain {
  const Toolchain({required this.name, required this.target, this.charSigned});

  /// The PlatformIO platform, or the SDK's name.
  final String name;

  /// The board or target id that toolchain uses.
  final String target;
  final bool? charSigned;
}

class Toolchains {
  const Toolchains({
    this.arduino,
    this.platformio,
    this.micropython,
    this.circuitpython,
    this.sdk,
  });

  final ArduinoToolchain? arduino;
  final Toolchain? platformio;
  final String? micropython;
  final String? circuitpython;
  final Toolchain? sdk;

  bool get isEmpty =>
      arduino == null &&
      platformio == null &&
      micropython == null &&
      circuitpython == null &&
      sdk == null;
}

/// One way to put a program on the board.
class FlashMethod {
  const FlashMethod({
    required this.method,
    this.chip,
    this.baud,
    this.protocol,
    this.entry,
    this.rescan = false,
    this.volume,
    this.familyId,
    this.address,
    this.tool,
    this.note,
  });

  final String method;

  /// The id `board.flash` takes for this method.
  final String? chip;
  final int? baud;

  /// The tool's own protocol name: avrdude's `arduino`, `wiring`, `avr109`.
  final String? protocol;

  /// How the board enters its loader.
  final String? entry;

  /// Whether the port goes away and comes back under another name after the
  /// entry, so the flasher must look for it again.
  final bool rescan;

  /// The UF2 or mass storage drive's name.
  final String? volume;

  /// The UF2 family id, `0xe48bff56`.
  final String? familyId;

  /// Where the image is written, `0x1000`.
  final String? address;
  final String? tool;
  final String? note;
}

class UsbId {
  const UsbId({
    required this.vid,
    required this.pid,
    required this.port,
    this.mode = 'app',
    this.what,
    this.note,
  });

  final int vid;
  final int pid;

  /// `native`, `bridge` or `debugger`.
  final String port;

  /// `app` while a program runs, `bootloader` while the loader does, `both`
  /// where the two show the same id.
  final String mode;
  final String? what;
  final String? note;

  /// `303a:1001`.
  String get id =>
      '${vid.toRadixString(16).padLeft(4, '0')}:'
      '${pid.toRadixString(16).padLeft(4, '0')}';
}

class Flashing {
  const Flashing({
    this.methods = const [],
    this.bootloader,
    this.usb = const [],
  });

  final List<FlashMethod> methods;
  final String? bootloader;
  final List<UsbId> usb;
}

class DebugPort {
  const DebugPort({this.pins = const {}, this.connector, this.probe});

  /// The signal names (`swdio`, `tck`) and their GPIOs.
  final Map<String, int> pins;
  final String? connector;
  final String? probe;
}

class Debug {
  const Debug({this.swd, this.jtag});

  final DebugPort? swd;
  final DebugPort? jtag;
}

class SimTarget {
  const SimTarget({
    required this.path,
    required this.fidelity,
    this.model,
    this.ready = true,
  });

  final SimPath path;
  final Fidelity fidelity;

  /// The chip model, for [SimPath.chip].
  final String? model;

  /// False for a path the board is meant to take once its chip model or
  /// its interpreter facts exist.
  final bool ready;
}

class Simulate {
  const Simulate({required this.paths, this.why});

  final List<SimTarget> paths;

  /// Why a board has no path ready.
  final String? why;

  /// The paths that run today.
  List<SimTarget> get ready => [
    for (final p in paths)
      if (p.ready) p,
  ];

  /// The chip model id, when one runs this board today.
  String? get chipModel => [
    for (final p in ready)
      if (p.path == SimPath.chip) p.model,
  ].firstOrNull;

  /// Whether [path] runs this board today.
  bool has(SimPath path) => ready.any((p) => p.path == path);
}

/// What changes how a sketch runs on the interpreter. A board with no
/// interpreter path ready carries only the facts it knows.
class InterpFacts {
  const InterpFacts({
    this.intBits,
    this.longBits,
    this.doubleBits,
    this.pointerBytes,
    this.charSigned,
    this.name,
    this.chipModel,
    this.defines = const {},
    this.pinNames = const {},
    this.pinModes = const {},
    this.interruptModes = const {},
    this.eepromBytes,
    this.adcBits,
    this.maxOpsPerMs,
    this.interruptPins,
    this.serialDefaults = true,
    this.serialPorts,
    this.touchBits,
    this.adcWidths = const [],
    this.deepSleepWakeups = const [],
  });

  final String? name;
  final int? intBits;
  final int? longBits;
  final int? doubleBits;
  final int? pointerBytes;
  final bool? charSigned;
  final String? chipModel;
  final Map<String, String> defines;
  final Map<String, int> pinNames;
  final Map<String, int> pinModes;
  final Map<String, int> interruptModes;
  final List<int>? interruptPins;
  final int? eepromBytes;
  final int? adcBits;
  final int? maxOpsPerMs;

  /// False where the core gives no default UART pins.
  final bool serialDefaults;

  /// The hardware serial objects the core defines, by number: 0 is
  /// `Serial`, 1 `Serial1`, 2 `Serial2`.
  final List<int>? serialPorts;

  /// The width of a `touchRead` reading (`touch_value_t`), in bits.
  final int? touchBits;

  /// The resolutions `analogSetWidth` takes, empty on a core without it.
  final List<int> adcWidths;

  /// What can wake the chip from deep sleep through the core's calls.
  final List<String> deepSleepWakeups;
}

/// One build target of the firmware for a board, such as one bootloader
/// option of a Nano.
class FirmwareBuild {
  const FirmwareBuild({required this.fqbn, this.note});

  final String fqbn;
  final String? note;
}

/// A firmware feature a build leaves out to fit its board, and why.
class LeftOut {
  const LeftOut({required this.feature, required this.why});

  /// A key of `firmwareFeatures`: `nfc_rc522`.
  final String feature;
  final String why;
}

class Firmware {
  const Firmware({
    required this.supported,
    this.profile,
    this.fqbn,
    this.builds = const [],
    this.macro,
    this.leaveOut = const [],
    this.image,
    this.imageName,
    this.why,
  });

  final bool supported;

  /// The firmware's `BoardProfile` name.
  final String? profile;

  /// The full build target of a firmware build, when it differs from the
  /// board's plain one.
  final String? fqbn;

  /// Every build target, for a board built more than one way (a Nano's two
  /// bootloaders). Empty when [fqbn] or the board's plain target is the one.
  final List<FirmwareBuild> builds;

  /// The macro the board's core defines (`ARDUINO_AVR_NANO`), which the
  /// generated header keys [leaveOut] on.
  final String? macro;

  /// The features this board's build leaves out to fit, each with why.
  final List<LeftOut> leaveOut;

  /// The prebuilt image the app ships, and what the firmware sheet calls it.
  final String? image;
  final String? imageName;
  final String? why;
}

class Release {
  const Release({this.samples = false, this.samplesName, this.lessons = false});

  final bool samples;
  final String? samplesName;
  final bool lessons;
}

class Suggest {
  const Suggest({this.digital = const [], this.analog = const [], this.servo});

  final List<int> digital;
  final List<int> analog;
  final List<int>? servo;
}

class Board {
  Board({
    required this.id,
    required this.name,
    required this.vendor,
    required this.source,
    required this.mcu,
    required this.power,
    required this.capabilities,
    required this.pins,
    required this.physical,
    required this.simulate,
    required this.firmware,
    this.file = '',
    this.aliases = const [],
    this.inherits,
    this.sources = const [],
    this.unverified = const [],
    this.notes = const [],
    this.module,
    this.memory = const Memory(),
    this.electrical,
    this.radios = const {},
    this.adc,
    this.dacBits,
    this.touchRisesWithFinger = false,
    this.pwm,
    this.buses = const Buses(),
    this.pinAliases = const {},
    this.leds = const [],
    this.buttons = const [],
    this.toolchains = const Toolchains(),
    this.flash = const Flashing(),
    this.debug = const Debug(),
    this.interp,
    this.release = const Release(),
    this.suggest,
  });

  /// The file it was read from.
  final String file;
  final String id;
  final String name;
  final String vendor;
  final List<String> aliases;
  final String? inherits;
  final String source;
  final List<String> sources;

  /// Dotted keys no primary source confirmed, whether the file gives a
  /// value for them or leaves them out.
  final List<String> unverified;
  final List<String> notes;
  final Mcu mcu;
  final Module? module;
  final Memory memory;
  final Power power;
  final Electrical? electrical;
  final Set<BoardCap> capabilities;
  final Map<BoardCap, String> radios;
  final Adc? adc;
  final int? dacBits;
  final bool touchRisesWithFinger;
  final Pwm? pwm;
  final Buses buses;

  /// Every GPIO, lowest first.
  final Map<int, Pin> pins;
  final Map<String, int> pinAliases;
  final List<Led> leds;
  final List<Button> buttons;
  final Physical physical;
  final Toolchains toolchains;
  final Flashing flash;
  final Debug debug;
  final Simulate simulate;
  final InterpFacts? interp;
  final Firmware firmware;
  final Release release;
  final Suggest? suggest;

  bool has(BoardCap cap) => capabilities.contains(cap);

  Pin? pin(int gpio) => pins[gpio];

  /// Every GPIO number, lowest first.
  List<int> get gpios => pins.keys.toList()..sort();

  /// The GPIOs on the headers, lowest first.
  List<int> get headerGpios => {
    for (final e in physical.entries)
      if (e.gpio != null) e.gpio!,
  }.toList()..sort();

  /// The GPIOs with [cap], lowest first.
  List<int> pinsWith(PinCap cap) => [
    for (final g in gpios)
      if (pins[g]!.has(cap)) g,
  ];

  /// The state of the ADC unit behind [gpio], or null when it has none.
  AdcUnitState? adcState(int gpio) {
    final unit = pins[gpio]?.adcUnit;
    return unit == null ? null : adc?.units[unit];
  }

  /// Whether [gpio] reads analog voltages, with Wi-Fi on or off.
  bool readsAnalog(int gpio, {required bool wifiOn}) {
    final pin = pins[gpio];
    if (pin == null || !pin.has(PinCap.analog)) return false;
    return switch (adcState(gpio)) {
      AdcUnitState.ok => true,
      AdcUnitState.blockedByWifi => !wifiOn,
      _ => false,
    };
  }

  /// The derived `analog_no_wifi`: an analog pin that reads only while
  /// Wi-Fi is off.
  bool analogNoWifi(int gpio) =>
      (pins[gpio]?.has(PinCap.analog) ?? false) &&
      adcState(gpio) == AdcUnitState.blockedByWifi;

  /// Whether [gpio] takes 5 V.
  bool fiveVoltTolerant(int gpio) =>
      pins[gpio]?.fiveVoltTolerant ?? power.fiveVoltTolerant;

  /// The flash entries Omni Den writes this board with itself: the ESP ROM
  /// loader and STK500 for a chip `board.flash` takes, and a UF2 file on
  /// the RPI-RP2 drive.
  List<FlashMethod> get omniFlash => [
    for (final m in flash.methods)
      if (omniFlashMethods.contains(m.method))
        if (m.method == 'uf2' ? m.volume == omniUf2Volume : m.chip != null) m,
  ];

  /// The first flash entry by [method], or null.
  FlashMethod? flashBy(String method) =>
      flash.methods.where((m) => m.method == method).firstOrNull;

  /// The full build target of the Omni Den firmware for this board: the
  /// first one when it is built more than one way.
  String? get firmwareFqbn => firmwareFqbns.firstOrNull;

  /// Every build target of the Omni Den firmware for this board.
  List<String> get firmwareFqbns {
    if (!firmware.supported) return const [];
    if (firmware.builds.isNotEmpty) {
      return [for (final b in firmware.builds) b.fqbn];
    }
    final one = firmware.fqbn ?? toolchains.arduino?.fqbn;
    return one == null ? const [] : [one];
  }
}
