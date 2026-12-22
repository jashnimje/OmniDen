/// The workbench document: the board and each part placed on a 0.1 inch
/// grid or seated in breadboard holes, and each wire with its two ends,
/// bends and colour. The nets are worked out from the wire ends, the seated
/// pins and the breadboard's strips, so the drawing and the electrical
/// model cannot disagree.
library;

import '../boards/boards.dart';
import '../circuit/circuit.dart';
import '../parts/catalog.dart';
import '../parts/part.dart';
import 'geometry.dart';

/// Something wrong with an edit or a document, in plain words.
class BenchError implements Exception {
  BenchError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One end of a wire: a part pin, a board pin or a breadboard hole.
sealed class WireEnd {
  const WireEnd();

  /// Reads `led1.anode`, `board.D9` or `e12`.
  static WireEnd? tryParse(String text) {
    final t = text.trim();
    final ref = PinRef.tryParse(t);
    if (ref != null) {
      return ref.isBoard ? BoardEnd(ref.pin) : PinEnd(ref.owner, ref.pin);
    }
    return Breadboard.parseHole(t) == null ? null : HoleEnd(t.toLowerCase());
  }

  static WireEnd parse(String text) =>
      tryParse(text) ??
      (throw BenchError(
        'A wire end is a part pin (led1.anode), a board pin (board.D9) or '
        'a hole (e12), not "$text".',
      ));

  /// As the file writes it.
  String get text;

  @override
  String toString() => text;
}

final class PinEnd extends WireEnd {
  const PinEnd(this.part, this.pin);

  final String part;

  /// The pin's own name in its kind, such as `anode`.
  final String pin;

  @override
  String get text => '$part.$pin';

  @override
  bool operator ==(Object other) =>
      other is PinEnd && other.part == part && other.pin == pin;

  @override
  int get hashCode => Object.hash(part, pin);
}

final class BoardEnd extends WireEnd {
  const BoardEnd(this.pin);

  /// As printed on the board, or any name the board resolves: `D9`, `GND`.
  final String pin;

  @override
  String get text => 'board.$pin';

  @override
  bool operator ==(Object other) =>
      other is BoardEnd && other.pin.toUpperCase() == pin.toUpperCase();

  @override
  int get hashCode => pin.toUpperCase().hashCode;
}

final class HoleEnd extends WireEnd {
  const HoleEnd(this.hole);

  final String hole;

  @override
  String get text => hole;

  @override
  bool operator ==(Object other) => other is HoleEnd && other.hole == hole;

  @override
  int get hashCode => hole.hashCode;
}

/// A part on the bench. Its pins sit in a row along its own x axis
/// ([Footprint]), turned [rot] degrees clockwise about [at], with the pin
/// order mirrored when [flip] is set. A pin is seated when it lands on a
/// breadboard hole.
class BenchPart {
  const BenchPart({
    required this.id,
    required this.kind,
    this.props = const {},
    this.label,
    this.at = GridPoint.zero,
    this.rot = 0,
    this.flip = false,
    this.span,
    this.layer = Layering.none,
  });

  /// Reads the exact form [toState] writes.
  factory BenchPart.fromState(Map<String, Object?> j) => BenchPart(
    layer: Layering.read(j),
    id: j['id'] as String,
    kind: j['kind'] as String,
    props: {...(j['props'] as Map? ?? const {}).cast<String, Object?>()},
    label: j['label'] as String?,
    at: GridPoint.tryParse(j['at']) ?? GridPoint.zero,
    rot: (j['rot'] as int?) ?? 0,
    flip: j['flip'] == true,
    span: j['span'] as int?,
  );

  final String id;
  final String kind;
  final Map<String, Object?> props;
  final String? label;

  /// Where the start of the pin row is.
  final GridPoint at;
  final int rot;
  final bool flip;

  /// How many holes a two-pin part's legs reach across; its kind's default
  /// when null.
  final int? span;

