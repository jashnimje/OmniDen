/// The circuit a lesson or sample declares: a board, parts, the nets that
/// join their pins, and optional hints for drawing the breadboard.
///
/// The format is specified in `FORMAT.md` at the package root. This file
/// reads it from JSON or YAML into plain objects; `validate.dart` checks it.
library;

import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'network_spec.dart';

export 'network_spec.dart';

/// The format version this code reads and writes.
const int circuitFormatVersion = 1;

/// A pin as a circuit names it: `board.D9` or `led1.anode`.
class PinRef {
  const PinRef(this.owner, this.pin);

  /// Splits `owner.pin`. The pin part may itself hold dots ("board.3.3V").
  static PinRef? tryParse(String text) {
    final t = text.trim();
    final dot = t.indexOf('.');
    if (dot <= 0 || dot == t.length - 1) return null;
    return PinRef(t.substring(0, dot), t.substring(dot + 1));
  }

  /// `board`, or a part id.
  final String owner;
  final String pin;

  bool get isBoard => owner == 'board';

  @override
  String toString() => '$owner.$pin';

  @override
  bool operator ==(Object other) =>
      other is PinRef &&
      other.owner == owner &&
      other.pin.toLowerCase() == pin.toLowerCase();

  @override
  int get hashCode => Object.hash(owner, pin.toLowerCase());
}

/// Where a part sits on the breadboard, as a hint for the drawing.
class Placement {
  const Placement({this.hole, this.orient = 'right', this.span});

  /// The hole the part's first pin goes in: a row letter and a column,
  /// `e12`. Rows a to j are the terminal strips, w and x the top power
  /// rails, y and z the bottom ones.
  final String? hole;

  /// Which way the rest of the pins run from the first: right, down, left
  /// or up.
  final String orient;

  /// How many holes the part spans from its first pin to its last, for
  /// parts with bendable legs such as resistors.
  final int? span;

  Map<String, Object?> toJson() => {
    if (hole != null) 'hole': hole,
    'orient': orient,
    if (span != null) 'span': span,
  };
}

/// How a workbench item is drawn and whether it takes part: hidden
/// (drawn faint), locked (no move or rewire), disabled (joins nothing and
/// is left out of the nets and the simulation), and the group it moves,
/// hides, locks and turns off with. Written into a part, a wire or the
/// board's layout as `hidden`, `locked`, `disabled` and `group`, and only
/// when set.
class Layering {
  const Layering({
    this.hidden = false,
    this.locked = false,
    this.disabled = false,
    this.group,
  });

  static const none = Layering();

  final bool hidden;
  final bool locked;
  final bool disabled;
  final String? group;

  bool get isNone => !hidden && !locked && !disabled && group == null;

  Layering copyWith({
    bool? hidden,
    bool? locked,
    bool? disabled,
    String? group,
    bool clearGroup = false,
  }) => Layering(
    hidden: hidden ?? this.hidden,
    locked: locked ?? this.locked,
    disabled: disabled ?? this.disabled,
    group: clearGroup ? null : group ?? this.group,
  );

  Map<String, Object?> toJson() => {
    if (hidden) 'hidden': true,
    if (locked) 'locked': true,
    if (disabled) 'disabled': true,
    'group': ?group,
  };

  /// The keys [toJson] writes, read back from [raw]; anything else is
  /// left to the caller.
  factory Layering.read(Map<Object?, Object?> raw) => Layering(
    hidden: raw['hidden'] == true,
    locked: raw['locked'] == true,
    disabled: raw['disabled'] == true,
    group: raw['group'] is String ? raw['group'] as String : null,
  );

  static const keys = {'hidden', 'locked', 'disabled', 'group'};

  @override
  bool operator ==(Object other) =>
      other is Layering &&
      other.hidden == hidden &&
      other.locked == locked &&
      other.disabled == disabled &&
      other.group == group;

  @override
  int get hashCode => Object.hash(hidden, locked, disabled, group);
}

