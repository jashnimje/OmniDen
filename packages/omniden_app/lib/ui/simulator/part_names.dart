import 'package:omniden_sim/omniden_sim.dart';

/// What a person calls a part: its own [label] when it has one, else its
/// kind and its number ("LED 1", "Push button 2", "Knob 1"), never the
/// engine's id ("led1", "btn1"). The simulator's problems use the same.
String partName(String id, {String? kind, String? label}) =>
    partDisplayName(id, kind: kind, label: label);

/// A part pin or board pin as a person says it: "LED 1 anode", "board pin D9".
/// [doc] names the parts; without it the id stands.
String pinRefName(PinRef p, {BenchDoc? doc, Circuit? circuit}) {
  if (p.isBoard) return 'board pin ${p.pin}';
  final bench = doc?.part(p.owner);
  final spec = circuit?.part(p.owner);
  final name = partName(
    p.owner,
    kind: bench?.kind ?? spec?.kind,
    label: bench?.label ?? spec?.label,
  );
  return '$name ${p.pin}';
}

/// Where a wire on the bench starts or ends, as a person says it:
/// "LED 1 anode", "board pin D9", "hole e12".
String endName(WireEnd e, BenchDoc? doc) => switch (e) {
  PinEnd(:final part, :final pin) => pinRefName(PinRef(part, pin), doc: doc),
  BoardEnd(:final pin) => 'board pin $pin',
  HoleEnd(:final hole) => 'hole $hole',
};

/// A net as a person says it: its board pin or supply ("D9", "GND"), the
/// name the circuit gives it, else the first part pin on it ("LED 1
/// anode"), never an id such as "r1.b".
String netName(Net net, Circuit circuit) {
  if (!net.name.contains('.')) return net.name;
  for (final t in net.terminals) {
    if (t.startsWith('board.')) return t.substring(6);
  }
  // A resistor's end says less than the LED or sensor pin beside it.
  final pins = [for (final t in net.terminals) ?PinRef.tryParse(t)]
    ..sort((a, b) => _passive(a, circuit) - _passive(b, circuit));
  return pins.isEmpty ? 'this wire' : pinRefName(pins.first, circuit: circuit);
}

int _passive(PinRef p, Circuit circuit) =>
    const {'resistor', 'diode'}.contains(circuit.part(p.owner)?.kind) ? 1 : 0;