  /// Hidden, locked, turned off, and its group.
  final Layering layer;

  PartKind get partKind => partKindById[kind]!;

  Footprint get footprint => footprintOf(partKind, span: span);

  /// Where each pin is, by its name in the kind.
  Map<String, GridPoint> get pins {
    final fp = footprint;
    return {
      for (final (i, d) in partKind.pins.indexed)
        d.name:
            at +
            GridPoint(
              flip ? fp.length - fp.offsets[i] : fp.offsets[i],
              fp.rows?[i] ?? 0,
            ).rotated(rot),
    };
  }

  BenchPart copyWith({
    Map<String, Object?>? props,
    String? label,
    bool clearLabel = false,
    GridPoint? at,
    int? rot,
    bool? flip,
    int? span,
    bool clearSpan = false,
    String? id,
    Layering? layer,
  }) => BenchPart(
    layer: layer ?? this.layer,
    id: id ?? this.id,
    kind: kind,
    props: props ?? this.props,
    label: clearLabel ? null : label ?? this.label,
    at: at ?? this.at,
    rot: rot ?? this.rot,
    flip: flip ?? this.flip,
    span: clearSpan ? null : span ?? this.span,
  );

  /// Everything about the part, exactly, for the edit history.
  Map<String, Object?> toState() => {
    'id': id,
    'kind': kind,
    if (props.isNotEmpty) 'props': props,
    'label': ?label,
    'at': at.toJson(),
    if (rot != 0) 'rot': rot,
    if (flip) 'flip': true,
    'span': ?span,
    ...layer.toJson(),
  };
}

/// A wire from [from] to [to] through [bends].
class BenchWire {
  const BenchWire({
    required this.id,
    required this.from,
    required this.to,
    this.bends = const [],
    required this.color,
    this.label,
    this.layer = Layering.none,
  });

  factory BenchWire.fromState(Map<String, Object?> j) => BenchWire(
    label: j['label'] as String?,
    layer: Layering.read(j),
    id: j['id'] as String,
    from: WireEnd.parse(j['from'] as String),
    to: WireEnd.parse(j['to'] as String),
    bends: [
      for (final b in (j['bends'] as List? ?? const [])) GridPoint.tryParse(b)!,
    ],
    color: j['color'] as String,
  );

  final String id;
  final WireEnd from;
  final WireEnd to;
  final List<GridPoint> bends;
  final String color;

  /// What the learner calls it, when they named it.
  final String? label;

  /// Hidden, locked, turned off, and its group.
  final Layering layer;

  List<WireEnd> get ends => [from, to];

  BenchWire copyWith({
    WireEnd? from,
    WireEnd? to,
    List<GridPoint>? bends,
    String? color,
    String? id,
    String? label,
    bool clearLabel = false,
    Layering? layer,
  }) => BenchWire(
    label: clearLabel ? null : label ?? this.label,
    layer: layer ?? this.layer,
    id: id ?? this.id,
    from: from ?? this.from,
    to: to ?? this.to,
    bends: bends ?? this.bends,
    color: color ?? this.color,
  );

  Map<String, Object?> toState() => {
    'id': id,
    'from': from.text,
    'to': to.text,
    if (bends.isNotEmpty) 'bends': [for (final b in bends) b.toJson()],
    'color': color,
    'label': ?label,
    ...layer.toJson(),
  };
}

/// The colours a wire can have. A new wire is black on ground, red on a
/// supply, and otherwise the next of [signalWireColours].
const wireColours = [
  'black',
  'red',
  'yellow',
  'green',
  'blue',
  'orange',
  'purple',
  'white',
  'brown',
  'grey',
];

/// The colours signal wires take in turn.
const signalWireColours = [
  'yellow',
  'green',
  'blue',
  'orange',
  'purple',
  'white',
];

/// The board's size on the grid: its header pins sit one step in from
/// each side, from four steps below its top.
const benchBoardWidth = 11;
const benchBoardHeaderTop = 4;

/// The board's height on the grid, from its header's longer side.
int benchBoardHeight(BoardSpec board) =>
    benchBoardHeaderTop + (board.header.length + 1) ~/ 2 + 2;

/// One net worked out from the drawing.
class BenchNet {
  BenchNet(this.pins, {this.name, this.root = ''});

