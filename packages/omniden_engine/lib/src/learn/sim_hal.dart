import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart' show FakeNetwork;
import 'package:omniden_sim/omniden_sim.dart';

/// The interpreter's board hardware, answered by a simulated circuit with
/// no chip: the pins drive and read the circuit's nets, analogRead reads a
/// net's voltage, Wire and SPI talk to the parts on the buses, and time is
/// the simulator's, so buttons, bounce and parts move as they do for the
/// compiled program. analogWrite() and tone() toggle the pin on the
/// simulator's clock at the board's PWM rate or the tone's frequency, so a
/// duty or frequency check reads them as it reads the chip's own timers.
/// The lessons run it for code a learner edited on a device with no
/// compiler. The Servo library's pulse train runs on the same clock.
class SimHal implements BoardHal {
  SimHal(this.sim, this.eeprom);

  final Simulation sim;
  final List<int> eeprom;
  final serial = StringBuffer();
  final rx = <int>[];
  final _output = <int, bool>{};
  final _isr = <int, (InterruptMode, void Function())>{};
  final _last = <int, bool?>{};
  final _waves = <int, _Wave>{};

  @override
  final SimNetwork network = FakeNetwork();

  BoardPin? _pin(int pin) => sim.wiring.pins[pin];

  @override
  int get micros => sim.timeNs ~/ nsPerUs;

  @override
  void advance(int us) => sim.runUntilNs(sim.timeNs + us * nsPerUs);

  @override
  void pinMode(int pin, PinMode mode) {
    _stopWave(pin);
    final p = _pin(pin);
    if (p == null) return;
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
    if (_output[pin] == true) {
      p.setDrive(high ? Drive.high : Drive.low);
    } else {
      // Writing an input turns its pull-up on or off, as on AVR.
      p.setDrive(high ? Drive.pullUp : Drive.floating);
    }
  }

  @override
  bool digitalRead(int pin) => _pin(pin)?.level ?? false;

  @override
  int analogRead(int pin, int bits) {
    final volts = _pin(pin)?.volts ?? 0;
    final top = (1 << bits) - 1;
    return (volts * (1 << bits) / sim.board.family.volts).floor().clamp(0, top);
  }

  @override
  void analogWrite(int pin, int duty, int range) {
    _output[pin] = true;
    _stopWave(pin);
    if (!_hasPwm(pin)) {
      // The core can only write a level on a pin with no timer behind it:
      // low below half, high from half up.
      _pin(pin)?.setDrive(duty * 2 >= range ? Drive.high : Drive.low);
      return;
    }
    if (duty <= 0 || duty >= range) {
      _pin(pin)?.setDrive(duty <= 0 ? Drive.low : Drive.high);
      return;
    }
    final period = nsPerSecond ~/ pwmHz(pin);
    _wave(pin, period, period * duty ~/ range);
  }

  /// The Uno and Nano pins with a timer behind them.
  static const _avrPwmPins = {3, 5, 6, 9, 10, 11};

  bool get _isAvr => sim.board.family.id == avr5v.id;

  /// Whether [pin] has PWM: six timer pins on the Uno and Nano, every GPIO
  /// on the ESP32 and the Pico, and GPIO 0 to 15 on the ESP8266.
  bool _hasPwm(int pin) => switch (sim.board.family.id) {
    'avr-5v' => _avrPwmPins.contains(pin),
    'esp8266-3v3' => pin >= 0 && pin <= 15,
    _ => true,
  };

  /// The PWM rate of [pin]: 980 Hz on the Uno's pins 5 and 6, which run
  /// from timer 0, and 490 Hz on its others. The ESP32, ESP8266 and Pico
  /// cores default to 1 kHz on every pin.
  int pwmHz(int pin) => !_isAvr
      ? 1000
      : pin == 5 || pin == 6
      ? 980
      : 490;

  /// Drives [pin] high for [highNs] of every [periodNs], from now until
  /// [untilNs] when given.
  void _wave(int pin, int periodNs, int highNs, {int? untilNs}) {
    final w = _Wave(periodNs, highNs);
    _waves[pin] = w;
    void rise() {
      if (!identical(_waves[pin], w)) return;
      if (untilNs != null && sim.timeNs >= untilNs) {
        _waves.remove(pin);
        _pin(pin)?.setDrive(Drive.low);
        return;
      }
      _pin(pin)?.setDrive(Drive.high);
      final high = w.highNs;
      w.event = sim.clock.after(high, () {
        if (!identical(_waves[pin], w)) return;
        _pin(pin)?.setDrive(Drive.low);
        w.event = sim.clock.after(w.periodNs - high, rise);
      });
    }

    rise();
  }

  void _stopWave(int pin) {
    final w = _waves.remove(pin);
    if (w != null) sim.clock.cancel(w.event);
  }

  @override
  void serialBegin(int port, int baud) {}

  @override
  void serialWrite(int port, int byte) {
    if (port == 0) serial.writeCharCode(byte & 0xff);
  }

  @override
  int serialAvailable(int port) => port == 0 ? rx.length : 0;

  @override
  int serialRead(int port) => port == 0 && rx.isNotEmpty ? rx.removeAt(0) : -1;

  @override
  int serialPeek(int port) => port == 0 && rx.isNotEmpty ? rx.first : -1;

  @override
  void tone(int pin, int frequency, int durationMs) {
    _output[pin] = true;
    _stopWave(pin);
    if (frequency <= 0) return;
    final period = nsPerSecond ~/ frequency;
    _wave(
      pin,
      period,
      period ~/ 2,
      untilNs: durationMs > 0 ? sim.timeNs + durationMs * nsPerMs : null,
    );
  }

  @override
  void noTone(int pin) {
    _stopWave(pin);
    _pin(pin)?.setDrive(Drive.low);
  }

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
    _pin(pin)?.onInput = null;
  }

  @override
  int i2cWrite(int address, List<int> bytes, {bool stop = true}) {
    final bus = sim.wiring.i2c;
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
    final bus = sim.wiring.i2c;
    if (!bus.start(address, read: true)) {
      bus.stop();
      return const [];
    }
    final out = [for (var i = 0; i < count; i++) bus.read(ack: i < count - 1)];
    if (stop) bus.stop();
    return out;
  }

  @override
  int spiTransfer(int byte) => sim.wiring.spi.transfer(byte);

  @override
  int eepromRead(int address) =>
      address >= 0 && address < eeprom.length ? eeprom[address] : 0xff;

  @override
  void eepromWrite(int address, int value) {
    if (address >= 0 && address < eeprom.length) eeprom[address] = value & 0xff;
  }

  /// The Servo library's pulses, on the simulator's clock, so a servo on
  /// the pin turns and a duty check reads the pulse width, as it does for
  /// the compiled library's timer.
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
    _output[pin] = true;
    _wave(pin, periodUs * nsPerUs, highUs * nsPerUs);
  }

  @override
  void ledStripWrite(int pin, List<int> bytes) {}

  @override
  List<int>? dhtRead(int pin) => null;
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
