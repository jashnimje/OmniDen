/// Reads and writes the `diagram.json` format online microcontroller
/// simulators use: a list of parts, each with a type, an id, a place in
/// pixels and its attributes, and a list of connections, each two pins, a
/// wire colour and the steps the wire takes.
///
/// An import makes a workbench document. What the document has no field for
/// (a part with no model yet, a wire to a pin with no match, the file's own
/// keys, each part's attributes as written) is kept in [BenchDoc.diagram],
/// so an export writes it back. A part or wire the learner has not changed
/// since the import is written back exactly as it came.
///
/// The mapping of types, pins and attributes is in `diagram_json_types.dart`.
library;

import 'dart:convert';
import 'dart:math';

import 'package:yaml/yaml.dart';

import '../boards/boards.dart';
import '../circuit/circuit.dart';
import '../parts/catalog.dart';
import '../parts/part.dart';
import '../parts/placeholder.dart';
import 'diagram_json_types.dart';
import 'document.dart';
import 'from_circuit.dart';
import 'geometry.dart';
import 'si.dart';

/// One step of the workbench grid, 0.1 inch, in the format's pixels: it
/// draws at 96 pixels to the inch.
const diagramPixelsPerStep = 9.6;

/// The top-level keys the format defines.
const _formatKeys = {'version', 'author', 'editor', 'parts', 'connections'};

/// Something an import or an export could not carry over exactly, in plain
/// words, with the parts or wires it is about.
class DiagramWarning {
  const DiagramWarning(this.code, this.message, [this.items = const []]);

  /// `unknown_part`, `unmapped_pin`, `approximate_route` and so on.
  final String code;
  final String message;
  final List<String> items;

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    if (items.isNotEmpty) 'items': items,
  };

  @override
  String toString() => message;
}

/// What an import made.
class DiagramImport {
  DiagramImport(this.doc, this.warnings);

  final BenchDoc doc;
  final List<DiagramWarning> warnings;
}

/// What an export wrote.
class DiagramExport {
  DiagramExport(this.json, this.warnings);

  final Map<String, Object?> json;
  final List<DiagramWarning> warnings;

  /// The file, indented by two spaces.
  String get text => const JsonEncoder.withIndent('  ').convert(json);
}

/// Which format circuit [text] is in: `diagram` for diagram.json, `circuit`
/// for this simulator's own circuit file, or null when it is neither.
String? circuitTextFormat(String text) {
  Object? doc;
  try {
    doc = jsonDecode(text);
  } on FormatException {
    try {
      doc = loadYaml(text);
    } on YamlException {
      return null;
    }
  }
  if (doc is! Map) return null;
  if (doc.containsKey('format') || doc.containsKey('board')) return 'circuit';
  if (doc['parts'] is List &&
      (doc['connections'] is List ||
          doc.containsKey('version') ||
          (doc['parts'] as List).any((p) => p is Map && p['type'] is String))) {
    return 'diagram';
  }
  return null;
}

/// Reads diagram.json [text]. Throws [BenchError] when it is not one.
DiagramImport importDiagramText(String text, {String? title}) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException catch (e) {
    throw BenchError(
      'This is not a diagram.json file: it is not JSON (${e.message}).',
    );
  }
  return importDiagram(json, title: title);
}

/// Reads decoded diagram.json. Throws [BenchError] when it is not one.
DiagramImport importDiagram(Object? json, {String? title}) =>
    _Importer(json, title).run();

/// Writes [doc] as diagram.json. [author] fills the author field of a
/// circuit that was not imported.
DiagramExport exportDiagram(BenchDoc doc, {String? author}) =>
    _Exporter(doc, author).run();

// ---------------------------------------------------------------- shared

/// A deep copy of decoded JSON, so what is kept is never shared.
Object? _copy(Object? v) => switch (v) {
  final Map m => {for (final e in m.entries) '${e.key}': _copy(e.value)},
  final List l => [for (final x in l) _copy(x)],
  _ => v,
};

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : <String, Object?>{};

bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

/// A pin name with a trailing `.1`, `.2` taken off: the format numbers a
/// board's repeated pins (GND.1, GND.2), which are one pin here.
String _unnumbered(String pin) {
  final m = RegExp(r'^(.+)\.\d+$').firstMatch(pin);
  return m == null ? pin : m.group(1)!;
}

/// The row of the format's table for a part of [type] with [attrs].
DiagramPartType? _rowFor(String type, Map<String, Object?> attrs) {
  for (final r in diagramRowsOf(type)) {
    final when = r.when;
    if (when == null || '${attrs[when.$1] ?? ''}' == when.$2) return r;
  }
  return null;
}

/// The rail holes' column, for the `k`th hole of a rail: the format counts
/// rail holes in groups of five, a column left between groups. Null past
/// the board's end.
int? _railColumn(int k, int columns) {
  if (k < 1) return null;
  final col = 2 + (k - 1) ~/ 5 * 6 + (k - 1) % 5;
  return col > columns ? null : col;
}

/// The rail hole nearest column [col], as the format counts them.
int _railIndex(int col, int columns) {
  final c = max(0, col - 2);
  var k = c ~/ 6 * 5 + min<int>(c % 6, 4) + 1;
  while (k > 1 && _railColumn(k, columns) == null) {
    k--;
  }
  return k;
}

const _railRows = {'tp': 'w', 'tn': 'x', 'bn': 'y', 'bp': 'z'};

/// The wire colours of the format, as ours.
const _colourIn = {
  'black': 'black',
  'brown': 'brown',
  'red': 'red',
  'orange': 'orange',
  'gold': 'yellow',
  'yellow': 'yellow',
  'green': 'green',
  'limegreen': 'green',
  'blue': 'blue',
  'cyan': 'blue',
  'violet': 'purple',
  'purple': 'purple',
  'magenta': 'purple',
  'gray': 'grey',
  'grey': 'grey',
  'white': 'white',
};

String _colourOut(String ours) => ours == 'grey' ? 'gray' : ours;

/// Pixels as the format writes them: a whole number when it is one.
num _pixels(double v) {
  final r = (v * 100).round() / 100;
  return r == r.roundToDouble() ? r.toInt() : r;
}

String _step(int steps) {
  final v = _pixels(steps * diagramPixelsPerStep);
  return '$v';
}

/// How grid points and the format's pixels relate. With a breadboard the
/// format draws it across and the workbench draws it upright, so the axes
/// swap and everything keeps its place beside it.
class _Frame {
  const _Frame(this.transpose, this.ox, this.oy);

  factory _Frame.of(Map<String, Object?> x, bool breadboard) {
    final o = x['origin'];
    return _Frame(
      x['transpose'] as bool? ?? breadboard,
      o is List ? (o[0] as num).toDouble() : 0,
      o is List ? (o[1] as num).toDouble() : 0,
    );
  }

  final bool transpose;
  final double ox, oy;

  GridPoint grid(num left, num top) {
    final gx = (left - ox) / diagramPixelsPerStep;
    final gy = (top - oy) / diagramPixelsPerStep;
    return transpose
        ? GridPoint(gy.round() - 1, gx.round() - 1)
        : GridPoint(gx.round(), gy.round());
  }

  (num, num) pixels(GridPoint g) => transpose
      ? (
          _pixels(ox + (g.y + 1) * diagramPixelsPerStep),
          _pixels(oy + (g.x + 1) * diagramPixelsPerStep),
        )
      : (
          _pixels(ox + g.x * diagramPixelsPerStep),
          _pixels(oy + g.y * diagramPixelsPerStep),
        );