  /// The union-find root, to tell which net a hole or pin is on.
  final String root;

  /// Board pins first, then part pins in the order the parts are listed.
  final List<PinRef> pins;
  final String? name;
}

/// The workbench document. Edits change it in place, each through a
/// recorded change (see `edits.dart`), so every one can be undone exactly.
class BenchDoc {
  BenchDoc({
    required this.board,
    this.title,
    this.breadboard = 'half',
    this.rails,
    this.boardSide = 'left',
    GridPoint? boardAt,
    List<BenchPart>? parts,
    List<BenchWire>? wires,
    Map<String, String>? netNames,
    this.boardLayer = Layering.none,
    this.breadboardLayer = Layering.none,
    this.network,
    this.diagram,
  }) : boardAt = boardAt ?? defaultBoardAt(board, breadboard, boardSide),
       parts = parts ?? [],
       wires = wires ?? [],
       netNames = netNames ?? {};

  String board;
  String? title;
  String breadboard;

  /// `split` or `continuous` for a full breadboard's rails, or null for
  /// the default ([defaultRails]).
  String? rails;

  /// The layout hint the document was made with: left, top or right.
  String boardSide;

  /// The board's top left corner.
  GridPoint boardAt;

  /// Whether the board and the breadboard are hidden or locked.
  Layering boardLayer;
  Layering breadboardLayer;

  /// The circuit's simulated network, kept as it is through every edit.
  NetworkSpec? network;

  /// What a `diagram.json` import brought that this document has no field
  /// for, kept so an export writes it back (`diagram_json.dart`). Null for
  /// a document made here.
  Map<String, Object?>? diagram;

  /// The layering of item [id]: a part, a wire, `board` or `breadboard`.
  Layering? layerOf(String id) => switch (id) {
    'board' => boardLayer,
    'breadboard' => breadboardLayer,
    _ => part(id)?.layer ?? wire(id)?.layer,
  };

  /// The parts and wires in group [name], parts first.
  List<String> groupMembers(String name) => [
    for (final p in parts)
      if (p.layer.group == name) p.id,
    for (final w in wires)
      if (w.layer.group == name) w.id,
  ];
  final List<BenchPart> parts;
  final List<BenchWire> wires;

  /// Names for nets, by a pin on each (`r1.b` -> `led`), kept from the
  /// file so a named net stays named.
  final Map<String, String> netNames;

  BoardSpec get boardSpec =>
      boardById(board) ?? (throw BenchError('Unknown board "$board".'));

  Breadboard get bb => Breadboard(breadboard, rails: rails);

  /// Where the board goes by default beside a breadboard.
  static GridPoint defaultBoardAt(String board, String size, String side) {
    final spec = boardById(board);
    final h = spec == null ? 20 : benchBoardHeight(spec);
    final columns = breadboardColumns[size] ?? 30;
    if (columns == 0) return GridPoint.zero;
    final y = ((columns - h) / 2).floor();
    return switch (side) {
      'right' => GridPoint(Breadboard.right + 5, y),
      'top' => GridPoint(3, Breadboard.left - 5 - h),
      _ => GridPoint(Breadboard.left - 5 - benchBoardWidth, y),
    };
  }

  BenchPart? part(String id) => parts.where((p) => p.id == id).firstOrNull;
  BenchWire? wire(String id) => wires.where((w) => w.id == id).firstOrNull;

  BenchPart partOrThrow(String id) =>
      part(id) ?? (throw BenchError('No part is called "$id".'));
  BenchWire wireOrThrow(String id) =>
      wire(id) ?? (throw BenchError('No wire is called "$id".'));

