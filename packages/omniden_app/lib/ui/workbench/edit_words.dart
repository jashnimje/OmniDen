/// What an edit did, in a person's words, for the message an undo or a
/// redo shows ("Undid moving Resistor 1") and for what a wire being drawn
/// or moved would join.
library;

import 'package:omniden_sim/omniden_sim.dart';

import '../simulator/part_names.dart';

/// The edit [command] (as the engine names it) that took [before] to
/// [after]: "moving Resistor 1", "the wire from board pin D9 to hole a10".
/// For an undo, [before] is still the document before the edit was made.
String editWords(String command, BenchDoc before, BenchDoc after) {
  String name(String id, BenchDoc d) {
    final p = d.part(id) ?? before.part(id) ?? after.part(id);
    return partName(id, kind: p?.kind, label: p?.label);
  }

  final changed = [
    for (final id in {
      for (final p in [...before.parts, ...after.parts]) p.id,
    })
      if ('${before.part(id)?.toState()}' != '${after.part(id)?.toState()}') id,
  ];
  final wires = [
    for (final id in {
      for (final w in [...before.wires, ...after.wires]) w.id,
    })
      if ('${before.wire(id)?.toState()}' != '${after.wire(id)?.toState()}')
        before.wire(id) ?? after.wire(id)!,
  ];
  final parts = switch (changed.length) {
    0 => 'a part',
    1 => name(changed.single, after),
    2 => '${name(changed[0], after)} and ${name(changed[1], after)}',
    final n => '${name(changed[0], after)} and ${n - 1} more parts',
  };
  final boardMoved = '${before.boardAt}' != '${after.boardAt}';
  final wire = switch (wires) {
    [final w] =>
      'the wire from ${endName(w.from, before)} to ${endName(w.to, before)}',
    [] => 'a wire',
    final ws => '${ws.length} wires',
  };
  return switch (command) {
    'add' || 'place' => 'placing $parts',
    'move' when changed.isEmpty && boardMoved => 'moving the board',
    'move' => 'moving $parts',
    'rotate' => 'turning $parts',
    'flip' => 'flipping $parts',
    'delete' when changed.isEmpty => 'deleting $wire',
    'delete' => 'deleting $parts',
    'wire' => wire,
    'reroute' => _moved(wires, before, after) ?? 'moving $wire',
    'unwire' => 'deleting $wire',
    'bend' => 'the bends of $wire',
    'colour' || 'color' => 'the colour of $wire',
    'set' when changed.isEmpty => 'a change to the circuit',
    'set' => 'a change to $parts',
    'seat' => 'seating $parts',
    'paste' => 'pasting $parts',
    _ => 'the last change',
  };
}

/// What the end of a wire would join where it lands, as a person says it:
/// "Joins LED 1 anode and board pin D9", or that nothing is there yet.
String joinWords(WirePreview p, BenchDoc doc) {
  final names = [for (final j in p.there) pinRefName(j, doc: doc)];
  final joins = switch (names.length) {
    0 => 'Nothing is joined there yet.',
    1 => 'Joins ${names.single}.',
    2 => 'Joins ${names[0]} and ${names[1]}.',
    final n => 'Joins ${names[0]}, ${names[1]} and ${n - 2} more.',
  };
  return p.warning == null ? joins : '${p.warning} $joins';
}

/// A moved wire end in words, "moving a wire end from hole f5 to hole f9",
/// or null when the edit did more than move one end.
String? _moved(List<BenchWire> wires, BenchDoc before, BenchDoc after) {
  if (wires.length != 1) return null;
  final a = before.wire(wires.single.id), b = after.wire(wires.single.id);
  if (a == null || b == null) return null;
  final changed = [
    if (a.from != b.from) (a.from, b.from),
    if (a.to != b.to) (a.to, b.to),
  ];
  if (changed.isEmpty) return 'moving the bends of a wire';
  if (changed.length > 1) return null;
  final (from, to) = changed.single;
  return 'moving a wire end from ${endName(from, before)} to '
      '${endName(to, after)}';
}