  /// A turn in the format's degrees as one here, and back.
  int rot(num rotate) {
    final r = ((rotate / 90).round() * 90) % 360;
    return transpose ? (450 - r) % 360 : r;
  }

  int rotate(int rot) => transpose ? (450 - rot) % 360 : rot;

  /// A move of [pixels] along the format's x (`h`) or y (`v`), as grid
  /// steps along ours.
  (double, double) move(String axis, double pixels) {
    final s = pixels / diagramPixelsPerStep;
    final alongX = (axis == 'h') != transpose;
    return alongX ? (s, 0) : (0, s);
  }
}

/// Where [end] is on the bench, for laying out a wire's route.
GridPoint _endPoint(BenchDoc doc, WireEnd end) => switch (end) {
  PinEnd(:final part, :final pin) =>
    doc.part(part)?.pins[pin] ?? GridPoint.zero,
  HoleEnd(:final hole) => doc.bb.point(hole) ?? GridPoint.zero,
  BoardEnd(:final pin) => _boardPinPoint(doc, pin),
};

/// Where the board's header pin [pin] is, near enough for a route: the
/// first half of the header down its left edge, the rest down its right.
GridPoint _boardPinPoint(BenchDoc doc, String pin) {
  final spec = doc.boardSpec;
  final r = spec.resolve(pin);
  var i = spec.header.indexWhere(
    (h) =>
        h.label.toUpperCase() == pin.toUpperCase() ||
        (r?.gpio != null && h.gpio == r!.gpio),
  );
  if (i < 0) i = 0;
  final half = (spec.header.length + 1) ~/ 2;
  return i < half
      ? doc.boardAt + GridPoint(1, benchBoardHeaderTop + i)
      : doc.boardAt +
            GridPoint(benchBoardWidth - 1, benchBoardHeaderTop + i - half);
}

/// A board pin as the format writes it, read as ours: `D13`, `GND`, `IO2`.
/// Null when the board has no such pin.
String? _boardPinIn(DiagramBoardType bt, BoardSpec spec, String pin) {
  final name = pin.trim();
  final plain = _unnumbered(name);
  String? viaGpio(int n) => spec.gpios.contains(n) ? spec.labelOf(n) : null;
  final over = bt.pins[name] ?? bt.pins[plain];
  if (over != null && spec.resolve(over) != null) return over;
  for (final MapEntry(key: gpio, value: n) in bt.gpioNames.entries) {
    if (n == name || n == plain) return viaGpio(gpio);
  }
  if (bt.gpioPrefix.isNotEmpty) {
    final m = RegExp('^${bt.gpioPrefix}(\\d+)\$').firstMatch(plain);
    if (m != null) return viaGpio(int.parse(m.group(1)!));
  }
  for (final candidate in [name, plain]) {
    final r = spec.resolve(candidate);
    if (r == null) continue;
    return r.gpio != null ? spec.labelOf(r.gpio!) : candidate;
  }
  return null;
}

/// One of our board pins as the format writes it.
String _boardPinOut(DiagramBoardType bt, BoardSpec spec, String pin) {
  final r = spec.resolve(pin);
  if (r == null) return pin;
  if (r.gpio case final g?) {
    final named = bt.gpioNames[g];
    if (named != null) return named;
    final a = bt.analogFrom;
    if (a != null && g >= a) return 'A${g - a}';
    // A pin the header prints by a name of its own (VP, TX), not a number.
    final label = spec.labelOf(g);
    if (!RegExp(r'^(?:D|IO|GP|GPIO)?\d+$').hasMatch(label)) return label;
    return '${bt.gpioPrefix}$g';
  }
  if (r.rail case final rail?) return bt.rails[rail] ?? pin;
  return r.unmodelled ?? pin;
}

/// A breadboard pin as the format writes it (`12t.c`, `tp.3`), as our
/// hole. Null when it is not a hole of a [columns]-column board.
String? _holeIn(String pin, int columns) {
  final t = RegExp(r'^(\d+)([tb])\.([a-j])$').firstMatch(pin);
  if (t != null) {
    final col = int.parse(t.group(1)!);
    final row = t.group(3)!;
    final half = 'abcde'.contains(row) ? 't' : 'b';
    if (half != t.group(2) || col < 1 || col > columns) return null;
    return '$row$col';
  }
  final r = RegExp(r'^([tb][pn])\.(\d+)$').firstMatch(pin);
  if (r != null) {
    final col = _railColumn(int.parse(r.group(2)!), columns);
    return col == null ? null : '${_railRows[r.group(1)]}$col';
  }
  return null;
}

/// Our hole as the format writes it, or null for a rail hole on a board
/// whose rails the format does not have.
String? _holeOut(String hole, String size, int columns) {
  final (row, col) = Breadboard.parseHole(hole)!;
  if ('abcde'.contains(row)) return '${col}t.$row';
  if ('fghij'.contains(row)) return '${col}b.$row';
  if (size == 'mini') return null;
  final rail = _railRows.entries.firstWhere((e) => e.value == row).key;
  return '$rail.${_railIndex(col, columns)}';
}

/// An attribute's value as the property's, or null when it does not read.
Object? _attrIn(DiagramAttr a, Object? raw, PropDef? def) {
  if (raw == null || def == null) return null;
  final text = '$raw'.trim();
  final Object? v = switch (a.value) {
    DiagramValue.number => raw is num ? raw : parseSi(text),
    DiagramValue.hex =>
      raw is int
          ? raw
          : text.toLowerCase().startsWith('0x')
          ? int.tryParse(text.substring(2), radix: 16)
          : int.tryParse(text),
    DiagramValue.choice => a.choices[text],
    DiagramValue.of1023 => switch (raw is num ? raw : num.tryParse(text)) {
      final n? => n / 1023,
      null => null,
    },
    DiagramValue.kilo => switch (raw is num ? raw : num.tryParse(text)) {
      final n? => n * 1000,
      null => null,
    },
    DiagramValue.text => text,
  };
  if (v == null) return null;
  final fixed = def.type == PropType.integer && v is num ? v.round() : v;
  return def.check(fixed) == null ? fixed : null;
}

/// A property's value as the attribute's text.
String? _attrOut(DiagramAttr a, Object? v) {
  if (v == null) return null;
  String n(num x) => x == x.roundToDouble() ? '${x.toInt()}' : '$x';
  return switch (a.value) {
    DiagramValue.number => v is num ? n(v) : '$v',
    DiagramValue.hex => v is int ? '0x${v.toRadixString(16)}' : '$v',
    DiagramValue.choice =>
      a.choices.entries.where((e) => e.value == v).firstOrNull?.key,
    DiagramValue.of1023 => v is num ? '${(v * 1023).round()}' : null,
    DiagramValue.kilo => v is num ? n(v / 1000) : null,
    DiagramValue.text => '$v',
  };
}

// ---------------------------------------------------------------- import

class _Entry {
  _Entry(this.json, this.id, this.type);

  final Map<String, Object?> json;
  final String id;
  final String type;

  Map<String, Object?> get attrs => _map(json['attrs']);

  num get left => json['left'] is num ? json['left'] as num : 0;
  num get top => json['top'] is num ? json['top'] as num : 0;
  num get rotate => json['rotate'] is num ? json['rotate'] as num : 0;
  bool get hidden => json['hide'] == true;
}

