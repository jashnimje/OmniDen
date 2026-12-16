/// A circuit's wiring as steps in plain words, one wire run each, in the
/// order the circuit lists its nets: "pin 9 -> 220 Ohm resistor -> LED long
/// leg", then "LED short leg -> GND". Each step names the part and board
/// pins it joins, so a drawing can light that run while the learner wires
/// it.
library;

import 'package:omniden_sim/omniden_sim.dart';

/// One step of the wiring.
class WireStep {
  const WireStep(this.line, this.pins);

  /// The run in plain words.
  final String line;

  /// Every pin the run joins, as the circuit names them: `board.D9`,
  /// `r1.a`.
  final List<String> pins;

  Map<String, Object?> toJson() => {'line': line, 'pins': pins};
}

/// Two-legged parts a run of wire passes straight through, because either
/// leg does the same job.
const _throughKinds = {'resistor', 'button', 'light_sensor', 'motor'};

/// The steps that wire [circuit].
List<WireStep> wireSteps(Circuit circuit) {
  final nets = circuit.nets;
  final netOf = <String, int>{};
  for (final (i, n) in nets.indexed) {
    for (final p in n.pins) {
      netOf['$p'] = i;
    }
  }
  final done = <int>{};
  final steps = <WireStep>[];
  for (final (start, net) in nets.indexed) {
    if (done.contains(start) || net.pins.isEmpty) continue;
    // A run starts at a signal pin of the board, at the supply when only
    // pass-through parts hang on it ("5V -> 330 Ohm resistor -> ..."), or
    // else at a part, so it ends at the supply: "LED short leg -> GND".
    final board = net.pins.where((p) => p.isBoard).toList();
    final parts = net.pins.where((p) => !p.isBoard).toList();
    if (board.length == 1 &&
        !_isSignal(board.single.pin) &&
        parts.length > 1 &&
        !parts.any((p) => _isThrough(circuit, p))) {
      // Several legs on one supply: "Red LED short leg, Green LED short leg
      // -> GND".
      done.add(start);
      steps.add(
        WireStep(
          '${parts.map((p) => _word(circuit, p)).join(', ')} -> '
          '${boardPinWords(board.single.pin)}',
          [for (final p in net.pins) '$p'],
        ),
      );
      continue;
    }
    final first =
        board.where((p) => _isSignal(p.pin)).firstOrNull ??
        (board.isNotEmpty && parts.every((p) => _isThrough(circuit, p))
            ? board.first
            : null) ??
        parts.firstOrNull ??
        net.pins.first;
    final words = <String>[_word(circuit, first)];
    final pins = <String>[];
    var at = start;
    var entry = first;
    var branched = false;
    var endsOnSignal = false;
    while (true) {
      done.add(at);
      final here = nets[at].pins;
      pins.addAll([
        for (final p in here)
          if (!pins.contains('$p')) '$p',
      ]);
      final others = [
        for (final p in here)
          if ('$p' != '$entry') p,
      ];
      if (others.isEmpty) break;
      if (others.length > 1) {
        words.add(others.map((p) => _word(circuit, p)).join(' and '));
        branched = true;
        break;
      }
      final next = others.single;
      final part = next.isBoard ? null : circuit.part(next.owner);
      final kind = part == null ? null : partKindById[part.kind];
      final through =
          part != null &&
          kind != null &&
          kind.pins.length == 2 &&
          _throughKinds.contains(kind.id);
      if (!through) {
        words.add(_word(circuit, next));
        endsOnSignal = next.isBoard && _isSignal(next.pin);
        break;
      }
      final otherLeg = kind.pins.firstWhere((d) => !d.matches(next.pin));
      final legRef = _refFor(net: nets, owner: part.id, def: otherLeg);
      final onward = legRef == null ? null : netOf[legRef];
      words.add(_partName(part, kind));
      if (onward == null || done.contains(onward)) break;
      at = onward;
      entry = PinRef.tryParse(legRef!)!;
    }
    // A supply with nothing past its one part reads from the part:
    // "4.7 kOhm resistor -> GND". A run that started at a part and walked
    // to a signal pin reads from the pin: "pin 9 -> ... -> LED long leg".
    final fromSupply = first.isBoard && !_isSignal(first.pin);
    final ordered =
        (fromSupply && words.length == 2 && !branched) ||
            (!first.isBoard && endsOnSignal)
        ? words.reversed.toList()
        : words;
    steps.add(WireStep(ordered.join(' -> '), pins));
  }
  return steps;
}

