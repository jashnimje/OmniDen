/// A circuit drawn for one board, moved to another: each board pin a net
/// names goes to the pin the same wire takes on the new board.
library;

import '../boards/boards.dart';
import 'circuit.dart';

/// [c] on [board], with each GPIO the nets name moved by [gpios] (from the
/// old board's number to the new one's) and each supply kept by its name.
/// Null when a net names a pin [gpios] does not move, the new board has
/// no header pin for a moved one, or the circuit is a workbench drawing
/// (its wires sit on the drawn board's header).
Circuit? retargetCircuit(Circuit c, String board, Map<int, int> gpios) {
  final from = boardById(c.board);
  final to = boardById(board);
  if (from == null || to == null || c.isBench) return null;
  String? label(int gpio) =>
      to.header.where((p) => p.gpio == gpio).firstOrNull?.label;
  final nets = <NetSpec>[];
  for (final n in c.nets) {
    final pins = <PinRef>[];
    for (final p in n.pins) {
      if (!p.isBoard) {
        pins.add(p);
        continue;
      }
      final ref = from.resolve(p.pin);
      if (ref == null) return null;
      if (ref.gpio case final g?) {
        final moved = gpios[g];
        final name = moved == null ? null : label(moved);
        if (name == null) return null;
        pins.add(PinRef('board', name));
      } else if (ref.rail != null) {
        pins.add(p);
      } else {
        return null;
      }
    }
    nets.add(NetSpec(pins, name: n.name, color: n.color));
  }
  return Circuit(
    board: board,
    title: c.title,
    parts: c.parts,
    nets: nets,
    network: c.network,
  );
}
