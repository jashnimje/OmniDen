/// The 74HC595: an 8-bit shift register with a latch on its outputs.
library;

import '../bus/spi.dart';
import '../core/problems.dart';
import '../electrical/network.dart';
import 'part.dart';

/// A 74HC595. Each rising edge on SRCLK shifts SER in at Q0's end, moving
/// every bit one place toward Q7, and Q7' gives out the bit falling off the
/// end. A rising edge on RCLK copies the eight bits to Q0 to Q7 at once.
/// OE high lets the outputs float, and SRCLR low clears the shift stages.
///
/// The bits arrive from pin edges (`shiftOut()` toggles SRCLK itself), or
/// as whole bytes from the SPI bus when SER is on the board's MOSI and
/// SRCLK on its SCK, since the chip model's SPI hardware moves bytes, not
/// edges. A byte goes in most significant bit first, so after it Q7 holds
/// its top bit, as `SPI.transfer` with MSBFIRST gives on the real chip.
///
/// The outputs drive from VCC behind the 74HC family's output resistance.
/// The datasheet limits each output to 35 mA and VCC or GND to 70 mA.
class ShiftRegisterModel extends PartModel implements SpiListener {
  ShiftRegisterModel(super.spec, super.kind);

  static const outputs = ['q0', 'q1', 'q2', 'q3', 'q4', 'q5', 'q6', 'q7'];

  /// About 0.4 V drop at 6 mA on a 4.5 V supply: 50 Ohm.
  static const outputOhms = 50.0;
  static const maxOutputMilliamps = 35.0;
  static const maxSupplyMilliamps = 70.0;

  late final List<Driver> _q;
  late final Driver _q7s;
  int shift = 0;
  int latch = 0;
  bool _clkWas = false;
  bool _latchWas = false;
  final Set<String> _flagged = {};

  /// True once the wiring joined it to the board's SPI bus.
  bool onSpi = false;

  @override
  void addElements() {
    // The chip's own quiescent draw is microamps: 1 MOhm stands for it.
    element(Resistor(id, net('vcc'), net('gnd'), 1e6));
    _q = [for (final o in outputs) driver(o)];
    _q7s = driver('q7s');
  }

  @override
  void start() {
    _clkWas = net('srclk').level == true;
    _latchWas = net('rclk').level == true;
    net('srclk').listen(_onClock);
    net('rclk').listen(_onLatch);
    net('srclr').listen((n) {
      if (n.level == false) _shiftTo(0);
    });
    net('oe').listen((_) => _drive());
    for (final n in [net('vcc'), net('gnd')]) {
      n.group?.onSolved((_) => _drive());
    }
    for (final o in outputs) {
      net(o).group?.onSolved((_) => _checkCurrent());
    }
    _drive();
    for (final pin in ['oe', 'srclr']) {
      if (net(pin).terminals.length > 1) continue;
      raise(
        Problem(
          code: 'floating_chip_input',
          severity: Severity.warning,
          message:
              '$displayName\'s ${pin.toUpperCase()} pin is not wired. Tie ${pin == 'oe' ? 'OE to GND' : 'SRCLR to VCC'}.',
          physics: 'A chip input with nothing on it floats and picks up noise, so the chip can switch its outputs off or clear itself at random.',
          lesson: 'pull-ups',
          where: ['$id.$pin'],
        ),
      );
    }
  }

  bool get _cleared => net('srclr').level == false;

  void _shiftTo(int value) {
    shift = value & 0xff;
    if (powered) _q7s.set(shift & 0x80 != 0 ? supplyVolts : 0, outputOhms);
    changed();
  }

  void _onClock(Net n) {
    final level = n.level == true;
    final rose = level && !_clkWas;
    _clkWas = level;
    if (!rose || !powered || _cleared) return;
    final bit = net('ser').level == true ? 1 : 0;
    _shiftTo((shift << 1) | bit);
  }

  void _onLatch(Net n) {
    final level = n.level == true;
    final rose = level && !_latchWas;
    _latchWas = level;
    if (!rose || !powered) return;
    latch = shift;
    _drive();
    changed();
  }

  void _drive() {
    if (!powered) {
      for (final d in [..._q, _q7s]) {
        d.release();
      }
      return;
    }
    final v = supplyVolts;
    final enabled = net('oe').level != true;
    ctx.network.batch(() {
      for (var i = 0; i < 8; i++) {
        if (!enabled) {
          _q[i].release();
        } else {
          _q[i].set((latch >> i) & 1 == 1 ? v : 0, outputOhms);
        }
      }
      _q7s.set(shift & 0x80 != 0 ? v : 0, outputOhms);
    });
  }

  /// The current out of (positive) or into each output, in amps.
  List<double> get outputAmps => [for (final d in _q) d.current];

  void _checkCurrent() {
    for (var i = 0; i < 8; i++) {
      final ma = _q[i].current.abs() * 1000;
      if (ma > maxOutputMilliamps && _flagged.add(outputs[i])) {
        raise(
          Problem(
            code: 'chip_overcurrent',
            severity: Severity.danger,
            message:
                '$displayName\'s ${outputs[i].toUpperCase()} carries ${formatMilliamps(_q[i].current)}. Each output takes at most 35 mA.',
            physics: 'An output is a small transistor inside the chip; past its rating it overheats and the output dies.',
            lesson: 'pin-current',
            where: ['$id.${outputs[i]}'],
            time: ctx.clock.now,
          ),
        );
      }
    }
    final sourced = _q.fold(0.0, (a, d) => a + (d.current > 0 ? d.current : 0));
    final sunk = _q.fold(0.0, (a, d) => a + (d.current < 0 ? -d.current : 0));
    final worst = sourced > sunk ? sourced : sunk;
    if (worst * 1000 > maxSupplyMilliamps && _flagged.add('supply')) {
      raise(
        Problem(
          code: 'chip_supply_overcurrent',
          severity: Severity.danger,
          message:
              '$displayName\'s outputs together draw ${formatMilliamps(worst)} through its ${sourced > sunk ? 'VCC' : 'GND'} pin. It takes at most 70 mA.',
          physics: 'All eight outputs share the chip\'s one VCC and one GND pin, so their currents add up there; use bigger resistors so the total stays under the limit.',
          lesson: 'pin-current',
          where: [id],
          time: ctx.clock.now,
        ),
      );
    }
  }

  @override
  bool get spiSelected => false;

  @override
  int spiTransfer(int mosi) {
    final out = shift;
    if (powered && !_cleared) {
      shift = mosi & 0xff;
      _q7s.set(shift & 0x80 != 0 ? supplyVolts : 0, outputOhms);
      changed();
    }
    return out;
  }

  /// The latched outputs, Q7 first, as `10101010`.
  String get pattern => latch.toRadixString(2).padLeft(8, '0');

  @override
  Map<String, Object?> get state => {
    'shift': shift,
    'latch': latch,
    'pattern': pattern,
    'outputs': [
      for (var i = 0; i < 8; i++)
        net('oe').level != true && powered && (latch >> i) & 1 == 1,
    ],
    'enabled': net('oe').level != true,
    'on_spi': onSpi,
    'powered': powered,
  };
}