/// A connection read into two ends.
class _Candidate {
  _Candidate(this.json, this.a, this.b, this.colour, this.route, this.token);

  final List<Object?> json;
  WireEnd a, b;
  final String colour;
  final List<String> route;

  /// Its place in the connection order.
  final Map<String, Object?> token;

  bool get seatLike => colour.isEmpty || route.contains(r'$bb');
}

class _Importer {
  _Importer(this.input, this.title);

  final Object? input;
  final String? title;

  final warnings = <DiagramWarning>[];
  final _unknownTypes = <String, List<String>>{};
  final _unmappedPins = <String, List<String>>{};
  final _unmappedAttrs = <String>[];
  final _approximate = <String, List<String>>{};
  final _routes = <String>[];
  final _colours = <String>[];
  final _moved = <String>[];
  final _unseated = <String>[];
  final _strangers = <String>{};

  late final BenchDoc doc;
  late final _Frame frame;
  String? boardId, breadboardId;
  DiagramBoardType? boardType;

  /// Each format id's part here, and back.
  final ourIdOf = <String, String>{};
  final rowOf = <String, DiagramPartType>{};
  final companionOf = <String, String>{};
  final partsX = <String, Map<String, Object?>>{};
  final wiresX = <String, Map<String, Object?>>{};
  final _used = <String>{'board'};
  int _wireN = 0;

  String _ourId(String fmt) {
    var s = fmt.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
    if (!RegExp(r'^[a-z]').hasMatch(s)) s = 'p_$s';
    var id = s;
    for (var n = 2; _used.contains(id); n++) {
      id = '${s}_$n';
    }
    _used.add(id);
    return id;
  }

  String _wireId() {
    String id;
    do {
      id = 'w${++_wireN}';
    } while (_used.contains(id));
    return id;
  }

  DiagramImport run() {
    final json = input;
    if (json is! Map) {
      throw BenchError(
        'A diagram.json file is a JSON object with parts and connections.',
      );
    }
    final top = json.cast<String, Object?>();
    final rawParts = top['parts'];
    if (rawParts is! List) {
      throw BenchError('A diagram.json file lists its parts in "parts".');
    }
    final rawConns = top['connections'] ?? const [];
    if (rawConns is! List) {
      throw BenchError('In a diagram.json file "connections" is a list.');
    }

    // The parts, each read once.
    final entries = <_Entry>[];
    final order = <Map<String, Object?>>[];
    final seen = <String>{};
    for (final (i, p) in rawParts.indexed) {
      if (p is! Map ||
          p['id'] is! String ||
          (p['id'] as String).isEmpty ||
          p['type'] is! String) {
        warnings.add(
          DiagramWarning(
            'bad_part',
            'Part ${i + 1} has no id or no type, so it is kept as it is for '
                'export.',
          ),
        );
        order.add({'raw': _copy(p)});
        continue;
      }
      final e = _Entry(
        p.cast<String, Object?>(),
        p['id'] as String,
        p['type'] as String,
      );
      if (!seen.add(e.id)) {
        warnings.add(
          DiagramWarning(
            'duplicate_id',
            'Two parts are called "${e.id}". The second is kept as it is for '
                'export, and the wires go to the first.',
            [e.id],
          ),
        );
        order.add({'raw': _copy(p)});
        continue;
      }
      entries.add(e);
      order.add({'entry': e.id});
    }

    final board = entries
        .where((e) => diagramBoardByType[e.type]?.board != null)
        .firstOrNull;
    final breadboard = entries
        .where((e) => diagramBreadboardByType.containsKey(e.type))
        .firstOrNull;
    boardId = board?.id;
    breadboardId = breadboard?.id;
    boardType = board == null ? null : diagramBoardByType[board.type];
    final size = breadboard == null
        ? 'none'
        : diagramBreadboardByType[breadboard.type]!.size;
    frame = _Frame(
      breadboard != null,
      (breadboard?.left ?? 0).toDouble(),
      (breadboard?.top ?? 0).toDouble(),
    );
    doc = BenchDoc(
      board: boardType?.board ?? 'uno',
      title: title,
      breadboard: size,
      rails: size == 'full' ? 'continuous' : null,
      boardAt: board == null ? null : frame.grid(board.left, board.top),
      boardLayer: board?.hidden == true
          ? const Layering(hidden: true)
          : Layering.none,
    );
    // A board with no model is said once, as the board the circuit could
    // not open on, and not again as a second board.
    _Entry? unknownBoard;
    if (board == null) {
      final other = unknownBoard = entries
          .where((e) => diagramBoardByType.containsKey(e.type))
          .firstOrNull;
      warnings.add(
        other == null
            ? const DiagramWarning(
                'no_board',
                'The diagram has no board, so it opens on an Uno.',
              )
            : DiagramWarning(
                'unknown_board',
                '${noModelYetFor(other.type)}, so the circuit opens on an Uno '
                    'and ${other.id} is kept as it is for export.',
                [other.id],
              ),
      );
    } else if (boardType!.note case final note?) {
      warnings.add(
        DiagramWarning(
          'approximate_board',
          '${board.id} (${board.type}) $note.',
          [board.id],
        ),
      );
    }

    for (final e in entries) {
      if (e == board || e == breadboard) continue;
      _addPart(
        e,
        extraBoard:
            diagramBoardByType.containsKey(e.type) ||
            diagramBreadboardByType.containsKey(e.type),
        said: e == unknownBoard,
      );
    }

    // The connections, each into two ends or kept as it came.
    final tokens = <Map<String, Object?>>[];
    final candidates = <_Candidate>[];
    for (final (i, c) in rawConns.indexed) {
      final read = _readConnection(c);
      if (read == null) {
        warnings.add(
          DiagramWarning(
            'bad_connection',
            'Connection ${i + 1} is not [from, to, colour, route], so it is '
                'kept as it is for export.',
          ),
        );
        tokens.add({'raw': _copy(c)});
        continue;
      }
      final (from, to, colour, route) = read;
      final a = _end(from), b = _end(to);
      if (a == null || b == null) {
        tokens.add({'raw': _copy(c)});
        continue;
      }
      final token = <String, Object?>{};
      tokens.add(token);
      candidates.add(_Candidate(c as List, a, b, colour, route, token));
    }

    final claimed = _seat(candidates);
    _offTheBreadboard();
    for (final c in candidates) {
      if (c.token.isNotEmpty) continue;
      _addWire(c, claimed);
    }
    _addCompanionWires();
    _report();

    for (final p in doc.parts) {
      partsX[p.id]!['state'] = p.toState();
    }
    for (final w in doc.wires) {
      wiresX[w.id]!['state'] = w.toState();
    }
    doc.diagram = {
      'top': {
        for (final k in const ['version', 'author', 'editor'])
          if (top.containsKey(k)) k: _copy(top[k]),
      },
      'keys': {
        for (final MapEntry(:key, :value) in top.entries)
          if (!_formatKeys.contains(key)) key: _copy(value),
      },
      'keyOrder': top.keys.toList(),
      'board': board == null
          ? null
          : {
              'id': board.id,
              'type': board.type,
              'board': doc.board,
              'at': doc.boardAt.toJson(),
              'json': _copy(board.json),
            },
      'breadboard': breadboard == null
          ? null
          : {'id': breadboard.id, 'size': size, 'json': _copy(breadboard.json)},
      'transpose': frame.transpose,
      'origin': [_pixels(frame.ox), _pixels(frame.oy)],
      'order': [
        for (final o in order)
          if (o['entry'] case final String id)
            id == board?.id
                ? {'board': true}
                : id == breadboard?.id
                ? {'breadboard': true}
                : {'part': ourIdOf[id]}
          else
            o,
      ],
      'connections': tokens,
      'parts': partsX,
      'wires': wiresX,
    };
    return DiagramImport(doc, warnings);
  }

