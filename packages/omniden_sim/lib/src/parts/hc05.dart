/// The HC-05 Bluetooth serial module, with a simulated phone at the other
/// end of its radio link.
library;

import '../bus/pin_uart.dart';
import '../electrical/network.dart';
import 'part.dart';

/// An HC-05 on its usual breakout board: a 3.3 V regulator, so VCC takes
/// 3.6 to 6 V, and 3.3 V logic on TXD and RXD.
///
/// In data mode, the default, it talks at [baud] (9600 until changed) and
/// passes bytes between its pins and the phone once the phone connects:
/// what the board sends on RXD reaches the phone, and what the phone sends
/// comes out on TXD. STATE is high while the phone is connected.
///
/// In AT mode (`mode: at`, as when the key button is held at power-on, or
/// EN wired high) it talks at 38400 baud and answers AT commands instead,
/// each ending in CR LF.
class Hc05Model extends PartModel {
  Hc05Model(super.spec, super.kind);

  late final Driver txd;
  late final Driver stateDriver;
  late final Driver rxdPull;
  late final PinUartTx _tx;
  late final PinUartRx _rx;

  bool _connected = false;
  bool _atMode = false;
  bool _wasPowered = false;
  late int _dataBaud = (prop('baud') as num).toInt();
  late String _name = prop('name') as String;
  int _role = 0;
  final StringBuffer _line = StringBuffer();

  /// What the phone received, oldest first.
  final StringBuffer received = StringBuffer();

  /// What the phone sent, for the app.
  final StringBuffer sent = StringBuffer();

  static const atBaud = 38400;
  static const logicVolts = 3.3;

  @override
  void addElements() {
    // About 25 mA while it waits to pair, 5 V over 200 Ohm.
    element(Resistor(id, net('vcc'), net('gnd'), 200));
    txd = driver('txd');
    stateDriver = driver('state');
    // RXD has a weak pull-up to the module's 3.3 V.
    rxdPull = driver('rxd');
  }

  @override
  void start() {
    _tx = PinUartTx(ctx.clock, _driveTx, baud: _dataBaud);
    _rx = PinUartRx(ctx.clock, net('rxd'), _fromBoard, baud: _dataBaud);
    for (final n in [net('vcc'), net('gnd')]) {
      n.group?.onSolved((_) => _watch());
    }
    _watch();
  }

  void _driveTx(bool high) {
    if (powered) txd.set(high ? logicVolts : 0, 50);
  }

  void _watch() {
    final p = powered;
    if (p != _wasPowered) {
      _wasPowered = p;
      if (p) {
        _atMode = prop('mode') == 'at' || net('en').level == true;
        txd.set(logicVolts, 50);
        stateDriver.set(0, 50);
        rxdPull.set(logicVolts, 100000, strong: false);
        _setBaud();
      } else {
        txd.release();
        rxdPull.release();
        _setConnected(false);
      }
      changed();
    }
  }

  void _setBaud() {
    final b = _atMode ? atBaud : _dataBaud;
    _tx.baud = b;
    _rx.baud = b;
  }

  void _setConnected(bool on) {
    if (on == _connected) return;
    _connected = on;
    if (on && powered) {
      stateDriver.set(logicVolts, 50);
    } else {
      stateDriver.set(0, 50);
    }
    changed();
  }

  void _fromBoard(int byte) {
    if (!powered) return;
    if (_atMode) {
      _atByte(byte);
      return;
    }
    if (!_connected) return;
    received.writeCharCode(byte);
    changed();
  }

  /// Sends [text] from the phone. A phone that sends is connected, so this
  /// connects it first.
  void phoneSend(String text) {
    if (!powered || _atMode) return;
    _setConnected(true);
    sent.write(text);
    for (final c in text.codeUnits) {
      _tx.write(c & 0xff);
    }
    changed();
  }

  void _atByte(int byte) {
    _line.writeCharCode(byte);
    final text = _line.toString();
    if (!text.endsWith('\r\n')) {
      if (text.length > 64) _line.clear();
      return;
    }
    _line.clear();
    final command = text.substring(0, text.length - 2).trim();
    if (command.isEmpty) return;
    for (final line in atAnswer(command)) {
      for (final c in '$line\r\n'.codeUnits) {
        _tx.write(c);
      }
    }
    changed();
  }

  /// The lines the module answers [command] with, as its firmware does.
  List<String> atAnswer(String command) {
    final c = command.toUpperCase();
    if (c == 'AT') return ['OK'];
    if (!c.startsWith('AT+')) return ['ERROR:(0)'];
    final body = command.substring(3);
    final eq = body.indexOf('=');
    final key = (eq < 0 ? body : body.substring(0, eq)).toUpperCase();
    final value = eq < 0 ? null : body.substring(eq + 1);
    switch (key) {
      case 'NAME?':
        return ['+NAME:$_name', 'OK'];
      case 'NAME' when value != null && value.isNotEmpty:
        _name = value;
        return ['OK'];
      case 'UART?':
        return ['+UART:$_dataBaud,0,0', 'OK'];
      case 'UART' when value != null:
        final rate = int.tryParse(value.split(',').first);
        if (rate == null || !_rates.contains(rate)) return ['ERROR:(1C)'];
        _dataBaud = rate;
        return ['OK'];
      case 'PSWD?':
        return ['+PSWD:${prop('pin')}', 'OK'];
      case 'VERSION?':
        return ['+VERSION:2.0-20100601', 'OK'];
      case 'ROLE?':
        return ['+ROLE:$_role', 'OK'];
      case 'ROLE' when value == '0' || value == '1':
        _role = int.parse(value!);
        return ['OK'];
      case 'ADDR?':
        return ['+ADDR:98d3:31:${_address()}', 'OK'];
      case 'RESET':
        // It starts again; with the key let go that is data mode.
        _atMode = false;
        _setBaud();
        return ['OK'];
    }
    return ['ERROR:(0)'];
  }

  String _address() {
    final h = id.codeUnits.fold(0x5a3c, (a, c) => (a * 31 + c) & 0xffffff);
    return h.toRadixString(16).padLeft(6, '0');
  }

  static const _rates = [
    4800,
    9600,
    19200,
    38400,
    57600,
    115200,
    230400,
    460800,
    921600,
    1382400,
  ];

  bool get connected => _connected;
  bool get atMode => _atMode;
  int get baud => _atMode ? atBaud : _dataBaud;

  @override
  void control(String name, Object? value) {
    switch (name) {
      case 'connected':
        _setConnected(value == true && powered && !_atMode);
      case 'send' when value is String:
        phoneSend(value);
      default:
        super.control(name, value);
    }
  }

  @override
  Map<String, Object?> get controlValues => {'connected': _connected};

  @override
  Map<String, Object?> get state => {
    'connected': _connected,
    'mode': _atMode ? 'at' : 'data',
    'baud': baud,
    'name': _name,
    'received': received.toString(),
    'sent': sent.toString(),
    'powered': powered,
  };
}