/// Problems with the [Layering] keys of the map at [path].
void _checkLayering(Map raw, String path, List<CircuitIssue> issues) {
  for (final k in const ['hidden', 'locked', 'disabled']) {
    if (raw[k] != null && raw[k] is! bool) {
      issues.add(
        CircuitIssue(IssueLevel.error, '$path.$k', '$k is true or false.'),
      );
    }
  }
  if (raw['group'] != null && raw['group'] is! String) {
    issues.add(
      CircuitIssue(IssueLevel.error, '$path.group', 'group is a name.'),
    );
  }
}

class PartSpec {
  PartSpec({
    required this.id,
    required this.kind,
    Map<String, Object?>? props,
    this.label,
    this.place,
    this.seat,
    this.at,
    this.rot,
    this.flip,
    this.span,
    this.layering = Layering.none,
  }) : props = props ?? {};

  /// Hidden, locked, disabled and its group, on the workbench.
  final Layering layering;

  final String id;
  final String kind;
  final Map<String, Object?> props;
  final String? label;
  final Placement? place;

  /// The workbench's seat: the hole each pin is in, `{anode: e14}`.
  final Map<String, String>? seat;

  /// The workbench's place for a part off the breadboard: where its first
  /// pin is, in 0.1 inch steps.
  final (int, int)? at;

  /// The workbench's turn, 0, 90, 180 or 270 degrees clockwise, and
  /// whether the pin order is mirrored.
  final int? rot;
  final bool? flip;

  /// How many holes a two-pin part placed off the breadboard reaches
  /// across, when it is not its kind's default.
  final int? span;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    if (label != null) 'label': label,
    if (props.isNotEmpty) 'props': props,
    if (place != null) 'place': place!.toJson(),
    if (seat != null) 'seat': seat,
    if (at case (final x, final y)) 'at': {'x': x, 'y': y},
    if (rot != null && rot != 0) 'rot': rot,
    if (flip == true) 'flip': true,
    'span': ?span,
    ...layering.toJson(),
  };
}

/// One wire on the workbench: two ends, the bends between them and a
/// colour. An end is a part pin (`led1.anode`), a board pin (`board.D9`)
/// or a breadboard hole (`e12`).
class WireSpec {
  WireSpec({
    required this.id,
    required this.from,
    required this.to,
    List<(int, int)>? bends,
    this.color,
    this.label,
    this.layering = Layering.none,
  }) : bends = bends ?? [];

  /// What the learner calls the wire, when they named it.
  final String? label;

  /// Hidden, locked, disabled and its group, on the workbench.
  final Layering layering;

  final String id;
  final String from;
  final String to;

  /// The corners between the ends, in 0.1 inch steps.
  final List<(int, int)> bends;
  final String? color;

  Map<String, Object?> toJson() => {
    'id': id,
    'from': from,
    'to': to,
    if (bends.isNotEmpty)
      'bends': [
        for (final (x, y) in bends) [x, y],
      ],
    if (color != null) 'color': color,
    'label': ?label,
    ...layering.toJson(),
  };
}

class NetSpec {
  NetSpec(this.pins, {this.name, this.color});

  final List<PinRef> pins;
  final String? name;

  /// A wire colour hint for the drawing.
  final String? color;

  Map<String, Object?> toJson() => {
    if (name != null) 'name': name,
    'pins': [for (final p in pins) '$p'],
    if (color != null) 'color': color,
  };
}

/// How a breadboard's rails run: `split` in the middle, as most full
/// 830-hole boards are, or `continuous` from end to end, as half boards
/// are and some full boards are.
const railKinds = {'split', 'continuous'};

/// Drawing hints for the whole circuit.
class Layout {
  const Layout({
    this.breadboard = 'half',
    this.board = 'left',
    this.boardAt,
    this.rails,
    this.boardLayering = Layering.none,
    this.breadboardLayering = Layering.none,
  });

  /// Whether the board and the breadboard are hidden or locked on the
  /// workbench.
  final Layering boardLayering;
  final Layering breadboardLayering;

  /// none, mini, half or full.
  final String breadboard;

  /// `split` or `continuous`, for a full breadboard; null for the default
  /// (split on a full board).
  final String? rails;

  /// Where the board sits beside the breadboard: left, top or right.
  final String board;

  /// The workbench's place for the board's top left corner, in 0.1 inch
  /// steps.
  final (int, int)? boardAt;