  /// The pin [name] of [partId] as its kind names it, or an error.
  String pinName(String partId, String name) {
    final p = partOrThrow(partId);
    final def = p.partKind.pin(name);
    if (def == null) {
      throw BenchError(
        '${p.partKind.name} has no pin "$name". Its pins: '
        '${p.partKind.pins.map((d) => d.name).join(', ')}.',
      );
    }
    return def.name;
  }

  /// Every lead in a hole: the hole it is in, by who holds it. A hole holds
  /// one lead; a second lead pushed into it is not in it ([conflicts]).
  ({
    Map<String, String> seated,
    Map<String, String> holders,
    Set<String> conflicts,
  })
  get holeUse {
    final seated = <String, String>{};
    final holders = <String, String>{};
    final conflicts = <String>{};
    final b = bb;
    if (b.present) {
      for (final p in parts) {
        for (final MapEntry(key: pin, value: at) in p.pins.entries) {
          final hole = b.holeAt(at);
          if (hole == null) continue;
          final who = '${p.id}.$pin';
          if (holders.containsKey(hole)) {
            conflicts.add(who);
            continue;
          }
          holders[hole] = who;
          seated[who] = hole;
        }
      }
    }
    for (final w in wires) {
      for (final (i, e) in w.ends.indexed) {
        if (e is! HoleEnd) continue;
        final who = '${w.id}.${i == 0 ? 'from' : 'to'}';
        if (!b.has(e.hole) || holders.containsKey(e.hole)) {
          conflicts.add(who);
          continue;
        }
        holders[e.hole] = who;
      }
    }
    return (seated: seated, holders: holders, conflicts: conflicts);
  }

  /// The hole each pin of [p] is seated in, or null for an open pin.
  Map<String, String?> seatsOf(BenchPart p) {
    final use = holeUse.seated;
    return {for (final pin in p.pins.keys) pin: use['${p.id}.$pin']};
  }

  /// Whether nothing holds [hole].
  bool holeFree(String hole) =>
      bb.has(hole) && !holeUse.holders.containsKey(hole);

  /// The part pins (`led1.anode`) with a wire on them.
  Set<String> get wiredPins => {
    for (final w in wires)
      for (final e in w.ends)
        if (e is PinEnd) e.text,
  };

  /// Each part pin as seated (in a hole), wired, or open (neither).
  Map<String, PinState> get pinStates {
    final use = holeUse;
    final wired = wiredPins;
    return {
      for (final p in parts)
        for (final pin in p.pins.keys)
          '${p.id}.$pin': switch ('${p.id}.$pin') {
            final k when use.conflicts.contains(k) => PinState.clash,
            final k when use.seated.containsKey(k) => PinState.seated,
            final k when wired.contains(k) => PinState.wired,
            _ => PinState.open,
          },
    };
  }

  /// The nets the drawing makes: union-find over each wire's two ends,
  /// each seated pin and its hole, and each breadboard strip. A net is
  /// two or more pins; a pin on its own is in none.
  List<BenchNet> nets() => _solve().nets;

  /// The net [end] is on, or null when it joins nothing.
  BenchNet? netOf(WireEnd end) {
    final s = _solve();
    final root = s.rootOf(_endKey(end));
    if (root == null) return null;
    return s.nets.where((n) => n.root == root).firstOrNull;
  }

  /// Every hole electrically joined to [end]: its own strip, and every
  /// strip a wire, a lead or a board pin joins to it, across the whole
  /// net. A free hole alone is joined to its strip.
  Set<String> holesJoinedTo(WireEnd end) {
    final b = bb;
    if (!b.present) return const {};
    final s = _solve();
    final own = end is HoleEnd && b.has(end.hole) ? b.stripOf(end.hole) : null;
    final root =
        s.rootOf(_endKey(end)) ?? (own == null ? null : s.rootOf('s:$own'));
    final strips = <String, String?>{};
    return {
      if (own != null) ...b.holesOf(own),
      if (root != null)
        for (final h in b.holes)
          if (strips.putIfAbsent(
                b.stripOf(h),
                () => s.rootOf('s:${b.stripOf(h)}'),
              ) ==
              root)
            h,
    };
  }