/// How the circuit names a part's leg [def]: the pin name it was written
/// with, which can be an alias such as `+`.
String? _refFor({
  required List<NetSpec> net,
  required String owner,
  required PinDef def,
}) {
  for (final n in net) {
    for (final p in n.pins) {
      if (p.owner == owner && def.matches(p.pin)) return '$p';
    }
  }
  return null;
}

/// Whether [p] is a leg of a part a run passes straight through.
bool _isThrough(Circuit circuit, PinRef p) {
  if (p.isBoard) return false;
  final part = circuit.part(p.owner);
  final kind = part == null ? null : partKindById[part.kind];
  return kind != null &&
      kind.pins.length == 2 &&
      _throughKinds.contains(kind.id);
}

bool _isSignal(String pin) => RegExp(r'^(D|A|GP|GPIO)\d+$').hasMatch(pin);

/// A board pin as a learner reads it on the board: "pin 9", "pin A0",
/// "GND".
String boardPinWords(String pin) {
  final d = RegExp(r'^D(\d+)$').firstMatch(pin);
  if (d != null) return 'pin ${d.group(1)}';
  if (RegExp(r'^(A|GP|GPIO)\d+$').hasMatch(pin)) return 'pin $pin';
  return pin;
}

String _partName(PartSpec part, PartKind kind) {
  final label = part.label;
  if (kind.id == 'resistor') {
    if (label != null) {
      return label.toLowerCase().contains('resistor')
          ? label
          : '$label resistor';
    }
    final ohms = part.props['ohms'];
    return ohms is num ? '${_ohms(ohms)} resistor' : 'resistor';
  }
  if (label == null) return kind.name;
  if ((kind.id == 'led' || kind.id == 'rgb_led') &&
      !label.toLowerCase().contains('led')) {
    return '$label ${kind.name}';
  }
  return label;
}

String _ohms(num v) => v >= 1000
    ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)} kOhm'
    : '${v.round()} Ohm';

/// The words for one end of a wire.
String _word(Circuit circuit, PinRef p) {
  if (p.isBoard) return boardPinWords(p.pin);
  final part = circuit.part(p.owner);
  final kind = part == null ? null : partKindById[part.kind];
  if (part == null || kind == null) return '$p';
  final name = _partName(part, kind);
  final def = kind.pin(p.pin);
  if (def == null) return '$name ${p.pin}';
  if (kind.pins.length == 2 && _throughKinds.contains(kind.id)) return name;
  final leg = switch ((kind.id, def.name)) {
    ('led', 'anode') => 'long leg',
    ('led', 'cathode') => 'short leg',
    ('diode', 'anode') => 'plain end',
    ('diode', 'cathode') => 'banded end',
    ('buzzer', 'pos') => '+ leg',
    ('buzzer', 'neg') => '- leg',
    ('knob', 'a') => 'left leg',
    ('knob', 'wiper') => 'middle leg',
    ('knob', 'b') => 'right leg',
    ('rgb_led', 'common') => 'long leg',
    ('rgb_led', final c) => '${_colour(c)} leg',
    (_, final n) => n.toUpperCase(),
  };
  return '$name $leg';
}

String _colour(String pin) => switch (pin) {
  'r' => 'red',
  'g' => 'green',
  'b' => 'blue',
  _ => pin,
};