  Map<String, Object?> toJson() => {
    'breadboard': breadboard,
    'rails': ?rails,
    'board': board,
    if (boardAt case (final x, final y)) 'board_at': {'x': x, 'y': y},
    if (!boardLayering.isNone) 'board_layer': boardLayering.toJson(),
    if (!breadboardLayering.isNone)
      'breadboard_layer': breadboardLayering.toJson(),
  };
}

class Circuit {
  Circuit({
    required this.board,
    List<PartSpec>? parts,
    List<NetSpec>? nets,
    this.title,
    this.layout,
    this.format = circuitFormatVersion,
    this.wires,
    this.network,
  }) : parts = parts ?? [],
       nets = nets ?? [];

  final int format;
  final String board;
  final String? title;
  final List<PartSpec> parts;
  final List<NetSpec> nets;
  final Layout? layout;

  /// The workbench's wires, or null for a circuit that gives only its nets.
  final List<WireSpec>? wires;

  /// The simulated network a board on the interpreter sees, or null.
  final NetworkSpec? network;

  /// Whether the file is a workbench document: it has wires, seats or
  /// places. Its nets are then worked out from the drawing.
  bool get isBench =>
      wires != null ||
      layout?.boardAt != null ||
      parts.any((p) => p.seat != null || p.at != null);

  PartSpec? part(String id) => parts.where((p) => p.id == id).firstOrNull;

  /// The circuit as it runs: without the parts and wires turned off on the
  /// workbench, a wire on a part turned off, or a turned-off part's pins
  /// in a net. The same circuit when nothing is off.
  Circuit get live {
    final off = {
      for (final p in parts)
        if (p.layering.disabled) p.id,
    };
    final wiresOff = wires?.any((w) => w.layering.disabled) ?? false;
    if (off.isEmpty && !wiresOff) return this;
    bool onOff(String end) => off.contains(PinRef.tryParse(end)?.owner ?? '');
    return Circuit(
      board: board,
      title: title,
      layout: layout,
      format: format,
      network: network,
      parts: [
        for (final p in parts)
          if (!off.contains(p.id)) p,
      ],
      nets: [
        for (final n in nets)
          if (n.pins.where((p) => !off.contains(p.owner)).toList()
              case final pins when pins.length > 1)
            NetSpec(pins, name: n.name, color: n.color),
      ],
      wires: wires == null
          ? null
          : [
              for (final w in wires!)
                if (!w.layering.disabled && !onOff(w.from) && !onOff(w.to)) w,
            ],
    );
  }

  Map<String, Object?> toJson() => {
    'format': format,
    if (title != null) 'title': title,
    'board': board,
    'parts': [for (final p in parts) p.toJson()],
    'nets': [for (final n in nets) n.toJson()],
    if (layout != null) 'layout': layout!.toJson(),
    if (wires != null) 'wires': [for (final w in wires!) w.toJson()],
    if (network != null) 'network': network!.toJson(),
  };

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toJson());
}

enum IssueLevel { error, warning }

/// One thing wrong with a circuit file, with where it is.
class CircuitIssue {
  const CircuitIssue(this.level, this.path, this.message);

  final IssueLevel level;

  /// Where in the file: `parts[2].props.ohms`, `nets[0][1]`.
  final String path;
  final String message;

  bool get isError => level == IssueLevel.error;

  @override
  String toString() => '${level.name}: $path: $message';
}

class CircuitFormatException implements Exception {
  CircuitFormatException(this.issues);

  final List<CircuitIssue> issues;

  @override
  String toString() =>
      'The circuit has problems:\n${issues.map((i) => '  $i').join('\n')}';
}

/// Turns YAML nodes into plain maps, lists and scalars.
Object? _plain(Object? node) {
  if (node is YamlMap) {
    return {for (final e in node.entries) '${e.key}': _plain(e.value)};
  }
  if (node is YamlList) return [for (final v in node) _plain(v)];
  if (node is Map) {
    return {for (final e in node.entries) '${e.key}': _plain(e.value)};
  }
  if (node is List) return [for (final v in node) _plain(v)];
  return node;
}