  /// [said] is an entry whose warning is given already.
  void _addPart(_Entry e, {required bool extraBoard, bool said = false}) {
    final id = _ourId(e.id);
    ourIdOf[e.id] = id;
    final attrs = e.attrs;
    var row = _rowFor(e.type, attrs);
    final known = row?.kind != null && partKindById[row!.kind] != null;
    final at = frame.grid(e.left, e.top);
    final layer = e.hidden ? const Layering(hidden: true) : Layering.none;
    if (!known) {
      row = null;
      if (said) {
        // Kept for export, as its warning says.
      } else if (extraBoard) {
        warnings.add(
          DiagramWarning(
            'extra_board',
            'Only one board and one breadboard run here, so ${e.id} '
                '(${e.type}) is kept as it is for export.',
            [e.id],
          ),
        );
      } else {
        _unknownTypes.putIfAbsent(e.type, () => []).add(e.id);
      }
      doc.parts.add(
        BenchPart(
          id: id,
          kind: placeholderKindId,
          props: {'type': e.type},
          label: noModelYetFor(e.type),
          at: at,
          layer: layer,
        ),
      );
      partsX[id] = {'id': e.id, 'type': e.type, 'json': _copy(e.json)};
      return;
    }
    final kind = partKindById[row.kind]!;
    final props = <String, Object?>{...row.props};
    final mapped = <String>{
      if (row.label) 'label',
      if (row.when case (final k, _)) k,
    };
    for (final a in row.attrs) {
      mapped.add(a.attr);
      final raw = attrs[a.attr] ?? a.formatDefault;
      if (raw == null) continue;
      final v = _attrIn(a, raw, kind.prop(a.prop));
      if (v == null) {
        if (attrs.containsKey(a.attr)) {
          _unmappedAttrs.add('${e.id} ${a.attr}');
        }
        continue;
      }
      props[a.prop] = v;
    }
    for (final k in attrs.keys) {
      if (!mapped.contains(k)) _unmappedAttrs.add('${e.id} $k');
    }
    final label = row.label && attrs['label'] is String
        ? (attrs['label'] as String).trim()
        : null;
    if (row.note case final note?) {
      _approximate.putIfAbsent('${e.type}: $note', () => []).add(e.id);
    }
    doc.parts.add(
      BenchPart(
        id: id,
        kind: kind.id,
        props: props,
        label: label == null || label.isEmpty ? null : label,
        at: at,
        rot: frame.rot(e.rotate),
        layer: layer,
      ),
    );
    rowOf[id] = row;
    partsX[id] = {'id': e.id, 'type': e.type, 'json': _copy(e.json)};
    if (row.companion case final c?) {
      final cid = _ourId('${e.id}${c.suffix}');
      companionOf[id] = cid;
      doc.parts.add(
        BenchPart(
          id: cid,
          kind: c.kind,
          props: {...c.props},
          at: at + const GridPoint(0, 4),
          rot: frame.rot(e.rotate),
          layer: layer,
        ),
      );
      partsX[cid] = {'of': id};
    }
  }

  /// `[from, to, colour?, route?]`, or null when it is not one.
  (String, String, String, List<String>)? _readConnection(Object? c) {
    if (c is! List || c.length < 2 || c.length > 4) return null;
    final from = c[0], to = c[1];
    if (from is! String || to is! String) return null;
    final colour = c.length > 2 ? c[2] : '';
    if (colour is! String) return null;
    final route = c.length > 3 ? c[3] : const [];
    if (route is! List || route.any((r) => r is! String)) return null;
    return (from, to, colour, route.cast<String>());
  }

  /// The end `id:pin` names, or null when it stays as it came: a pin with
  /// no match here, a part with no model, or one of the format's own ends.
  WireEnd? _end(String text) {
    final colon = text.indexOf(':');
    if (colon <= 0 || colon == text.length - 1) {
      _strangers.add(text);
      return null;
    }
    final fmt = text.substring(0, colon);
    final pin = text.substring(colon + 1);
    if (fmt.startsWith(r'$')) return null;
    if (fmt == boardId) {
      final ours = _boardPinIn(boardType!, doc.boardSpec, pin);
      if (ours == null) _unmappedPins.putIfAbsent(fmt, () => []).add(pin);
      return ours == null ? null : BoardEnd(ours);
    }
    if (fmt == breadboardId) {
      final hole = _holeIn(pin, doc.bb.columns);
      if (hole == null) _unmappedPins.putIfAbsent(fmt, () => []).add(pin);
      return hole == null ? null : HoleEnd(hole);
    }
    final id = ourIdOf[fmt];
    if (id == null) {
      _strangers.add(fmt);
      return null;
    }
    final row = rowOf[id];
    if (row == null) return null;
    String? match(Map<String, String> pins) =>
        pins[pin] ??
        pins.entries
            .where((e) => e.key.toLowerCase() == pin.toLowerCase())
            .firstOrNull
            ?.value;
    final mine = match(row.pins);
    if (mine != null) return PinEnd(id, mine);
    if (row.companion case final c?) {
      final theirs = match(c.pins);
      if (theirs != null) return PinEnd(companionOf[id]!, theirs);
    }
    _unmappedPins.putIfAbsent(fmt, () => []).add(pin);
    return null;
  }

  /// Seats each part whose every pin a seat-like connection puts in a
  /// hole, and returns the holes the seats take.
  Set<String> _seat(List<_Candidate> candidates) {
    final claimed = <String>{};
    final byPart = <String, List<_Candidate>>{};
    for (final c in candidates) {
      if (!c.seatLike) continue;
      final (pin, hole) = switch ((c.a, c.b)) {
        (final PinEnd p, final HoleEnd _) => (p, c.b),
        (final HoleEnd _, final PinEnd p) => (p, c.a),
        _ => (null, null),
      };
      if (pin == null || hole == null) continue;
      if (partsX[pin.part]?['of'] != null) continue;
      byPart.putIfAbsent(pin.part, () => []).add(c);
    }
    final bb = doc.bb;
    for (final (i, part) in doc.parts.indexed) {
      final cands = byPart[part.id];
      if (cands == null) continue;
      final kind = part.partKind;
      final first = <String, _Candidate>{};
      final seat = <String, String>{};
      for (final c in cands) {
        final p = (c.a is PinEnd ? c.a : c.b) as PinEnd;
        final h = (c.a is HoleEnd ? c.a : c.b) as HoleEnd;
        if (first.containsKey(p.pin)) continue;
        first[p.pin] = c;
        seat[p.pin] = h.hole;
      }
      final fmt = partsX[part.id]!['id'] as String;
      if (kind.pins.any((d) => !seat.containsKey(d.name)) ||
          seat.values.toSet().length != seat.length ||
          seat.values.any(claimed.contains)) {
        _unseated.add(fmt);
        continue;
      }
      try {
        final place = placeForSeat(kind, seat, bb);
        doc.parts[i] = part.copyWith(
          at: place.at,
          rot: place.rot,
          flip: false,
          span: place.span,
          clearSpan: place.span == null,
        );
      } on BenchError {
        _unseated.add(fmt);
        continue;
      }
      claimed.addAll(seat.values);
      final seatJson = <Object?>[];
      var placed = false;
      for (final c in first.values) {
        seatJson.add(_copy(c.json));
        if (!placed) {
          c.token['seat'] = part.id;
          placed = true;
        } else {
          c.token['skip'] = true;
        }
      }
      partsX[part.id]!['seat'] = seatJson;
    }
    return claimed;
  }

