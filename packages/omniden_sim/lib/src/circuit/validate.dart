/// Checks a circuit against the boards and part kinds, with plain errors.
library;

import '../bench/document.dart';
import '../bench/from_circuit.dart';
import '../boards/boards.dart';
import '../parts/catalog.dart';
import 'circuit.dart';

/// A circuit read from text and checked.
class CircuitLoad {
  CircuitLoad(this.circuit, this.issues);

  final Circuit? circuit;
  final List<CircuitIssue> issues;

  List<CircuitIssue> get errors => [
    for (final i in issues)
      if (i.isError) i,
  ];
  bool get ok => circuit != null && errors.isEmpty;

  /// The circuit, or a [CircuitFormatException] listing the errors.
  Circuit get orThrow {
    if (!ok) throw CircuitFormatException(errors);
    return circuit!;
  }
}

/// Reads [text] (JSON or YAML) and validates it. A workbench file's nets
/// are worked out from its seats and wires.
CircuitLoad loadCircuit(String text) {
  final issues = <CircuitIssue>[];
  var c = readCircuit(text, issues);
  if (c != null) c = _withBenchNets(c, issues);
  if (c != null) issues.addAll(validateCircuit(c));
  return CircuitLoad(c, issues);
}

/// Reads decoded JSON and validates it.
CircuitLoad loadCircuitJson(Object? json) {
  final issues = <CircuitIssue>[];
  var c = circuitFromJson(json, issues);
  if (c != null) c = _withBenchNets(c, issues);
  if (c != null) issues.addAll(validateCircuit(c));
  return CircuitLoad(c, issues);
}

/// For a workbench file, the circuit with the nets its drawing makes. A
/// file whose own nets join something else is warned about: the drawing
/// is what the simulator runs.
Circuit _withBenchNets(Circuit c, List<CircuitIssue> issues) {
  if (!c.isBench ||
      boardById(c.board) == null ||
      issues.any((i) => i.isError) ||
      c.parts.any((p) => partKindById[p.kind] == null)) {
    return c;
  }
  final before = issues.length;
  final doc = benchFromCircuit(c, issues: issues);
  if (issues.skip(before).any((i) => i.isError)) return c;
  final derived = doc.toCircuit();
  if (c.nets.isNotEmpty) {
    Set<Set<String>>? listed;
    try {
      listed = connectivityOf(c);
    } on Object {
      listed = null;
    }
    if (listed == null || !_sameGroups(listed, connectivityOf(derived))) {
      issues.add(
        const CircuitIssue(
          IssueLevel.warning,
          'nets',
          'The nets listed are not what the wires and seats join, so the '
              'wiring is used.',
        ),
      );
    }
  }
  return derived;
}

bool _sameGroups(Set<Set<String>> a, Set<Set<String>> b) {
  String key(Set<String> g) => (g.toList()..sort()).join(',');
  return {for (final g in a) key(g)}.length == a.length &&
      {for (final g in a) key(g)}.containsAll({for (final g in b) key(g)}) &&
      a.length == b.length;
}

final _idPattern = RegExp(r'^[a-z][a-z0-9_]*$');

const _columns = {'mini': 17, 'half': 30, 'full': 63, 'none': 0};