/// Reads a circuit from JSON or YAML text (YAML is a superset of JSON).
/// Shape problems go into [issues]; the circuit returned is as much as
/// could be read, or null when the text is not a circuit at all.
Circuit? readCircuit(String text, List<CircuitIssue> issues) {
  Object? doc;
  try {
    doc = _plain(loadYaml(text));
  } on YamlException catch (e) {
    issues.add(
      CircuitIssue(
        IssueLevel.error,
        '',
        'Not valid JSON or YAML: ${e.message}',
      ),
    );
    return null;
  }
  return circuitFromJson(doc, issues);
}

/// Reads a circuit from decoded JSON (maps, lists and scalars).
Circuit? circuitFromJson(Object? doc, List<CircuitIssue> issues) {
  void err(String path, String m) =>
      issues.add(CircuitIssue(IssueLevel.error, path, m));
  if (doc is! Map) {
    err('', 'A circuit is a map with format, board, parts and nets.');
    return null;
  }
  const known = {
    'format',
    'title',
    'board',
    'parts',
    'nets',
    'layout',
    'wires',
    'network',
  };
  for (final k in doc.keys) {
    if (!known.contains(k)) {
      issues.add(
        CircuitIssue(IssueLevel.warning, '$k', 'Unknown key "$k" is ignored.'),
      );
    }
  }
  final format = doc['format'];
  if (format == null) {
    err('format', 'Missing "format". Use format: $circuitFormatVersion.');
  } else if (format is! int || format != circuitFormatVersion) {
    err(
      'format',
      'This simulator reads format $circuitFormatVersion, not "$format".',
    );
  }
  final board = doc['board'];
  if (board is! String || board.isEmpty) {
    err('board', 'Missing "board": a board id such as uno or esp32.');
  }
  final title = doc['title'];
  if (title != null && title is! String) err('title', 'The title is text.');

  final parts = <PartSpec>[];
  final rawParts = doc['parts'] ?? const [];
  if (rawParts is! List) {
    err('parts', '"parts" is a list.');
  } else {
    for (var i = 0; i < rawParts.length; i++) {
      final p = _readPart(rawParts[i], 'parts[$i]', issues);
      if (p != null) parts.add(p);
    }
  }

  final nets = <NetSpec>[];
  final rawNets = doc['nets'] ?? const [];
  if (rawNets is! List) {
    err('nets', '"nets" is a list.');
  } else {
    for (var i = 0; i < rawNets.length; i++) {
      final n = _readNet(rawNets[i], 'nets[$i]', issues);
      if (n != null) nets.add(n);
    }
  }

  Layout? layout;
  final rawLayout = doc['layout'];
  if (rawLayout != null) {
    if (rawLayout is! Map) {
      err('layout', '"layout" is a map.');
    } else {
      final bb = rawLayout['breadboard'] ?? 'half';
      final at = rawLayout['board'] ?? 'left';
      if (!const ['none', 'mini', 'half', 'full'].contains(bb)) {
        err(
          'layout.breadboard',
          'breadboard is none, mini, half or full, not "$bb".',
        );
      }
      if (!const ['left', 'top', 'right'].contains(at)) {
        err('layout.board', 'board is left, top or right, not "$at".');
      }
      final rails = rawLayout['rails'];
      if (rails != null && !railKinds.contains(rails)) {
        err('layout.rails', 'rails is split or continuous, not "$rails".');
      }
      final rawAt = rawLayout['board_at'];
      final boardAt = rawAt == null ? null : _readPoint(rawAt);
      if (rawAt != null && boardAt == null) {
        err('layout.board_at', 'board_at is {x, y} in whole 0.1 inch steps.');
      }
      Layering layering(String key) {
        final raw = rawLayout[key];
        if (raw == null) return Layering.none;
        if (raw is! Map) {
          err('layout.$key', '$key is a map of hidden and locked.');
          return Layering.none;
        }
        _checkLayering(raw, 'layout.$key', issues);
        return Layering.read(raw);
      }

      layout = Layout(
        breadboard: '$bb',
        board: '$at',
        boardAt: boardAt,
        rails: rails is String && railKinds.contains(rails) ? rails : null,
        boardLayering: layering('board_layer'),
        breadboardLayering: layering('breadboard_layer'),
      );
    }
  }

  List<WireSpec>? wires;
  final rawWires = doc['wires'];
  if (rawWires != null) {
    if (rawWires is! List) {
      err('wires', '"wires" is a list.');
    } else {
      wires = [];
      for (var i = 0; i < rawWires.length; i++) {
        final w = _readWire(rawWires[i], 'wires[$i]', issues);
        if (w != null) wires.add(w);
      }
    }
  }

  if (board is! String) return null;
  return Circuit(
    board: board,
    title: title is String ? title : null,
    parts: parts,
    nets: nets,
    layout: layout,
    format: format is int ? format : circuitFormatVersion,
    wires: wires,
    network: readNetworkSpec(doc['network'], issues),
  );
}

