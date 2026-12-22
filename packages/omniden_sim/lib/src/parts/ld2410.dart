/// The HLK-LD2410 24 GHz presence radar: an OUT pin that is high while it
/// senses anyone, and a UART that reports the moving and the still target
/// ten times a second and takes configuration commands.
///
/// The frames are the ones in Hi-Link's LD2410 serial protocol (V1.02):
/// data frames between F4 F3 F2 F1 and F8 F7 F6 F5, commands and their
/// acknowledgements between FD FC FB FA and 04 03 02 01, all lengths and
/// values little-endian.
library;

import '../bus/pin_uart.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

class Ld2410Model extends PartModel {
  Ld2410Model(super.spec, super.kind);

  late final Driver outPin;
  late final Driver txPin;
  late final PinUartTx _tx;
  late final PinUartRx _rx;
  SimEvent? _report;
  SimEvent? _hold;
  bool _wasPowered = false;
  bool _outHigh = false;

  bool person = false;
  bool walking = true;
  late double distanceCm = number('distance');

  bool _config = false;
  bool engineering = false;
  final List<int> _in = [];

  /// Data frames sent, and commands answered.
  int frames = 0;
  int commands = 0;

  /// The radar's settings: the farthest gate for moving and still targets,
  /// the time OUT stays high after the last target, and the sensitivity of
  /// each of the nine 75 cm gates.
  int maxMovingGate = 8, maxStillGate = 8;
  late int idleSeconds = number('hold_s').round();
  final List<int> movingSensitivity = [50, 50, 40, 30, 20, 15, 15, 15, 15];
  final List<int> stillSensitivity = [0, 0, 40, 40, 30, 30, 20, 20, 20];

  static const logicVolts = 3.3;
  static const reportNs = 100 * nsPerMs;

  @override
  void addElements() {
    // About 80 mA from 5 V.
    element(Resistor(id, net('vcc'), net('gnd'), 62));
    outPin = driver('out');
    txPin = driver('tx');
  }

  @override
  void start() {
    final baud = (prop('baud') as num).toInt();
    _tx = PinUartTx(ctx.clock, (high) {
      if (powered) txPin.set(high ? logicVolts : 0, 50);
    }, baud: baud);
    _rx = PinUartRx(ctx.clock, net('rx'), _byte, baud: baud);
    for (final n in [net('vcc'), net('gnd')]) {
      n.group?.onSolved((_) => _power());
    }
    _power();
  }

  void _power() {
    final p = powered;
    if (p == _wasPowered) return;
    _wasPowered = p;
    ctx.clock.cancel(_report);
    if (!p) {
      outPin.release();
      txPin.release();
      return;
    }
    txPin.set(logicVolts, 50);
    _setOut(false);
    _config = false;
    _report = ctx.clock.after(reportNs, _tick);
    _sense();
  }

  void _setOut(bool high) {
    _outHigh = high;
    outPin.set(high ? logicVolts : 0, 100);
    changed();
  }

  /// OUT follows the target, and stays high [idleSeconds] after it goes.
  void _sense() {
    if (!powered) return;
    if (person) {
      ctx.clock.cancel(_hold);
      _hold = null;
      if (!_outHigh) _setOut(true);
    } else if (_outHigh && _hold == null) {
      _hold = ctx.clock.after(idleSeconds * nsPerSecond, () {
        _hold = null;
        if (!person) _setOut(false);
      });
    }
  }

  int get _gate => (distanceCm / 75).floor().clamp(0, 8);

  /// The target state byte: 0 none, 1 moving, 2 still, 3 both.
  int get targetState => !person ? 0 : (walking ? 3 : 2);

  int get movingEnergy => person && walking ? (90 - _gate * 6) : 0;
  int get stillEnergy => person ? (walking ? 30 : 60 - _gate * 4) : 0;

  List<int> dataFrame() {
    final d = person ? distanceCm.round() : 0;
    final md = person && walking ? d : 0;
    final body = <int>[
      engineering ? 0x01 : 0x02,
      0xAA,
      targetState,
      md & 0xFF, md >> 8, movingEnergy, //
      d & 0xFF, d >> 8, stillEnergy,
      d & 0xFF, d >> 8,
      if (engineering) ...[
        maxMovingGate,
        maxStillGate,
        for (var g = 0; g < 9; g++)
          person && walking && g == _gate ? movingEnergy : 2,
        for (var g = 0; g < 9; g++) person && g == _gate ? stillEnergy : 1,
        0x00,
        0x00,
      ],
      0x55,
      0x00,
    ];
    return [
      0xF4, 0xF3, 0xF2, 0xF1, body.length & 0xFF, body.length >> 8, //
      ...body,
      0xF8, 0xF7, 0xF6, 0xF5,
    ];
  }