  /// Moves each part that is not seated clear of the breadboard, right of
  /// it, so no pin of it lands in a hole and joins a strip by chance: there
  /// a part only joins a hole through a connection.
  void _offTheBreadboard() {
    final bb = doc.bb;
    if (!bb.present) return;
    for (final (i, p) in doc.parts.indexed) {
      if (partsX[p.id]?['seat'] != null) continue;
      final pins = p.pins.values;
      if (!pins.any((g) => bb.holeAt(g) != null)) continue;
      final dx = Breadboard.right + 3 - pins.map((g) => g.x).reduce(min);
      doc.parts[i] = p.copyWith(at: p.at + GridPoint(dx, 0));
    }
  }

  void _addWire(_Candidate c, Set<String> claimed) {
    final bb = doc.bb;
    WireEnd place(WireEnd e, String text) {
      if (e is! HoleEnd) return e;
      if (!claimed.contains(e.hole)) {
        claimed.add(e.hole);
        return e;
      }
      // Two leads in one hole there: this one goes in the next free hole
      // of the same strip, which joins the same.
      final at = bb.point(e.hole)!;
      final free =
          [
            for (final h in bb.holesOf(bb.stripOf(e.hole)))
              if (!claimed.contains(h)) h,
          ]..sort(
            (x, y) => bb
                .point(x)!
                .distanceSquared(at)
                .compareTo(bb.point(y)!.distanceSquared(at)),
          );
      if (free.isEmpty) return e;
      claimed.add(free.first);
      _moved.add('$text -> ${free.first}');
      return HoleEnd(free.first);
    }

    final id = _wireId();
    final from = place(c.a, '${c.json[0]}');
    final to = place(c.b, '${c.json[1]}');
    final hidden = c.colour.isEmpty;
    final colour = hidden
        ? 'green'
        : _colourIn[c.colour.toLowerCase()] ??
              (() {
                _colours.add(id);
                return 'green';
              })();
    final steps = [
      for (final r in c.route)
        if (!r.startsWith(r'$')) r,
    ];
    final bends = steps.isEmpty
        ? const <GridPoint>[]
        : _bends(_endPoint(doc, from), _endPoint(doc, to), steps);
    if (steps.isNotEmpty) _routes.add(id);
    doc.wires.add(
      BenchWire(
        id: id,
        from: from,
        to: to,
        bends: bends,
        color: colour,
        layer: hidden ? const Layering(hidden: true) : Layering.none,
      ),
    );
    c.token['wire'] = id;
    wiresX[id] = {
      'json': _copy(c.json),
      'ends': [c.json[0], c.json[1]],
      'from': c.a.text,
      'to': c.b.text,
    };
  }

  /// The wire inside each module that is two parts here.
  void _addCompanionWires() {
    for (final MapEntry(key: main, value: cid) in companionOf.entries) {
      final join = rowOf[main]!.companion!.join;
      final id = _wireId();
      doc.wires.add(
        BenchWire(
          id: id,
          from: PinEnd(main, join.$1),
          to: PinEnd(cid, join.$2),
          color: 'grey',
        ),
      );
      wiresX[id] = {'internal': true};
    }
  }

  /// The route's steps as bends: those before `*` from the source pin,
  /// those after it from the target pin taken in reverse, and a corner
  /// where the two halves meet.
  List<GridPoint> _bends(GridPoint s, GridPoint t, List<String> steps) {
    final star = steps.indexOf('*');
    final src = star < 0 ? steps : steps.sublist(0, star);
    final dst = star < 0 ? const <String>[] : steps.sublist(star + 1);
    final (srcPts, srcAlongX) = _walk(s, src);
    final (dstPts, _) = _walk(t, dst.reversed.toList());
    final a = srcPts.lastOrNull ?? s;
    final b = dstPts.lastOrNull ?? t;
    final path = <GridPoint>[
      ...srcPts,
      if (a.x != b.x && a.y != b.y)
        srcAlongX == true ? GridPoint(a.x, b.y) : GridPoint(b.x, a.y),
      ...dstPts.reversed,
    ];
    final out = <GridPoint>[];
    for (final p in path) {
      if (p == s || p == t || (out.isNotEmpty && out.last == p)) continue;
      out.add(p);
    }
    return out;
  }

  /// The points [steps] reach from [start], and whether the last moved
  /// along x.
  (List<GridPoint>, bool?) _walk(GridPoint start, List<String> steps) {
    var x = start.x.toDouble(), y = start.y.toDouble();
    bool? alongX;
    final out = <GridPoint>[];
    for (final s in steps) {
      final m = RegExp(r'^([hv])(-?\d+(?:\.\d+)?)$').firstMatch(s.trim());
      if (m == null) continue;
      final (dx, dy) = frame.move(m.group(1)!, double.parse(m.group(2)!));
      if (dx == 0 && dy == 0) continue;
      x += dx;
      y += dy;
      alongX = dx != 0;
      out.add(GridPoint(x.round(), y.round()));
    }
    return (out, alongX);
  }

  void _report() {
    for (final MapEntry(key: type, value: ids) in _unknownTypes.entries) {
      warnings.add(
        DiagramWarning(
          'unknown_part',
          '${noModelYetFor(type)}, so ${ids.join(', ')} '
              '${ids.length == 1 ? 'is' : 'are'} kept as it came for export, '
              'and its wires are not drawn.',
          ids,
        ),
      );
    }
    for (final MapEntry(key: fmt, value: pins) in _unmappedPins.entries) {
      final names = pins.toSet().join(', ');
      warnings.add(
        DiagramWarning(
          'unmapped_pin',
          '$fmt ${pins.toSet().length == 1 ? 'pin $names has' : 'pins $names have'} '
              'no match here, so the wires to '
              '${pins.toSet().length == 1 ? 'it' : 'them'} are kept for export '
              'but not drawn.',
          [fmt],
        ),
      );
    }
    for (final MapEntry(key: why, value: ids) in _approximate.entries) {
      final (type, note) = (why.split(': ').first, why.split(': ').last);
      warnings.add(
        DiagramWarning(
          'approximate_part',
          '${ids.join(', ')} ($type): $note.',
          ids,
        ),
      );
    }
    if (_unseated.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'unseated',
          '${_unseated.join(', ')} '
              '${_unseated.length == 1 ? 'does' : 'do'} not fit the '
              'breadboard here as it sits there, so '
              '${_unseated.length == 1 ? 'it is' : 'they are'} beside it with '
              'a wire from each pin to its hole.',
          _unseated,
        ),
      );
    }
    if (_moved.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'hole_moved',
          'A hole here holds one lead, so ${_moved.length == 1 ? 'a wire end '
                        'goes' : 'some wire ends go'} in the next hole of the '
              'same strip, which joins the same: ${_moved.join(', ')}.',
          _moved,
        ),
      );
    }
    if (_routes.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'approximate_route',
          'The route of ${_routes.length == 1 ? 'wire ${_routes.first} is' : '${_routes.length} wires is'} '
              'drawn close to the original, not exactly, as the parts here '
              'are a different shape.',
          _routes,
        ),
      );
    }
    if (_colours.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'approximate_colour',
          '${_colours.join(', ')} ${_colours.length == 1 ? 'has a colour' : 'have colours'} '
              'with no match here, so ${_colours.length == 1 ? 'it is' : 'they are'} '
              'green. Export writes the colour back.',
          _colours,
        ),
      );
    }
    if (_unmappedAttrs.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'unmapped_attr',
          'These settings have no match here and are kept for export only: '
              '${_unmappedAttrs.join(', ')}.',
          _unmappedAttrs,
        ),
      );
    }
    if (_strangers.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'unknown_end',
          'Some connections name parts or pins the diagram does not have '
              '(${_strangers.join(', ')}), so they are kept as they came for '
              'export.',
          _strangers.toList(),
        ),
      );
    }
  }
}