/// `{x, y}` or `[x, y]` in whole steps.
(int, int)? _readPoint(Object? raw) {
  if (raw is Map && raw['x'] is int && raw['y'] is int) {
    return (raw['x'] as int, raw['y'] as int);
  }
  if (raw is List && raw.length == 2 && raw[0] is int && raw[1] is int) {
    return (raw[0] as int, raw[1] as int);
  }
  return null;
}

WireSpec? _readWire(Object? raw, String path, List<CircuitIssue> issues) {
  void err(String p, String m) =>
      issues.add(CircuitIssue(IssueLevel.error, p, m));
  if (raw is! Map) {
    err(path, 'A wire is a map with id, from and to.');
    return null;
  }
  const known = {
    'id',
    'from',
    'to',
    'bends',
    'color',
    'label',
    ...Layering.keys,
  };
  for (final k in raw.keys) {
    if (!known.contains(k)) {
      issues.add(
        CircuitIssue(
          IssueLevel.warning,
          '$path.$k',
          'Unknown key "$k" is ignored.',
        ),
      );
    }
  }
  final id = raw['id'];
  final from = raw['from'];
  final to = raw['to'];
  if (id is! String || id.isEmpty) {
    err('$path.id', 'Each wire needs an id, such as w1.');
    return null;
  }
  if (from is! String || to is! String) {
    err(
      path,
      'A wire goes from a pin or hole to another: from: board.D9, to: e12.',
    );
    return null;
  }
  final bends = <(int, int)>[];
  final rawBends = raw['bends'];
  if (rawBends != null) {
    if (rawBends is! List) {
      err('$path.bends', 'bends is a list of [x, y] points.');
    } else {
      for (var i = 0; i < rawBends.length; i++) {
        final p = _readPoint(rawBends[i]);
        if (p == null) {
          err('$path.bends[$i]', 'A bend is [x, y] in whole 0.1 inch steps.');
        } else {
          bends.add(p);
        }
      }
    }
  }
  final color = raw['color'];
  if (color != null && color is! String) {
    err('$path.color', 'color is a colour name, such as red.');
  }
  _checkLayering(raw, path, issues);
  final label = raw['label'];
  return WireSpec(
    id: id,
    from: from,
    to: to,
    bends: bends,
    color: color is String ? color : null,
    label: label is String ? label : null,
    layering: Layering.read(raw),
  );
}

