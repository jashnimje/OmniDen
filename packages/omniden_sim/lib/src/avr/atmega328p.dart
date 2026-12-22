/// The ATmega328P of the Uno and Nano, built from the vendored AVR core and
/// wired to the shared layer: GPIO ports to board pins, timers 0 to 2 with
/// their PWM outputs, the ADC reading solved net voltages, USART0 to the
/// serial bus, TWI to the I2C bus, SPI, the EEPROM, the watchdog, external
/// and pin-change interrupts, and SLEEP skipping idle time.
library;

import 'dart:typed_data';

import '../bus/spi.dart' show SpiClocking;
import '../core/chip.dart';
import '../core/pins.dart';
import 'cpu/cpu.dart';
import 'cpu/instruction.dart';
import 'peripherals/adc.dart';
import 'peripherals/clock.dart';
import 'peripherals/eeprom.dart';
import 'peripherals/gpio.dart';
import 'peripherals/spi.dart';
import 'peripherals/timer.dart';
import 'peripherals/twi.dart';
import 'peripherals/usart.dart';
import 'peripherals/watchdog.dart';

const int _smcr = 0x53;

class Atmega328p implements Chip {
  /// Runs [flash] (up to 32 KB, from [parseIntelHex]) on [io]. [eeprom],
  /// when given, is the 1 KB the EEPROM starts with.
  Atmega328p(Uint8List flash, this.io, {List<int>? eeprom, this.clockHz = 16e6})
    : cpu = CPU(_program(flash), sramBytes: 2048) {
    _ratio = _Ratio(clockHz);
    if (eeprom != null) _eeprom.memory.setAll(0, eeprom.take(1024));
    _wire();
  }

  static Uint16List _program(Uint8List flash) {
    final words = Uint16List(0x4000);
    final bytes = Uint8List.view(words.buffer);
    bytes.setAll(0, flash.take(0x8000));
    return words;
  }

  final ChipIo io;
  final CPU cpu;
  @override
  final double clockHz;
  late final _Ratio _ratio;

  late final AVRIOPort portB, portC, portD;
  late final AVRUSART usart;
  late final AVRTWI twi;
  late final AVRSPI spi;
  late final AVRADC adc;
  final EEPROMMemoryBackend _eeprom = EEPROMMemoryBackend(1024);

  int _deadline = 0;
  bool _sleeping = false;
  late final List<AVRTimer> _timers;
  late final AVRWatchdog _watchdog;
  int _instructions = 0;
  String? _halted;
  int _noise = 0x2545f491;

  @override
  int get instructions => _instructions;

  @override
  String? get halted => _halted;

  @override
  List<int> get eeprom => _eeprom.memory;

  int get nowNs => _ratio.ns(cpu.cycles);

  /// The GPIO number of each port bit: D0-D7 on port D, D8-D13 on port B,
  /// A0-A5 (14 to 19) on port C.
  static int? gpioOf(AVRIOPort port, int bit, AVRIOPort b, AVRIOPort c) {
    if (port == b) return bit < 6 ? 8 + bit : null;
    if (port == c) return bit < 6 ? 14 + bit : null;
    return bit;
  }

