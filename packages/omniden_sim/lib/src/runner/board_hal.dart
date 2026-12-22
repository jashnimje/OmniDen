/// The interpreter's board hardware answered by the simulator: pins drive
/// and read the circuit's nets, analogRead reads a net's voltage through
/// the board's ADC, PWM, LEDC, tones and servo pulses toggle pins on the
/// simulator's clock, the buses reach the parts, serial goes to the serial
/// monitor or to pins, and the network is the circuit's simulated one.
library;

import 'package:omniden_interp/omniden_interp.dart';

import '../boards/boards.dart';
import '../bus/pin_uart.dart';
import '../bus/spi.dart';
import '../core/pins.dart';
import '../core/problems.dart';
import '../core/time.dart';
import '../network/network_world.dart';
import '../parts/led_strip.dart';
import '../parts/modules.dart';
import '../parts/sensors.dart';
import 'wiring.dart';

/// The serial monitor end of the board's first port.
abstract class MonitorPort {
  void send(int byte);
  set onByte(bool Function(int byte)? take);
}

class SimBoardHal implements BoardHal {
  SimBoardHal({
    required this.wiring,
    required this.board,
    required this.eeprom,
    required this.nvs,
    required this.network,
    required this.monitor,
  }) {
    monitor.onByte = (b) {
      _rx.putIfAbsent(0, () => []).add(b);
      return true;
    };
  }

  final Wiring wiring;
  final Board board;
  final List<int> eeprom;
  @override
  final NvStore nvs;
  @override
  final NetworkWorld network;
  final MonitorPort monitor;

  /// Told of every frame of LED colours the sketch sends to a pin, whether
  /// or not a strip is wired there (the on-board RGB LED has no part).
  void Function(int pin, List<int> bytes)? onLedFrame;

  /// Told when the sketch starts a deep sleep or restarts.
  void Function(SleepWake wake)? onSleep;
  void Function()? onRestart;

  @override
  int wakeCause = WakeCause.undefined;

  SimClock get _clock => wiring.clock;
  BoardSpec get _spec => wiring.board;
  ProblemLog get _problems => wiring.problems;

  final _output = <int, bool>{};
  final _isr = <int, (InterruptMode, void Function())>{};
  final _last = <int, bool?>{};
  final _waves = <int, _Wave>{};
  final _dac = <int>{};
  final _atten = <int, int>{};
  int? _allAtten;
  final _rx = <int, List<int>>{};
  final _uartTx = <int, PinUartTx>{};
  final _uartRx = <int, PinUartRx>{};
  final _baud = <int, int>{};

  BoardPin? _pin(int pin) {
    final p = wiring.pins[pin];
    if (p == null) {
      _warn(
        'no_such_pin',
        'The sketch uses GPIO $pin, which the ${_spec.name} does not have.',
        'A pin number the board lacks reads nothing and drives nothing; the core reports an error and goes on.',
        ['board'],
      );
    }
    return p;
  }

  void _warn(
    String code,
    String message,
    String physics,
    List<String> where, {
    Severity severity = Severity.warning,
  }) => _problems.raise(
    Problem(
      code: code,
      severity: severity,
      message: message,
      physics: physics,
      lesson: 'board-pins',
      where: where,
      time: _clock.now,
    ),
  );

  /// Lets go of every pin and stops every wave, as a board does when it
  /// goes to deep sleep or restarts.
  void releaseAll() {
    for (final pin in _waves.keys.toList()) {
      _stopWave(pin);
    }
    for (final pin in _isr.keys.toList()) {
      detachInterrupt(pin);
    }
    for (final p in wiring.pins.values) {
      p.setDrive(Drive.floating);
    }
    _output.clear();
    _dac.clear();
    _rx.clear();
    for (final r in _uartRx.values) {
      r.stop();
    }
    _uartRx.clear();
    _uartTx.clear();
  }

  @override
  int get micros => _clock.now ~/ nsPerUs;

  @override
  void advance(int us) => _clock.advanceTo(_clock.now + us * nsPerUs);

  void _releaseDac(int pin, BoardPin p) {
    if (_dac.remove(pin)) p.setDrive(Drive.floating);
  }