PartSpec? _readPart(Object? raw, String path, List<CircuitIssue> issues) {
  void err(String p, String m) =>
      issues.add(CircuitIssue(IssueLevel.error, p, m));
  if (raw is! Map) {
    err(path, 'A part is a map with id and kind.');
    return null;
  }
  const known = {
    'id',
    'kind',
    'props',
    'label',
    'place',
    'seat',
    'at',
    'rot',
    'flip',
    'span',
    ...Layering.keys,
  };
  for (final k in raw.keys) {
    if (!known.contains(k)) {
      issues.add(
        CircuitIssue(
          IssueLevel.warning,
          '$path.$k',
          'Unknown key "$k" is ignored.',
        ),
      );
    }
  }
  final id = raw['id'];
  final kind = raw['kind'];
  if (id is! String || id.isEmpty) {
    err('$path.id', 'Each part needs an id.');
    return null;
  }
  if (kind is! String || kind.isEmpty) {
    err('$path.kind', 'Part "$id" needs a kind, such as led or resistor.');
    return null;
  }
  final props = raw['props'];
  if (props != null && props is! Map) {
    err('$path.props', 'props is a map of names to values.');
  }
  final label = raw['label'];
  Placement? place;
  final rawPlace = raw['place'];
  if (rawPlace != null) {
    if (rawPlace is! Map) {
      err('$path.place', 'place is a map with hole and orient.');
    } else {
      final hole = rawPlace['hole'];
      final orient = rawPlace['orient'] ?? 'right';
      final span = rawPlace['span'];
      if (hole != null && (hole is! String || !_holePattern.hasMatch(hole))) {
        err(
          '$path.place.hole',
          'A hole is a row letter (a to j, or w to z for the power rails) and a column, such as e12, not "$hole".',
        );
      }
      if (!const ['right', 'down', 'left', 'up'].contains(orient)) {
        err(
          '$path.place.orient',
          'orient is right, down, left or up, not "$orient".',
        );
      }
      if (span != null && (span is! int || span < 1)) {
        err('$path.place.span', 'span is a whole number of holes, 1 or more.');
      }
      place = Placement(
        hole: hole is String ? hole.toLowerCase() : null,
        orient: '$orient',
        span: span is int ? span : null,
      );
    }
  }
  Map<String, String>? seat;
  final rawSeat = raw['seat'];
  if (rawSeat != null) {
    if (rawSeat is! Map || rawSeat.values.any((v) => v is! String)) {
      err('$path.seat', 'seat names a hole for each pin: {anode: e14}.');
    } else {
      seat = {
        for (final e in rawSeat.entries)
          '${e.key}': (e.value as String).toLowerCase(),
      };
    }
  }
  final rawAt = raw['at'];
  final at = rawAt == null ? null : _readPoint(rawAt);
  if (rawAt != null && at == null) {
    err('$path.at', 'at is {x, y} in whole 0.1 inch steps.');
  }
  final rot = raw['rot'];
  if (rot != null && !const [0, 90, 180, 270].contains(rot)) {
    err('$path.rot', 'rot is 0, 90, 180 or 270, not "$rot".');
  }
  final flip = raw['flip'];
  if (flip != null && flip is! bool) {
    err('$path.flip', 'flip is true or false.');
  }
  final span = raw['span'];
  if (span != null && (span is! int || span < 1)) {
    err('$path.span', 'span is a whole number of holes, 1 or more.');
  }
  if (seat != null && at != null) {
    err(path, 'A part has a seat in holes or a place off the board, not both.');
  }
  _checkLayering(raw, path, issues);
  return PartSpec(
    id: id,
    kind: kind,
    props: props is Map
        ? {for (final e in props.entries) '${e.key}': e.value}
        : {},
    label: label is String ? label : null,
    place: place,
    seat: seat,
    at: at,
    rot: rot is int ? rot : null,
    flip: flip is bool ? flip : null,
    span: span is int ? span : null,
    layering: Layering.read(raw),
  );
}

final _holePattern = RegExp(r'^[a-jw-zA-JW-Z][1-9][0-9]?$');

NetSpec? _readNet(Object? raw, String path, List<CircuitIssue> issues) {
  void err(String p, String m) =>
      issues.add(CircuitIssue(IssueLevel.error, p, m));
  List? pins;
  String? name, color;
  var pinsPath = path;
  if (raw is List) {
    pins = raw;
  } else if (raw is Map) {
    final p = raw['pins'];
    if (p is! List) {
      err('$path.pins', 'A net lists its pins.');
      return null;
    }
    pins = p;
    pinsPath = '$path.pins';
    if (raw['name'] is String) name = raw['name'] as String;
    if (raw['color'] is String) color = raw['color'] as String;
  } else {
    err(path, 'A net is a list of pins, or a map with pins.');
    return null;
  }
  final refs = <PinRef>[];
  for (var i = 0; i < pins.length; i++) {
    final v = pins[i];
    final ref = v is String ? PinRef.tryParse(v) : null;
    if (ref == null) {
      err(
        '$pinsPath[$i]',
        'A pin is written part.pin or board.pin, such as led1.anode or board.D9, not "$v".',
      );
      continue;
    }
    refs.add(ref);
  }
  return NetSpec(refs, name: name, color: color);
}