  void _wire() {
    final clock = io.clock;
    portB = AVRIOPort(cpu, portBConfig);
    portC = AVRIOPort(cpu, portCConfig);
    portD = AVRIOPort(cpu, portDConfig);
    _timers = [
      AVRTimer(cpu, timer0Config),
      AVRTimer(cpu, timer1Config),
      AVRTimer(cpu, timer2Config),
    ];
    final avrClock = AVRClock(cpu, clockHz.round());
    _watchdog = AVRWatchdog(cpu, watchdogConfig, avrClock);
    AVREEPROM(cpu, _eeprom);

    for (final port in [portB, portC, portD]) {
      final pinReg = port.portConfig.PIN;
      port.addListener((value, old) => _portChanged(port));
      cpu.readHooks[pinReg] = (addr) => _readPins(port);
      for (var bit = 0; bit < 8; bit++) {
        final g = gpioOf(port, bit, portB, portC);
        final pin = g == null ? null : io.pins[g];
        if (pin == null) continue;
        final b = bit;
        pin.onInput = (level) => port.setPin(b, level ?? _noiseBit());
        port.setPin(b, pin.level ?? false);
      }
    }

    adc = AVRADC(cpu, adcConfig);
    adc.onADCRead = _adcRead;

    usart = AVRUSART(cpu, usart0Config, clockHz.round());
    usart.onByteTransmit = (b) {
      clock.syncTo(nowNs);
      io.serial.send(b);
    };
    usart.onConfigurationChange = () => io.serial.baud = usart.baudRate;
    usart.onRxComplete = () => io.serial.drain();
    io.serial.toChip = (b) => usart.writeByte(b);

    twi = AVRTWI(cpu, twiConfig, clockHz.round());
    twi.eventHandler = _TwiBridge(this);

    spi = AVRSPI(cpu, spiConfig, clockHz.round());
    spi.onTransfer = (mosi) {
      clock.syncTo(nowNs);
      final spcr = cpu.data[spiConfig.SPCR];
      return io.spi.transfer(
        mosi,
        clocking: SpiClocking(
          bitNs: (spi.clockDivider * 1e9 / clockHz).round(),
          cpol: spcr & SPCR_CPOL != 0,
          cpha: spcr & SPCR_CPHA != 0,
          msbFirst: spcr & SPCR_DORD == 0,
        ),
      );
    };

    cpu.onSleep = () {
      if (cpu.data[_smcr] & 1 != 0) {
        _sleeping = true;
        _deadline = cpu.cycles;
      }
    };
    clock.onEarliestChanged = (t) {
      final c = _ratio.cycles(t);
      if (c < _deadline) _deadline = c;
    };
  }

  bool _noiseBit() {
    // xorshift: floating pins read noise, the same noise every run.
    var x = _noise;
    x ^= (x << 13) & 0xffffffff;
    x ^= x >> 17;
    x ^= (x << 5) & 0xffffffff;
    _noise = x;
    return x & 0x100 != 0;
  }

  void _portChanged(AVRIOPort port) {
    io.clock.syncTo(nowNs);
    for (var bit = 0; bit < 8; bit++) {
      final g = gpioOf(port, bit, portB, portC);
      final pin = g == null ? null : io.pins[g];
      if (pin == null) continue;
      pin.setDrive(switch (port.pinState(bit)) {
        PinState.High => Drive.high,
        PinState.Low => Drive.low,
        PinState.InputPullUp => Drive.pullUp,
        PinState.Input => Drive.floating,
      });
    }
  }

  int _readPins(AVRIOPort port) {
    final reg = port.portConfig.PIN;
    var value = cpu.data[reg];
    final ddr = cpu.data[port.portConfig.DDR];
    for (var bit = 0; bit < 8; bit++) {
      if (ddr & (1 << bit) != 0) continue;
      final g = gpioOf(port, bit, portB, portC);
      final pin = g == null ? null : io.pins[g];
      if (pin == null || pin.level != null) continue;
      io.clock.syncTo(nowNs);
      value = pin.read(_noiseBit) ? value | (1 << bit) : value & ~(1 << bit);
    }
    return value;
  }

  void _adcRead(ADCMuxInput input) {
    io.clock.syncTo(nowNs);
    var volts = 0.0;
    if (input is ADCMuxInputSingleEnded) {
      final pin = io.pins[14 + input.channel];
      if (pin != null) {
        volts = pin.net.floating
            ? (_noise & 0x3ff) / 1023 * adc.avcc
            : pin.volts;
        _noiseBit();
      }
    } else if (input is ADCMuxInputConstant) {
      volts = input.voltage;
    } else if (input is ADCMuxInputTemperature) {
      volts = 0.314;
    }
    final raw = (volts / adc.referenceVoltage * 1024).floor().clamp(0, 1023);
    cpu.addClockEvent(() => adc.completeADCRead(raw), adc.sampleCycles);
  }

  @override
  void runUntil(int time) {
    final clock = io.clock;
    while (_halted == null) {
      clock.syncTo(nowNs);
      clock.fireDue();
      if (clock.now >= time) return;
      final next = clock.nextEventTime;
      final stop = next != null && next < time ? next : time;
      _deadline = _ratio.cycles(stop);
      if (_deadline <= cpu.cycles) _deadline = cpu.cycles + 1;
      try {
        if (_sleeping) {
          _sleep();
        } else {
          _run();
        }
      } on RangeError catch (e) {
        _halted =
            'The program read or wrote memory outside the chip\'s 2 KB of RAM at '
            'address 0x${(cpu.pc * 2).toRadixString(16)}. ($e)';
      }
    }
  }

