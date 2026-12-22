import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// The simulator's board hardware for a sketch run outside a
/// [Simulation]'s own chip, with what it prints kept here: for tests that
/// drive a sketch and a circuit side by side. Lessons and the app run a
/// sketch with `Simulation(circuit, sketch: source)`, which uses the same
/// [SimBoardHal] behind the runner's own controls.
class SimHal extends SimBoardHal {
  SimHal(Simulation sim, List<int> eeprom) : this._(sim, eeprom, _Buffer());

  SimHal._(Simulation sim, List<int> eeprom, this._port)
    : super(
        wiring: sim.wiring,
        board: Board.byId(sim.circuit.board) ?? Board.uno,
        eeprom: eeprom,
        nvs: sim.nvs,
        network: sim.network,
        monitor: _port,
      );

  final _Buffer _port;

  /// What the sketch printed to Serial.
  StringBuffer get serial => _port.out;

  /// Queues [text] for the sketch to read from Serial.
  void send(String text) {
    for (final c in text.codeUnits) {
      _port.take?.call(c & 0xff);
    }
  }
}

class _Buffer implements MonitorPort {
  final out = StringBuffer();
  bool Function(int byte)? take;

  @override
  void send(int byte) => out.writeCharCode(byte);

  @override
  set onByte(bool Function(int byte)? take) => this.take = take;
}