  @override
  void pinMode(int pin, PinMode mode) {
    _stopWave(pin);
    final p = _pin(pin);
    if (p == null) return;
    _releaseDac(pin, p);
    final uses = _spec.usesOf(pin);
    if (mode == PinMode.output && uses.contains(PinUse.inputOnly)) {
      _warn(
        'input_only_output',
        '${p.label} is input only, so pinMode(OUTPUT) does nothing.',
        'GPIO ${gpioWords([for (final g in _spec.gpios)
          if (_spec.usesOf(g).contains(PinUse.inputOnly)) g])} on the ${_spec.name} have no output stage; the core refuses the mode and the pin stays an input.',
        ['board.${p.label}'],
        severity: Severity.danger,
      );
      mode = PinMode.input;
    }
    if (uses.contains(PinUse.flash)) {
      _warn(
        'flash_pin_used',
        'The sketch uses ${p.label}, which is wired to the flash chip.',
        'The chip runs its program from flash over these pins, so touching them stops a real board.',
        ['board.${p.label}'],
        severity: Severity.danger,
      );
    }
    switch (mode) {
      case PinMode.output:
        _output[pin] = true;
        p.setDrive(p.drive == Drive.pullUp ? Drive.high : Drive.low);
      case PinMode.input:
        _output.remove(pin);
        p.setDrive(Drive.floating);
      case PinMode.inputPullup:
        _output.remove(pin);
        p.setDrive(Drive.pullUp);
      case PinMode.inputPulldown:
        _output.remove(pin);
        p.setDrive(Drive.pullDown);
    }
  }

  @override
  void digitalWrite(int pin, bool high) {
    _stopWave(pin);
    final p = _pin(pin);
    if (p == null) return;
    _releaseDac(pin, p);
    if (_output[pin] == true) {
      p.setDrive(high ? Drive.high : Drive.low);
    } else if (board.isAvr) {
      // Writing an input turns its pull-up on or off, as on AVR.
      p.setDrive(high ? Drive.pullUp : Drive.floating);
    }
  }

  @override
  bool digitalRead(int pin) => _pin(pin)?.read(() => false) ?? false;

  int _attenuation(int pin) =>
      _atten[pin] ?? _allAtten ?? _spec.adc.defaultAttenuation;

  /// Whether an analog read on [pin] fails: an ADC unit Wi-Fi shares
  /// while Wi-Fi is on, or one the chip's errata say not to use. The
  /// warning names the board's own pins.
  bool _adc2Blocked(int pin) {
    final wifi = _spec.adcBlockedByWifi(pin) && network.wifiConnected;
    final errata = _spec.adcUnusable(pin);
    if (!wifi && !errata) return false;
    final unit = 'ADC${_spec.source.pins[pin]?.adcUnit ?? 2}';
    final failing = [
      for (final g in _spec.gpios)
        if (wifi ? _spec.adcBlockedByWifi(g) : _spec.adcUnusable(g)) g,
    ];
    final good = _spec.analogWithWifi;
    final instead = good.isEmpty ? '' : '; use GPIO ${gpioWords(good)}';
    final label = _spec.labelOf(pin);
    if (wifi) {
      _warn(
        'adc2_with_wifi',
        '$label is on $unit, which cannot read while Wi-Fi is on.',
        'The ${_spec.name}\'s Wi-Fi radio uses $unit, so analogRead on GPIO ${gpioWords(failing)} fails$instead.',
        ['board.$label'],
      );
    } else {
      _warn(
        'adc2_unusable',
        '$label is on $unit, which the chip\'s errata say not to use.',
        'The ${_spec.name}\'s $unit gives wrong readings, so its core refuses it and analogRead on GPIO ${gpioWords(failing)} gives 0$instead.',
        ['board.$label'],
      );
    }
    return true;
  }

  @override
  int analogRead(int pin, int bits) {
    final p = _pin(pin);
    if (p == null || _adc2Blocked(pin)) return 0;
    return _spec.adc.read(p.volts, _attenuation(pin), bits);
  }

  @override
  int analogReadMilliVolts(int pin) {
    final p = _pin(pin);
    if (p == null || _adc2Blocked(pin)) return 0;
    return _spec.adc.millivolts(p.volts, _attenuation(pin));
  }

  @override
  void analogSetAttenuation(int pin, int attenuation) {
    if (pin < 0) {
      _allAtten = attenuation;
      _atten.clear();
    } else {
      _atten[pin] = attenuation;
    }
  }

  @override
  void analogWrite(int pin, int duty, int range) {
    _output[pin] = true;
    _stopWave(pin);
    final p = _pin(pin);
    if (p == null) return;
    _releaseDac(pin, p);
    if (!_hasPwm(pin)) {
      // A pin with no timer behind it gets a level: low below half.
      p.setDrive(duty * 2 >= range ? Drive.high : Drive.low);
      return;
    }
    if (duty <= 0 || duty >= range) {
      p.setDrive(duty <= 0 ? Drive.low : Drive.high);
      return;
    }
    final period = nsPerSecond ~/ pwmHz(pin);
    _wave(pin, period, period * duty ~/ range);
  }

  @override
  void ledcWrite(int pin, int frequency, int bits, int duty) {
    _output[pin] = true;
    _stopWave(pin);
    final p = _pin(pin);
    if (p == null) return;
    _releaseDac(pin, p);
    final full = 1 << bits;
    if (frequency <= 0 || duty <= 0) {
      p.setDrive(Drive.low);
      return;
    }
    if (duty >= full) {
      p.setDrive(Drive.high);
      return;
    }
    final period = nsPerSecond ~/ frequency;
    final high = period * duty ~/ full;
    if (high <= 0) {
      p.setDrive(Drive.low);
      return;
    }
    _wave(pin, period, high);
  }

  /// The DAC's output resistance. The datasheet gives no figure; 1 kOhm is
  /// an assumption that keeps a meter or a high-impedance input reading
  /// the set voltage.
  static const dacOhms = 1000.0;

  @override
  void dacWrite(int pin, int value) {
    final p = _pin(pin);
    if (p == null) return;
    if (!_spec.dacPins.contains(pin)) {
      _warn(
        'no_dac',
        '${p.label} has no DAC.',
        'Only GPIO 25 and 26 on the ESP32 have a digital-to-analog converter.',
        ['board.${p.label}'],
      );
      return;
    }
    _stopWave(pin);
    _output[pin] = true;
    if (!_dac.contains(pin)) {
      // The pin's drive state must change, or a later write would find it
      // unchanged and leave the DAC's voltage on the pin.
      p.setDrive(p.drive == Drive.low ? Drive.high : Drive.low);
      _dac.add(pin);
    }
    p.driver.set(_spec.logicVolts * value.clamp(0, 255) / 256, dacOhms);
  }

  @override
  int touchRead(int pin) {
    if (!_spec.touchPins.contains(pin)) return 0;
    final p = _pin(pin);
    if (p == null) return 0;
    TouchPadModel? pad;
    for (final t in wiring.terminalsOf(p.net)) {
      if (t.part is TouchPadModel) pad = t.part as TouchPadModel;
    }
    return touchReading(_spec, pad: pad != null, touch: pad?.touch ?? 0);
  }

  /// What `touchRead` gives on [spec]'s touch pin: with a pad wired or a
  /// bare pin, and a finger on it from 0 (none) to 1 (a firm touch). The
  /// ESP32's count drops with a finger, the S3's rises.
  static int touchReading(
    BoardSpec spec, {
    required bool pad,
    required double touch,
  }) {
    if (spec.touchRisesWithFinger) {
      final base = pad ? 26000 : 18000;
      return base + (50000 * touch).round();
    }
    final base = pad ? 70 : 90;
    return base - ((base - 12) * touch).round();
  }

  /// The Uno and Nano pins with a timer behind them.
  static const _avrPwmPins = {3, 5, 6, 9, 10, 11};

  bool _hasPwm(int pin) => switch (_spec.family.id) {
    'avr-5v' => _avrPwmPins.contains(pin),
    'esp8266-3v3' => pin >= 0 && pin <= 15,
    _ => true,
  };

  /// The PWM rate: 980 Hz on the Uno's pins 5 and 6 and 490 Hz on its
  /// others; 1 kHz on the 32-bit boards.
  int pwmHz(int pin) => !board.isAvr
      ? 1000
      : pin == 5 || pin == 6
      ? 980
      : 490;

  void _wave(int pin, int periodNs, int highNs, {int? untilNs}) {
    final w = _Wave(periodNs, highNs);
    _waves[pin] = w;
    void rise() {
      if (!identical(_waves[pin], w)) return;
      final p = wiring.pins[pin];
      if (untilNs != null && _clock.now >= untilNs) {
        _waves.remove(pin);
        p?.setDrive(Drive.low);
        return;
      }
      p?.setDrive(Drive.high);
      final high = w.highNs;
      w.event = _clock.after(high, () {
        if (!identical(_waves[pin], w)) return;
        p?.setDrive(Drive.low);
        w.event = _clock.after(w.periodNs - high, rise);
      });
    }

    rise();
  }

  void _stopWave(int pin) {
    final w = _waves.remove(pin);
    if (w != null) _clock.cancel(w.event);
  }

  // -------------------------------------------------------------- serial

  @override
  void serialBegin(int port, int baud) {
    _baud[port] = baud;
    _uartTx[port]?.baud = baud;
    _uartRx[port]?.baud = baud;
  }

  @override
  void serialPins(int port, int rx, int tx) {
    if (port == 0) return;
    final baud = _baud[port] ?? 9600;
    _uartRx.remove(port)?.stop();
    _uartTx.remove(port);
    final rxPin = rx < 0 ? null : _pin(rx);
    final txPin = tx < 0 ? null : _pin(tx);
    if (rxPin != null) {
      if (rxPin.drive == Drive.floating) rxPin.setDrive(Drive.pullUp);
      _uartRx[port] = PinUartRx(
        _clock,
        rxPin.net,
        (b) => _rx.putIfAbsent(port, () => []).add(b),
        baud: baud,
      );
    }
    if (txPin != null) {
      _output[tx] = true;
      txPin.setDrive(Drive.high);
      _uartTx[port] = PinUartTx(
        _clock,
        (high) => txPin.setDrive(high ? Drive.high : Drive.low),
        baud: baud,
      );
    }
  }

  @override
  void serialWrite(int port, int byte) {
    if (port == 0) {
      monitor.send(byte & 0xff);
    } else {
      _uartTx[port]?.write(byte & 0xff);
    }
  }

  @override
  int serialAvailable(int port) => _rx[port]?.length ?? 0;

  @override
  int serialRead(int port) {
    final q = _rx[port];
    return q == null || q.isEmpty ? -1 : q.removeAt(0);
  }

  @override
  int serialPeek(int port) {
    final q = _rx[port];
    return q == null || q.isEmpty ? -1 : q.first;
  }

  // ------------------------------------------------------- tones, pulses

  @override
  void tone(int pin, int frequency, int durationMs) {
    _output[pin] = true;
    _stopWave(pin);
    if (frequency <= 0 || _pin(pin) == null) return;
    final period = nsPerSecond ~/ frequency;
    _wave(
      pin,
      period,
      period ~/ 2,
      untilNs: durationMs > 0 ? _clock.now + durationMs * nsPerMs : null,
    );
  }

  @override
  void noTone(int pin) {
    _stopWave(pin);
    _pin(pin)?.setDrive(Drive.low);
  }

  /// The Servo library's pulses, on the simulator's clock.
  @override
  void pulseTrain(int pin, int highUs, int periodUs) {
    final running = _waves[pin];
    if (running != null &&
        highUs > 0 &&
        running.periodNs == periodUs * nsPerUs) {
      running.highNs = highUs * nsPerUs;
      return;
    }
    _stopWave(pin);
    if (periodUs <= 0 || highUs <= 0) {
      _pin(pin)?.setDrive(Drive.low);
      return;
    }
    if (_pin(pin) == null) return;
    _output[pin] = true;
    _wave(pin, periodUs * nsPerUs, highUs * nsPerUs);
  }

  // ---------------------------------------------------------- interrupts

  @override
  void attachInterrupt(int pin, InterruptMode mode, void Function() handler) {
    final p = _pin(pin);
    if (p == null) return;
    _isr[pin] = (mode, handler);
    _last[pin] = p.level;
    p.onInput = (level) {
      final before = _last[pin];
      _last[pin] = level;
      final isr = _isr[pin];
      if (isr == null || level == null || before == level) return;
      final fire = switch (isr.$1) {
        InterruptMode.change => true,
        InterruptMode.rising || InterruptMode.high => level,
        InterruptMode.falling || InterruptMode.low => !level,
      };
      if (fire) isr.$2();
    };
  }

  @override
  void detachInterrupt(int pin) {
    _isr.remove(pin);
    wiring.pins[pin]?.onInput = null;
  }

  // ---------------------------------------------------------------- buses

  @override
  int i2cWrite(int address, List<int> bytes, {bool stop = true}) {
    final bus = wiring.i2c;
    if (!bus.start(address, read: false)) {
      bus.stop();
      return 2;
    }
    for (final b in bytes) {
      if (!bus.write(b)) {
        bus.stop();
        return 3;
      }
    }
    if (stop) bus.stop();
    return 0;
  }

  @override
  List<int> i2cRead(int address, int count, {bool stop = true}) {
    final bus = wiring.i2c;
    if (!bus.start(address, read: true)) {
      bus.stop();
      return const [];
    }
    final out = [for (var i = 0; i < count; i++) bus.read(ack: i < count - 1)];
    if (stop) bus.stop();
    return out;
  }

  @override
  int spiTransfer(int byte) => wiring.spi.transfer(byte, clocking: spiClocking);

  /// How the sketch's SPI settings clock each byte: 1 MHz, mode 0 and the
  /// highest bit first until it asks for others.
  SpiClocking spiClocking = SpiClocking.standard;

  @override
  void spiSettings(int clockHz, {required bool msbFirst, required int mode}) =>
      spiClocking = SpiClocking(
        bitNs: clockHz <= 0 ? 1000 : (1e9 / clockHz).round(),
        cpol: mode & 2 != 0,
        cpha: mode & 1 != 0,
        msbFirst: msbFirst,
      );

  @override
  int eepromRead(int address) =>
      address >= 0 && address < eeprom.length ? eeprom[address] : 0xff;

  @override
  void eepromWrite(int address, int value) {
    if (address >= 0 && address < eeprom.length) eeprom[address] = value & 0xff;
  }

  // ----------------------------------------------- parts by their pin

  Iterable<T> _partsOn<T>(int pin) sync* {
    final p = wiring.pins[pin];
    if (p == null) return;
    for (final t in wiring.terminalsOf(p.net)) {
      if (t.part is T) yield t.part as T;
    }
  }

  /// The interpreter's NeoPixel model sends whole frames: the strip on the
  /// pin takes them as its decoder would.
  @override
  void ledStripWrite(int pin, List<int> bytes) {
    onLedFrame?.call(pin, List.unmodifiable(bytes));
    for (final s in _partsOn<LedStripModel>(pin)) {
      s.receive(bytes);
    }
  }

  /// The DHT library's read, answered by the DHT22 on the pin.
  @override
  List<int>? dhtRead(int pin) {
    for (final d in _partsOn<Dht22Model>(pin)) {
      if (d.powered) {
        d.reads++;
        return d.frame;
      }
    }
    return null;
  }

  // ------------------------------------------------------ sleep, restart

  /// Whether the circuit wires the ESP8266's D0 (GPIO 16) to RST, which its
  /// timer needs to wake it from deep sleep.
  late final bool esp8266WakeWired = wiring.circuit.nets.any((n) {
    var d0 = false, rst = false;
    for (final ref in n.pins) {
      if (!ref.isBoard) continue;
      if (ref.pin.toUpperCase() == 'RST') rst = true;
      if (_spec.resolve(ref.pin)?.gpio == 16) d0 = true;
    }
    return d0 && rst;
  });

  @override
  void deepSleep(SleepWake wake) => onSleep?.call(wake);

  @override
  void restart() => onRestart?.call();
}

/// A pin toggling on the clock, and its next edge.
class _Wave {
  _Wave(this.periodNs, this.highNs);

  final int periodNs;

  /// The high time from the next rise on: a new pulse width keeps the
  /// wave's beat, as the Servo library's timer does.
  int highNs;
  SimEvent? event;
}