  void _tick() {
    if (!powered) return;
    _report = ctx.clock.after(reportNs, _tick);
    // In configuration mode it answers commands and reports nothing.
    if (_config) return;
    frames++;
    for (final b in dataFrame()) {
      _tx.write(b);
    }
  }

  void _byte(int b) {
    if (!powered) return;
    _in.add(b);
    // Find a command frame: its header, then its length.
    while (_in.isNotEmpty && _in.first != 0xFD) {
      _in.removeAt(0);
    }
    if (_in.length < 6) return;
    if (_in[1] != 0xFC || _in[2] != 0xFB || _in[3] != 0xFA) {
      _in.removeAt(0);
      return;
    }
    final len = _in[4] | (_in[5] << 8);
    if (len > 64) {
      _in.clear();
      return;
    }
    if (_in.length < len + 10) return;
    final frame = _in.sublist(0, len + 10);
    _in.removeRange(0, len + 10);
    final tail = frame.sublist(len + 6);
    if (tail[0] != 0x04 ||
        tail[1] != 0x03 ||
        tail[2] != 0x02 ||
        tail[3] != 0x01) {
      return;
    }
    // Answers come a millisecond after the command.
    final reply = answer(frame.sublist(6, 6 + len));
    if (reply == null) return;
    ctx.clock.after(nsPerMs, () {
      for (final b in reply) {
        _tx.write(b);
      }
    });
  }

  /// The acknowledgement frame for a command's [body], or null when the
  /// radar says nothing.
  List<int>? answer(List<int> body) {
    if (body.length < 2) return null;
    final cmd = body[0];
    List<int> ack(List<int> data, {bool ok = true}) {
      final b = [cmd, 0x01, ok ? 0x00 : 0x01, 0x00, ...data];
      return [
        0xFD, 0xFC, 0xFB, 0xFA, b.length & 0xFF, b.length >> 8, ...b, //
        0x04, 0x03, 0x02, 0x01,
      ];
    }

    commands++;
    changed();
    if (cmd == 0xFF) {
      _config = true;
      return ack([0x01, 0x00, 0x40, 0x00]);
    }
    if (!_config) return ack(const [], ok: false);
    switch (cmd) {
      case 0xFE:
        _config = false;
        return ack(const []);
      case 0xA0:
        // Firmware V1.02.22062416.
        return ack([0x00, 0x01, 0x02, 0x01, 0x16, 0x24, 0x06, 0x22]);
      case 0x61:
        return ack([
          0xAA, 8, maxMovingGate, maxStillGate, //
          ...movingSensitivity,
          ...stillSensitivity,
          idleSeconds & 0xFF, idleSeconds >> 8,
        ]);
      case 0x62:
        engineering = true;
        return ack(const []);
      case 0x63:
        engineering = false;
        return ack(const []);
      case 0x60 when body.length >= 20:
        maxMovingGate = body[4];
        maxStillGate = body[10];
        idleSeconds = body[16] | (body[17] << 8);
        return ack(const []);
      case 0x64 when body.length >= 20:
        final gate = body[4];
        if (gate < 9) {
          movingSensitivity[gate] = body[10];
          stillSensitivity[gate] = body[16];
        }
        return ack(const []);
      case 0xA2:
        return ack(const []);
      case 0xA3:
        _config = false;
        return ack(const []);
    }
    return ack(const [], ok: false);
  }

  @override
  void control(String name, Object? value) {
    switch (name) {
      case 'person':
        person = value == true;
        _sense();
      case 'walking':
        walking = value == true;
      case 'distance':
        distanceCm = numberOf(value, distanceCm).clamp(0, 600).toDouble();
      default:
        return super.control(name, value);
    }
    changed();
  }

  @override
  Map<String, Object?> get controlValues => {
    'person': person,
    'walking': walking,
    'distance': distanceCm,
  };

  @override
  Map<String, Object?> get state => {
    'person': person,
    'walking': walking,
    'distance_cm': distanceCm,
    'out': _outHigh,
    'config_mode': _config,
    'engineering': engineering,
    'frames': frames,
    'rx_errors': _rx.framingErrors,
    'powered': powered,
  };
}