// ---------------------------------------------------------------- export

class _Exporter {
  _Exporter(this.doc, this.author);

  final BenchDoc doc;
  final String? author;

  final warnings = <DiagramWarning>[];
  final _noType = <String>[];
  final _dropped = <String>[];
  final _noHole = <String>[];
  final _approximate = <String>[];

  late final Map<String, Object?> x = doc.diagram ?? const {};
  late final Map<String, Object?> partsX = _map(x['parts']);
  late final Map<String, Object?> wiresX = _map(x['wires']);
  late final _Frame frame = _Frame.of(x, doc.bb.present);
  late final Map<String, Object?>? boardX = x['board'] is Map
      ? _map(x['board'])
      : null;
  late final Map<String, Object?>? breadboardX = x['breadboard'] is Map
      ? _map(x['breadboard'])
      : null;

  /// Each of our parts' ids in the file.
  final fmtOf = <String, String>{};
  final _ids = <String>{};
  final _skipped = <String>{};
  String? boardFmt, breadboardFmt;
  DiagramBoardType? boardType;

  DiagramExport run() {
    // Ids first, so every connection can name its ends.
    for (final p in doc.parts) {
      final px = _map(partsX[p.id]);
      final fmt = px['id'] as String? ?? p.id;
      fmtOf[p.id] = _unique(fmt);
    }
    final spec = doc.boardSpec;
    final importedBoard = boardX != null && boardX!['board'] == doc.board;
    boardType = importedBoard
        ? diagramBoardByType[boardX!['type']]
        : diagramTypeOfBoard(doc.board);
    final wiredToBoard = doc.wires.any((w) => w.ends.any((e) => e is BoardEnd));
    final wantBoard = doc.diagram == null || boardX != null || wiredToBoard;
    if (wantBoard && boardType == null) {
      warnings.add(
        DiagramWarning(
          'no_type',
          'diagram.json has no type for the ${spec.name}, so the board is '
              'left out, with every wire to it.',
          const ['board'],
        ),
      );
    } else if (wantBoard) {
      boardFmt = _unique(
        importedBoard ? boardX!['id'] as String : _boardIdFor(doc.board),
      );
    }
    if (doc.bb.present) {
      breadboardFmt = _unique(
        breadboardX != null && breadboardX!['size'] == doc.breadboard
            ? breadboardX!['id'] as String
            : 'bb1',
      );
    }

    final parts = <Object?>[];
    var boardDone = false, breadboardDone = false;
    final emitted = <String>{};
    void addBoard() {
      if (boardDone) return;
      boardDone = true;
      if (boardFmt != null) parts.add(_board(importedBoard));
    }

    void addBreadboard() {
      if (breadboardDone) return;
      breadboardDone = true;
      if (breadboardFmt != null) parts.add(_breadboard());
    }

    if (doc.diagram == null) {
      addBreadboard();
      addBoard();
    }
    for (final t in (x['order'] as List? ?? const [])) {
      final tok = _map(t);
      if (tok['board'] == true) {
        addBoard();
      } else if (tok['breadboard'] == true) {
        addBreadboard();
      } else if (tok.containsKey('raw')) {
        parts.add(_copy(tok['raw']));
      } else if (tok['part'] case final String id) {
        final p = doc.part(id);
        if (p != null && emitted.add(id)) _part(p, parts);
      }
    }
    addBreadboard();
    addBoard();
    for (final p in doc.parts) {
      if (emitted.add(p.id)) _part(p, parts);
    }
    // A kept connection goes when a part it names was imported and is gone
    // now. One that named no part of the file stays, as it came.
    final emittedIds = {
      for (final p in parts)
        if (p is Map && p['id'] is String) p['id'] as String,
    };
    final gone = {
      if (boardX?['id'] case final String id) id,
      if (breadboardX?['id'] case final String id) id,
      for (final v in partsX.values)
        if (_map(v)['id'] case final String id) id,
    }.difference(emittedIds);

    final connections = <Object?>[];
    final wired = <String>{};
    final seated = <String>{};
    for (final t in (x['connections'] as List? ?? const [])) {
      final tok = _map(t);
      if (tok.containsKey('raw')) {
        final raw = tok['raw'];
        if (!_namesAny(raw, gone)) connections.add(_copy(raw));
      } else if (tok['wire'] case final String id) {
        final w = doc.wire(id);
        if (w != null && wired.add(id)) _wire(w, connections);
      } else if (tok['seat'] case final String id) {
        final p = doc.part(id);
        if (p != null && seated.add(id)) _seat(p, connections);
      }
    }
    for (final w in doc.wires) {
      if (wired.add(w.id)) _wire(w, connections);
    }
    for (final p in doc.parts) {
      if (seated.add(p.id)) _seat(p, connections);
    }
    _report();

    final top = _map(x['top']);
    final body = <String, Object?>{
      'version': top['version'] ?? 1,
      'author': top['author'] ?? author ?? '',
      'editor': top['editor'] ?? diagramEditor,
      'parts': parts,
      'connections': connections,
      ..._map(x['keys']).map((k, v) => MapEntry(k, _copy(v))),
    };
    final order = [
      for (final k in (x['keyOrder'] as List? ?? const []))
        if (body.containsKey(k)) '$k',
    ];
    return DiagramExport({
      for (final k in order) k: body[k],
      for (final MapEntry(:key, :value) in body.entries)
        if (!order.contains(key)) key: value,
    }, warnings);
  }

  String _unique(String id) {
    var out = id;
    for (var n = 2; _ids.contains(out); n++) {
      out = '${id}_$n';
    }
    _ids.add(out);
    return out;
  }

  static String _boardIdFor(String board) => switch (board) {
    'uno' => 'uno',
    'nano' => 'nano',
    'pico_w' || 'pico2_w' => 'pico',
    _ => 'esp',
  };

  Map<String, Object?> _placed(
    Map<String, Object?> base,
    GridPoint at,
    Object? importedAt,
  ) {
    final was = GridPoint.tryParse(importedAt);
    if (was == at) return base;
    if (was != null && base['left'] is num && base['top'] is num) {
      // Moved from where it was: by the same steps from its own pixels.
      final (x0, y0) = frame.pixels(was);
      final (x1, y1) = frame.pixels(at);
      base['left'] = _pixels((base['left'] as num) + (x1 - x0).toDouble());
      base['top'] = _pixels((base['top'] as num) + (y1 - y0).toDouble());
      return base;
    }
    final (left, top) = frame.pixels(at);
    base['left'] = left;
    base['top'] = top;
    return base;
  }