  void _run() {
    final cpu = this.cpu;
    var n = 0;
    while (cpu.cycles < _deadline) {
      avrInstruction(cpu);
      cpu.tick();
      n++;
    }
    _instructions += n;
  }

  void _sleep() {
    // Power-down (SM 010) and standby (SM 110) stop the timers' clocks, so
    // only the watchdog, a pin or another chip wakes it, as a LowPower
    // sleep of 8 s does on a real Uno.
    final mode = (cpu.data[_smcr] >> 1) & 7;
    if (mode == 2 || mode == 6) return _powerDown();
    // Asleep the CPU runs nothing until an interrupt, so jump straight to
    // the next timer or peripheral event.
    final next = cpu.nextClockEvent?.cycles;
    cpu.cycles = next != null && next < _deadline ? next : _deadline;
    final pc = cpu.pc;
    cpu.tick();
    if (cpu.pc != pc) _sleeping = false;
  }

  /// Sleeps to the watchdog's next timeout or [_deadline], the first of
  /// the two, with the timers stood still the while.
  void _powerDown() {
    int? watchdog;
    final events = <AVRClockEventEntry>[];
    for (var e = cpu.nextClockEvent; e != null; e = e.next) {
      events.add(e);
      if (e.callback == _watchdog.checkWatchdog) watchdog ??= e.cycles;
    }
    final target = watchdog != null && watchdog < _deadline
        ? watchdog
        : _deadline;
    final slept = target - cpu.cycles;
    if (slept > 0) {
      for (final e in events) {
        if (e.callback != _watchdog.checkWatchdog) e.cycles += slept;
      }
      for (final t in _timers) {
        if (t.lastCycle != 0) t.lastCycle += slept;
      }
      events.sort((a, b) => a.cycles.compareTo(b.cycles));
      for (var i = 0; i < events.length; i++) {
        events[i].next = i + 1 < events.length ? events[i + 1] : null;
      }
      cpu.nextClockEvent = events.firstOrNull;
      cpu.cycles = target;
    }
    final pc = cpu.pc;
    cpu.tick();
    if (cpu.pc != pc) _sleeping = false;
  }

  @override
  void step() {
    if (_halted != null) return;
    io.clock.syncTo(nowNs);
    io.clock.fireDue();
    _deadline = cpu.cycles + 1;
    _sleeping ? _sleep() : _run();
    io.clock.syncTo(nowNs);
    io.clock.fireDue();
  }
}

/// Converts between CPU cycles and nanoseconds without floating point.
class _Ratio {
  _Ratio(double hz) {
    var n = 1000000000, d = hz.round();
    final g = _gcd(n, d);
    _num = n ~/ g;
    _den = d ~/ g;
  }

  late final int _num, _den;

  static int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);

  int ns(int cycles) => cycles * _num ~/ _den;

  /// The first cycle at or after [ns].
  int cycles(int ns) => (ns * _den + _num - 1) ~/ _num;
}

/// The TWI peripheral's steps, carried to the shared I2C bus. Each step
/// completes after the bits it puts on the wire at the SCL rate.
class _TwiBridge implements TWIEventHandler {
  _TwiBridge(this.chip);

  final Atmega328p chip;

  AVRTWI get twi => chip.twi;

  int _bits(int n) {
    final f = twi.sclFrequency;
    return f <= 0 ? 1 : (chip.clockHz / f * n).round();
  }

  void _later(int bits, void Function() done) {
    chip.io.clock.syncTo(chip.nowNs);
    chip.cpu.addClockEvent(done, _bits(bits));
  }

  bool _read = false;

  @override
  void start(bool repeated) => _later(1, twi.completeStart);

  @override
  void stop() {
    chip.io.i2c.stop();
    _later(1, twi.completeStop);
  }

  @override
  void connectToSlave(int addr, bool write) {
    _read = !write;
    final ack = chip.io.i2c.start(addr, read: _read);
    _later(9, () => twi.completeConnect(ack));
  }

  @override
  void writeByte(int value) {
    final ack = chip.io.i2c.write(value);
    _later(9, () => twi.completeWrite(ack));
  }

  @override
  void readByte(bool ack) {
    final v = chip.io.i2c.read(ack: ack);
    _later(9, () => twi.completeRead(v));
  }
}