  /// Which joined group each held strip's holes are in, numbered in the
  /// order the holes come, for drawing every net in a colour of its own.
  /// A strip nothing is in is left out.
  Map<String, int> holeNets() {
    final b = bb;
    if (!b.present) return const {};
    final s = _solve();
    final index = <String, int>{};
    final strips = <String, int?>{};
    final out = <String, int>{};
    for (final h in b.holes) {
      final strip = b.stripOf(h);
      final n = strips.putIfAbsent(strip, () {
        final root = s.rootOf('s:$strip');
        return root == null
            ? null
            : index.putIfAbsent(root, () => index.length);
      });
      if (n != null) out[h] = n;
    }
    return out;
  }

  /// Every part pin and board pin joined to [end], itself included, even
  /// when nothing else is (a board pin wired only to an empty rail).
  List<PinRef> pinsJoinedTo(WireEnd end) {
    final s = _solve();
    final own = switch (end) {
      HoleEnd(:final hole) when bb.has(hole) => s.rootOf(
        's:${bb.stripOf(hole)}',
      ),
      _ => null,
    };
    final root = s.rootOf(_endKey(end)) ?? own;
    if (root == null) return const [];
    return [
      for (final MapEntry(key: k, value: pin) in s.ends.entries)
        if (s.rootOf(k) == root) pin,
    ];
  }

  String _endKey(WireEnd e) => switch (e) {
    PinEnd(:final part, :final pin) => 'p:$part.$pin',
    HoleEnd(:final hole) => 'h:$hole',
    BoardEnd(:final pin) => boardKey(boardSpec, pin),
  };

  _Solved _solve() {
    final b = bb;
    final parent = <String, String>{};
    String find(String k) {
      parent.putIfAbsent(k, () => k);
      var r = k;
      while (parent[r] != r) {
        r = parent[r]!;
      }
      var x = k;
      while (parent[x] != r) {
        final next = parent[x]!;
        parent[x] = r;
        x = next;
      }
      return r;
    }

    void join(String a, String c) {
      final ra = find(a), rc = find(c);
      if (ra != rc) parent[ra] = rc;
    }

    final boardNames = <String, String>{};
    final use = holeUse;
    // A part or a wire turned off joins nothing, though its legs and ends
    // still fill their holes.
    final off = {
      for (final p in parts)
        if (p.layer.disabled) p.id,
    };
    for (final MapEntry(key: who, value: hole) in use.seated.entries) {
      if (off.contains(who.split('.').first)) continue;
      join('p:$who', 'h:$hole');
    }
    for (final w in wires) {
      if (w.layer.disabled) continue;
      if (w.ends.any((e) => e is PinEnd && off.contains(e.part))) continue;
      final keys = <String>[];
      for (final (i, e) in w.ends.indexed) {
        // A wire end that is not really in its hole joins nothing there.
        if (e is HoleEnd &&
            use.conflicts.contains('${w.id}.${i == 0 ? 'from' : 'to'}')) {
          continue;
        }
        final k = _endKey(e);
        if (e is BoardEnd) boardNames.putIfAbsent(k, () => e.pin);
        keys.add(k);
        find(k);
      }
      if (keys.length == 2) join(keys[0], keys[1]);
    }
    for (final MapEntry(key: hole, value: who) in use.holders.entries) {
      final owner = who.split('.').first;
      if (off.contains(owner) || wire(owner)?.layer.disabled == true) continue;
      join('h:$hole', 's:${b.stripOf(hole)}');
    }
    final groups = <String, List<String>>{};
    final order = <String>[
      for (final k in boardNames.keys) k,
      for (final p in parts)
        if (!off.contains(p.id))
          for (final pin in p.partKind.pins) 'p:${p.id}.${pin.name}',
    ];
    for (final k in order) {
      groups.putIfAbsent(find(k), () => []).add(k);
    }
    final out = <BenchNet>[];
    for (final MapEntry(key: root, value: members) in groups.entries) {
      if (members.length < 2) continue;
      final pins = [
        for (final k in members)
          if (k.startsWith('b:'))
            PinRef('board', boardNames[k]!)
          else
            PinRef.tryParse(k.substring(2))!,
      ];
      String? name;
      for (final p in pins) {
        name ??= netNames['$p'];
      }
      out.add(BenchNet(pins, name: name, root: root));
    }
    final ends = <String, PinRef>{
      for (final k in order)
        k: k.startsWith('b:')
            ? PinRef('board', boardNames[k]!)
            : PinRef.tryParse(k.substring(2))!,
    };
    return _Solved(out, (k) => parent.containsKey(k) ? find(k) : null, ends);
  }