  Map<String, Object?> _board(bool imported) {
    final base = imported
        ? _map(_copy(boardX!['json']))
        : <String, Object?>{
            'type': boardType!.type,
            'id': boardFmt,
            'attrs': <String, Object?>{},
          };
    base['id'] = boardFmt;
    _placed(base, doc.boardAt, imported ? boardX!['at'] : null);
    if (doc.boardLayer.hidden) {
      base['hide'] = true;
    } else {
      base.remove('hide');
    }
    return base;
  }

  /// The breadboard size written: a mini breadboard there has no power
  /// rails, so one whose rails are used goes as a half breadboard.
  late final String _size = () {
    if (doc.breadboard != 'mini') return doc.breadboard;
    final railHoles = [
      for (final w in doc.wires)
        for (final e in w.ends)
          if (e is HoleEnd) e.hole,
      ...doc.holeUse.seated.values,
    ].where((h) => Breadboard.isRail(h[0]));
    if (railHoles.isEmpty) return 'mini';
    _approximate.add(
      'A mini breadboard there has no power rails, so this one is written as '
      'a half breadboard.',
    );
    return 'half';
  }();

  Map<String, Object?> _breadboard() {
    final imported =
        breadboardX != null && breadboardX!['size'] == doc.breadboard;
    if (imported) {
      return _map(_copy(breadboardX!['json']))..['id'] = breadboardFmt;
    }
    if (doc.bb.split) {
      _approximate.add(
        'The breadboard\'s rails are split in the middle here, and '
        'diagram.json has no way to say so.',
      );
    }
    return {
      'type': diagramTypeOfBreadboard(_size)!.type,
      'id': breadboardFmt,
      'left': _pixels(frame.ox),
      'top': _pixels(frame.oy),
      'attrs': <String, Object?>{},
    };
  }

  /// The row a part is written with: the one it came with, else its kind's.
  DiagramPartType? _row(BenchPart p) {
    final px = _map(partsX[p.id]);
    if (px['type'] case final String type) {
      final row = _rowFor(type, _map(_map(px['json'])['attrs']));
      if (row != null && row.kind == p.kind) return row;
    }
    return diagramTypeOfKind(p.kind);
  }

  /// The main part [p] is the companion of, when that part is still here.
  String? _mainOf(BenchPart p) {
    final main = _map(partsX[p.id])['of'];
    return main is String && doc.part(main) != null ? main : null;
  }

  void _part(BenchPart p, List<Object?> out) {
    final px = _map(partsX[p.id]);
    final fmt = fmtOf[p.id]!;
    final state = px['state'];
    final unchanged = state != null && _same(p.toState(), state);
    if (_mainOf(p) != null) return;
    if (p.kind == placeholderKindId) {
      final json = px['json'];
      if (json == null) {
        _skipped.add(p.id);
        _noType.add(partDisplayName(p.id, kind: p.kind, label: p.label));
        return;
      }
      final base = _map(_copy(json));
      base['id'] = fmt;
      if (!unchanged) _placed(base, p.at, _map(state)['at']);
      out.add(base);
      return;
    }
    final row = _row(p);
    if (row == null) {
      _skipped.add(p.id);
      _noType.add(partDisplayName(p.id, kind: p.kind, label: p.label));
      return;
    }
    if (unchanged && px['json'] != null) {
      out.add(_map(_copy(px['json']))..['id'] = fmt);
      return;
    }
    final kind = p.partKind;
    final was = _map(state);
    final base = px['json'] == null
        ? <String, Object?>{'type': row.type, 'id': fmt}
        : _map(_copy(px['json']));
    base['id'] = fmt;
    _placed(base, p.at, px['json'] == null ? null : was['at']);
    final rot = frame.rotate(p.rot);
    if (px['json'] == null || was['rot'] != p.toState()['rot']) {
      if (rot == 0) {
        base.remove('rotate');
      } else {
        base['rotate'] = rot;
      }
    }
    final attrs = _map(_copy(base['attrs']));
    for (final a in row.attrs) {
      final v = p.props[a.prop] ?? kind.prop(a.prop)?.defaultValue;
      final s = _attrOut(a, v);
      if (s == null) continue;
      if (s == a.formatDefault && !attrs.containsKey(a.attr)) continue;
      attrs[a.attr] = s;
    }
    if (row.when case (final k, final v)) attrs[k] = v;
    if (row.label) {
      if (p.label case final l?) {
        attrs['label'] = l;
      } else {
        attrs.remove('label');
      }
    }
    base['attrs'] = attrs;
    if (p.layer.hidden) {
      base['hide'] = true;
    } else {
      base.remove('hide');
    }
    if (row.companion != null &&
        !doc.parts.any((q) => _map(partsX[q.id])['of'] == p.id)) {
      _approximate.add(
        '${partDisplayName(p.id, kind: p.kind, label: p.label)} is written '
        'as the light sensor module, which has its own 10 kOhm resistor '
        'from VCC to AO.',
      );
    }
    out.add(base);
  }

  /// Whether connection [raw] has an end on one of the parts [ids].
  bool _namesAny(Object? raw, Set<String> ids) {
    if (raw is! List) return false;
    for (final e in raw.take(2)) {
      if (e is! String) continue;
      final colon = e.indexOf(':');
      if (colon > 0 && ids.contains(e.substring(0, colon))) return true;
    }
    return false;
  }

  /// [end] as the file writes it, or null when its part or board is left
  /// out or the pin has no name there.
  String? _end(WireEnd end) {
    switch (end) {
      case PinEnd(:final part, :final pin):
        final p = doc.part(part);
        if (p == null || _skipped.contains(part)) return null;
        final main = _mainOf(p);
        if (main != null) {
          final row = _row(doc.part(main)!);
          final fp = row?.companion?.pins.entries
              .where((e) => e.value == pin)
              .firstOrNull
              ?.key;
          return fp == null ? null : '${fmtOf[main]}:$fp';
        }
        if (p.kind == placeholderKindId) return null;
        final fp = _row(p)?.pins.entries
            .where((e) => e.value == pin)
            .firstOrNull
            ?.key;
        return fp == null ? null : '${fmtOf[part]}:$fp';
      case BoardEnd(:final pin):
        if (boardFmt == null) return null;
        return '$boardFmt:${_boardPinOut(boardType!, doc.boardSpec, pin)}';
      case HoleEnd(:final hole):
        if (breadboardFmt == null) return null;
        final name = _holeOut(hole, _size, doc.bb.columns);
        if (name == null) {
          _noHole.add(hole);
          return null;
        }
        return '$breadboardFmt:$name';
    }
  }

  void _wire(BenchWire w, List<Object?> out) {
    final wx = _map(wiresX[w.id]);
    if (wx['internal'] == true) return;
    final state = _map(wx['state']);
    if (wx['json'] != null && _same(w.toState(), state)) {
      out.add(_copy(wx['json']));
      return;
    }
    final ends = <String>[];
    for (final (i, e) in w.ends.indexed) {
      final key = i == 0 ? 'from' : 'to';
      final kept = wx['ends'] is List && state[key] == e.text;
      final text = kept ? '${(wx['ends'] as List)[i]}' : _end(e);
      if (text == null) {
        _dropped.add(w.id);
        return;
      }
      ends.add(text);
    }
    final json = wx['json'] is List ? wx['json'] as List : const [];
    final sameColour =
        json.length > 2 &&
        state['color'] == w.color &&
        _same(state['hidden'], w.toState()['hidden']);
    final colour = sameColour
        ? json[2]
        : w.layer.hidden
        ? ''
        : _colourOut(w.color);
    final sameBends =
        json.length > 3 &&
        _same(state['bends'], w.toState()['bends']) &&
        state['from'] == w.from.text;
    final route = sameBends
        ? _copy(json[3])
        : _route(_endPoint(doc, w.from), w.bends);
    out.add([...ends, colour, route]);
  }