/// Everything wrong with [c] that reading it did not already catch.
List<CircuitIssue> validateCircuit(Circuit c) {
  final out = <CircuitIssue>[];
  void err(String path, String m) =>
      out.add(CircuitIssue(IssueLevel.error, path, m));
  void warn(String path, String m) =>
      out.add(CircuitIssue(IssueLevel.warning, path, m));

  final board = boardById(c.board);
  if (board == null) {
    err(
      'board',
      'Unknown board "${c.board}". Boards: ${boards.keys.join(', ')}.',
    );
  }

  final ids = <String>{};
  for (var i = 0; i < c.parts.length; i++) {
    final p = c.parts[i];
    final path = 'parts[$i]';
    if (p.id == 'board') {
      err(
        '$path.id',
        '"board" names the board itself. Give the part another id.',
      );
    } else if (!_idPattern.hasMatch(p.id)) {
      err(
        '$path.id',
        'The id "${p.id}" must start with a lowercase letter and use only lowercase letters, digits and _.',
      );
    }
    if (!ids.add(p.id)) err('$path.id', 'Two parts are called "${p.id}".');
    final kind = partKindById[p.kind];
    if (kind == null) {
      err(
        '$path.kind',
        'Unknown kind "${p.kind}". Kinds: ${partKindById.keys.join(', ')}.',
      );
      continue;
    }
    for (final def in kind.props) {
      if (def.required && !p.props.containsKey(def.name)) {
        err(
          '$path.props.${def.name}',
          '${kind.name} "${p.id}" needs ${def.name}${def.unit == null ? '' : ' (${def.unit})'}.',
        );
      }
    }
    for (final MapEntry(:key, :value) in p.props.entries) {
      final def = kind.prop(key);
      if (def == null) {
        final names = kind.props.map((d) => d.name).join(', ');
        warn(
          '$path.props.$key',
          '${kind.name} has no property "$key"${names.isEmpty ? '' : ' (it has $names)'}. It is ignored.',
        );
        continue;
      }
      final why = def.check(value);
      if (why != null) err('$path.props.$key', '$key $why, not "$value".');
    }
    final hole = p.place?.hole;
    final columns = _columns[c.layout?.breadboard ?? 'half']!;
    if (hole != null) {
      final col = int.parse(hole.substring(1));
      if (columns == 0) {
        warn(
          '$path.place.hole',
          'The layout has no breadboard, so the hole is ignored.',
        );
      } else if (col > columns) {
        err(
          '$path.place.hole',
          'A ${c.layout?.breadboard ?? 'half'} breadboard has columns 1 to $columns, not $col.',
        );
      }
    }
  }

  final seen = <PinRef, String>{};
  for (var i = 0; i < c.nets.length; i++) {
    final net = c.nets[i];
    final path = 'nets[$i]';
    if (net.pins.length < 2) {
      warn(
        path,
        'A net joins two or more pins; this one has ${net.pins.length}.',
      );
    }
    for (var j = 0; j < net.pins.length; j++) {
      final ref = net.pins[j];
      final at = '$path[$j]';
      if (ref.isBoard) {
        if (board == null) continue;
        final r = board.resolve(ref.pin);
        if (r == null) {
          err(at, '${board.name} has no pin "${ref.pin}".');
        } else if (r.unmodelled != null) {
          warn(
            at,
            '${board.name} pin ${ref.pin} is not simulated; this connection does nothing.',
          );
        }
      } else {
        final part = c.part(ref.owner);
        if (part == null) {
          err(at, 'No part is called "${ref.owner}".');
          continue;
        }
        final kind = partKindById[part.kind];
        if (kind == null) continue;
        final def = kind.pin(ref.pin);
        if (def == null) {
          err(
            at,
            '${kind.name} has no pin "${ref.pin}". Its pins: ${kind.pins.map((p) => p.name).join(', ')}.',
          );
          continue;
        }
        final key = PinRef(ref.owner, def.name);
        final before = seen[key];
        if (before != null && before != path) {
          warn(at, '$key is in $before too, so the two nets are one.');
        }
        seen[key] = path;
      }
    }
  }

  for (var i = 0; i < c.parts.length; i++) {
    final p = c.parts[i];
    final kind = partKindById[p.kind];
    if (kind == null) continue;
    final open = [
      for (final d in kind.pins)
        if (!seen.containsKey(PinRef(p.id, d.name)) && !d.optional) d.name,
    ];
    if (open.isNotEmpty && open.length < kind.pins.length) {
      warn(
        'parts[$i]',
        '${p.id}: ${open.join(', ')} ${open.length == 1 ? 'is' : 'are'} not connected.',
      );
    } else if (open.length == kind.pins.length && kind.pins.isNotEmpty) {
      warn('parts[$i]', '${p.id} is not connected to anything.');
    }
  }
  return out;
}