  /// The circuit the simulator runs, with the nets worked out from the
  /// drawing and the document's own keys, ready to save.
  Circuit toCircuit() {
    final use = holeUse;
    return Circuit(
      board: board,
      title: title,
      layout: Layout(
        breadboard: breadboard,
        rails: rails,
        board: boardSide,
        boardAt: (boardAt.x, boardAt.y),
        boardLayering: boardLayer,
        breadboardLayering: breadboardLayer,
      ),
      parts: [
        for (final p in parts)
          () {
            final pins = p.pins.keys.toList();
            final seated = [for (final pin in pins) use.seated['${p.id}.$pin']];
            final allSeated = pins.isNotEmpty && seated.every((h) => h != null);
            return PartSpec(
              id: p.id,
              kind: p.kind,
              props: {...p.props},
              label: p.label,
              seat: allSeated
                  ? {for (final (i, pin) in pins.indexed) pin: seated[i]!}
                  : null,
              at: allSeated ? null : (p.at.x, p.at.y),
              rot: allSeated ? null : p.rot,
              flip: p.flip ? true : null,
              span: allSeated ? null : p.span,
              layering: p.layer,
            );
          }(),
      ],
      nets: [for (final n in nets()) NetSpec(n.pins, name: n.name)],
      wires: [
        for (final w in wires)
          WireSpec(
            id: w.id,
            from: w.from.text,
            to: w.to.text,
            bends: [for (final b in w.bends) (b.x, b.y)],
            color: w.color,
            label: w.label,
            layering: w.layer,
          ),
      ],
      network: network,
    );
  }

  /// Everything, exactly, for the edit history and tests.
  Map<String, Object?> toState() => {
    'board': board,
    'title': ?title,
    'breadboard': breadboard,
    'rails': ?rails,
    'boardSide': boardSide,
    'boardAt': boardAt.toJson(),
    if (!boardLayer.isNone) 'boardLayer': boardLayer.toJson(),
    if (!breadboardLayer.isNone) 'breadboardLayer': breadboardLayer.toJson(),
    'parts': [for (final p in parts) p.toState()],
    'wires': [for (final w in wires) w.toState()],
    if (netNames.isNotEmpty)
      'netNames': {
        for (final k in netNames.keys.toList()..sort()) k: netNames[k],
      },
    if (network != null) 'network': network!.toJson(),
    'diagram': ?diagram,
  };