  /// The bends as the format's steps from the source pin, the rest of the
  /// way left to the simulator.
  List<String> _route(GridPoint start, List<GridPoint> bends) {
    final out = <String>[];
    var at = start;
    for (final b in bends) {
      final d = b - at;
      final (h, v) = frame.transpose ? (d.y, d.x) : (d.x, d.y);
      if (h != 0) out.add('h${_step(h)}');
      if (v != 0) out.add('v${_step(v)}');
      at = b;
    }
    return out;
  }

  void _seat(BenchPart p, List<Object?> out) {
    if (_skipped.contains(p.id) || breadboardFmt == null) return;
    final px = _map(partsX[p.id]);
    final state = px['state'];
    if (px['seat'] is List && state != null && _same(p.toState(), state)) {
      for (final c in px['seat'] as List) {
        out.add(_copy(c));
      }
      return;
    }
    final seats = doc.seatsOf(p);
    if (seats.isEmpty || seats.values.any((h) => h == null)) return;
    for (final MapEntry(key: pin, value: hole) in seats.entries) {
      final a = _end(PinEnd(p.id, pin));
      final b = _end(HoleEnd(hole!));
      if (a == null || b == null) continue;
      out.add([
        a,
        b,
        '',
        const [r'$bb'],
      ]);
    }
  }

  void _report() {
    if (_noType.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'no_type',
          'diagram.json has no type for ${_noType.join(', ')}, so '
              '${_noType.length == 1 ? 'it is' : 'they are'} left out, with '
              'every wire to ${_noType.length == 1 ? 'it' : 'them'}.',
          _skipped.toList(),
        ),
      );
    }
    if (_noHole.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'no_hole',
          'A mini breadboard there has no power rails, so the wires to '
              '${_noHole.toSet().join(', ')} are left out.',
          _noHole.toSet().toList(),
        ),
      );
    }
    final dropped = _dropped.toSet();
    if (dropped.isNotEmpty) {
      warnings.add(
        DiagramWarning(
          'dropped_wire',
          '${dropped.length == 1 ? 'Wire ${dropped.first} ends' : 'Wires ${dropped.join(', ')} end'} '
              'on a pin diagram.json cannot name, so '
              '${dropped.length == 1 ? 'it is' : 'they are'} left out.',
          dropped.toList(),
        ),
      );
    }
    for (final a in _approximate.toSet()) {
      warnings.add(DiagramWarning('approximate', a));
    }
    if (doc.network != null) {
      warnings.add(
        const DiagramWarning(
          'no_network',
          'diagram.json has no place for the simulated network, so it is '
              'left out. The circuit file keeps it.',
        ),
      );
    }
  }
}

// ---------------------------------------------------------------- schema

/// What breaks the format's rules in [json], each in plain words: the
/// top-level fields and their types, each part's id, type and place, and
/// each connection's two `id:pin` ends, colour and route steps. A part of a
/// type this simulator maps must name only its pins. Empty when the file
/// follows them.
List<String> diagramProblems(Object? json) {
  final out = <String>[];
  if (json is! Map) return ['The file is not a JSON object.'];
  if (json['version'] != 1) out.add('version is ${json['version']}, not 1.');
  for (final k in const ['author', 'editor']) {
    if (json[k] is! String) out.add('$k is not text.');
  }
  final parts = json['parts'];
  if (parts is! List) return [...out, 'parts is not a list.'];
  final byId = <String, Map>{};
  for (final (i, p) in parts.indexed) {
    if (p is! Map) {
      out.add('parts[$i] is not an object.');
      continue;
    }
    final id = p['id'], type = p['type'];
    if (id is! String || id.isEmpty) {
      out.add('parts[$i] has no id.');
      continue;
    }
    if (byId.containsKey(id)) out.add('Two parts are called "$id".');
    byId[id] = p;
    if (type is! String || type.isEmpty) out.add('$id has no type.');
    for (final k in const ['left', 'top', 'rotate']) {
      if (p[k] != null && p[k] is! num) out.add('$id: $k is not a number.');
    }
    if (p['attrs'] != null && p['attrs'] is! Map) {
      out.add('$id: attrs is not an object.');
    }
    if (p['hide'] != null && p['hide'] is! bool) {
      out.add('$id: hide is not true or false.');
    }
  }
  final conns = json['connections'];
  if (conns is! List) return [...out, 'connections is not a list.'];
  final step = RegExp(r'^[hv]-?\d+(\.\d+)?$');
  for (final (i, c) in conns.indexed) {
    if (c is! List || c.length < 3 || c.length > 4) {
      out.add('connections[$i] is not [from, to, colour, route].');
      continue;
    }
    for (final e in c.take(2)) {
      if (e is! String || !RegExp(r'^[^:]+:.+$').hasMatch(e)) {
        out.add('connections[$i]: "$e" is not id:pin.');
        continue;
      }
      final colon = e.indexOf(':');
      final id = e.substring(0, colon), pin = e.substring(colon + 1);
      if (id.startsWith(r'$')) continue;
      final part = byId[id];
      if (part == null) {
        out.add('connections[$i]: no part is called "$id".');
        continue;
      }
      final why = _pinProblem(part, pin);
      if (why != null) out.add('connections[$i]: $why');
    }
    if (c[2] is! String) out.add('connections[$i]: the colour is not text.');
    if (c.length == 4) {
      final route = c[3];
      if (route is! List) {
        out.add('connections[$i]: the route is not a list.');
      } else {
        var stars = 0;
        for (final s in route) {
          if (s == '*') {
            stars++;
          } else if (s is! String ||
              (!step.hasMatch(s) && !s.startsWith(r'$'))) {
            out.add('connections[$i]: "$s" is not a route step.');
          }
        }
        if (stars > 1) out.add('connections[$i]: the route has two "*".');
      }
    }
  }
  if (json['serialMonitor'] != null && json['serialMonitor'] is! Map) {
    out.add('serialMonitor is not an object.');
  }
  return out;
}

/// Why [pin] is not a pin of [part], for a type this simulator maps.
String? _pinProblem(Map part, String pin) {
  final type = '${part['type']}';
  final id = '${part['id']}';
  if (diagramBoardByType[type] case final bt?) {
    final spec = bt.board == null ? null : boardById(bt.board!);
    if (spec == null) return null;
    return _boardPinIn(bt, spec, pin) == null
        ? '$id ($type) has no pin "$pin".'
        : null;
  }
  if (diagramBreadboardByType[type] case final b?) {
    return _holeIn(pin, breadboardColumns[b.size]!) == null
        ? '$id ($type) has no hole "$pin".'
        : null;
  }
  final rows = diagramRowsOf(type);
  if (rows.isEmpty) return null;
  final pins = {for (final r in rows) ...r.formatPins};
  if (pins.isEmpty) return null;
  return pins.contains(pin) ? null : '$id ($type) has no pin "$pin".';
}