  factory BenchDoc.fromState(Map<String, Object?> j) => BenchDoc(
    board: j['board'] as String,
    title: j['title'] as String?,
    breadboard: j['breadboard'] as String,
    rails: j['rails'] as String?,
    boardSide: (j['boardSide'] as String?) ?? 'left',
    boardAt: GridPoint.tryParse(j['boardAt']),
    boardLayer: Layering.read(j['boardLayer'] as Map? ?? const {}),
    breadboardLayer: Layering.read(j['breadboardLayer'] as Map? ?? const {}),
    network: readNetworkSpec(j['network'], []),
    diagram: (j['diagram'] as Map?)?.cast<String, Object?>(),
    parts: [
      for (final p in (j['parts'] as List? ?? const []))
        BenchPart.fromState((p as Map).cast<String, Object?>()),
    ],
    wires: [
      for (final w in (j['wires'] as List? ?? const []))
        BenchWire.fromState((w as Map).cast<String, Object?>()),
    ],
    netNames: {
      ...(j['netNames'] as Map? ?? const {}).map(
        (k, v) => MapEntry('$k', '$v'),
      ),
    },
  );

  BenchDoc copy() => BenchDoc.fromState(toState());

  /// The meta fields, for an edit that changes them.
  Map<String, Object?> metaState() => {
    'board': board,
    'title': ?title,
    'breadboard': breadboard,
    'rails': ?rails,
    'boardSide': boardSide,
    'boardAt': boardAt.toJson(),
    if (!boardLayer.isNone) 'boardLayer': boardLayer.toJson(),
    if (!breadboardLayer.isNone) 'breadboardLayer': breadboardLayer.toJson(),
  };

  void setMeta(Map<String, Object?> m) {
    board = m['board'] as String;
    title = m['title'] as String?;
    breadboard = m['breadboard'] as String;
    rails = m['rails'] as String?;
    boardSide = (m['boardSide'] as String?) ?? 'left';
    boardAt = GridPoint.tryParse(m['boardAt'])!;
    boardLayer = Layering.read(m['boardLayer'] as Map? ?? const {});
    breadboardLayer = Layering.read(m['breadboardLayer'] as Map? ?? const {});
  }
}

class _Solved {
  _Solved(this.nets, this.rootOf, this.ends);

  final List<BenchNet> nets;

  /// Every part pin and board pin a wire reaches, by its key.
  final Map<String, PinRef> ends;
  final String? Function(String key) rootOf;
}

/// How a part pin is joined: in a hole, by a wire, or neither. A clash is
/// a pin pushed into a hole another lead already holds, so it is not in it.
enum PinState { seated, wired, open, clash }

/// The union-find key of a board pin: its GPIO, its supply rail, or its
/// label for a pin the simulator does not model.
String boardKey(BoardSpec board, String pin) {
  final r = board.resolve(pin);
  if (r == null) {
    throw BenchError('${board.name} has no pin "$pin".');
  }
  if (r.gpio != null) return 'b:gpio:${r.gpio}';
  if (r.rail != null) return 'b:rail:${r.rail!.name}';
  return 'b:x:${r.unmodelled!.toUpperCase()}';
}

/// The groups of joined pins a circuit's nets make, as union-find keys
/// (`b:gpio:9`, `p:led1.anode`), each of two or more. Two circuits with the
/// same groups are wired the same, whichever way they were written.
Set<Set<String>> connectivityOf(Circuit c) {
  final board = boardById(c.board)!;
  final parent = <String, String>{};
  String find(String k) {
    parent.putIfAbsent(k, () => k);
    var r = k;
    while (parent[r] != r) {
      r = parent[r]!;
    }
    return r;
  }

  String keyOf(PinRef ref) {
    if (ref.isBoard) return boardKey(board, ref.pin);
    final kind = partKindById[c.part(ref.owner)!.kind]!;
    return 'p:${ref.owner}.${kind.pin(ref.pin)!.name}';
  }

  for (final n in c.nets) {
    final keys = [for (final p in n.pins) keyOf(p)];
    for (final k in keys) {
      find(k);
    }
    for (var i = 1; i < keys.length; i++) {
      final a = find(keys[i]), b = find(keys[0]);
      if (a != b) parent[a] = b;
    }
  }
  final groups = <String, Set<String>>{};
  for (final k in parent.keys) {
    groups.putIfAbsent(find(k), () => {}).add(k);
  }
  return {
    for (final g in groups.values)
      if (g.length > 1) g,
  };
}
