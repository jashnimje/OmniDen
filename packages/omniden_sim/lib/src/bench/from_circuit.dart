/// Turns a circuit file into the workbench document. A workbench file keeps
/// its seats, places and wires. A file that gives only nets and layout hints
/// is laid out: each part seated where its hint says when that keeps the
/// nets apart, or in the next free strips when it does not, and wires added
/// until the drawing joins exactly what the nets join.
library;

import 'dart:math';

import '../boards/boards.dart';
import '../circuit/circuit.dart';
import '../parts/catalog.dart';
import '../parts/part.dart';
import 'document.dart';
import 'geometry.dart';

/// The document for [c]. Problems with a workbench file's seats, places
/// and wire ends go into [issues] as errors.
BenchDoc benchFromCircuit(Circuit c, {List<CircuitIssue>? issues}) {
  final out = issues ?? [];
  return c.isBench ? _fromBench(c, out) : layoutFromNets(c);
}

/// The place for a part whose pins are seated in [seat]: where its pin row
/// starts, its turn and its span. [seat] names a hole for every pin.
({GridPoint at, int rot, int? span}) placeForSeat(
  PartKind kind,
  Map<String, String> seat,
  Breadboard bb, {
  bool flip = false,
}) {
  final points = <GridPoint>[];
  for (final d in kind.pins) {
    final hole = seat[d.name];
    if (hole == null) {
      throw BenchError('${kind.name} needs a hole for its ${d.name} pin.');
    }
    final p = bb.point(hole);
    if (p == null) {
      throw BenchError(
        '"$hole" is not a hole on a ${bb.size} breadboard: a row a to j, or '
        'w to z for the rails, and a column 1 to ${bb.columns}.',
      );
    }
    points.add(p);
  }
  // A DIP chip's row runs from pin 1 to pin n/2; the other row comes back
  // beside it.
  final dip = dipKinds.contains(kind.id) && points.length >= 4;
  final first = points.first;
  final last = dip ? points[points.length ~/ 2 - 1] : points.last;
  // A part with one pin (a touch pad) sits wherever its pin is.
  if (points.length == 1) return (at: first, rot: 0, span: null);
  final d = last - first;
  if (d == GridPoint.zero || (d.x != 0 && d.y != 0)) {
    throw BenchError(
      'The pins of a ${kind.name.toLowerCase()} go in a straight line of '
      'holes, along a row or down a column.',
    );
  }
  final len = max(d.x.abs(), d.y.abs());
  final unit = GridPoint(d.x.sign, d.y.sign);
  // The direction the pin row runs, from the first pin to the last.
  final towards = flip ? GridPoint(-unit.x, -unit.y) : unit;
  final rot = switch ((towards.x, towards.y)) {
    (1, 0) => 0,
    (0, 1) => 90,
    (-1, 0) => 180,
    _ => 270,
  };
  final fp = footprintOf(kind, span: kind.pins.length == 2 ? len : null);
  if (fp.length != len) {
    throw BenchError(
      'A ${kind.name.toLowerCase()}\'s pins are ${fp.length} holes from '
      'first to last, not $len.',
    );
  }
  final at = flip ? last : first;
  final part = BenchPart(
    id: 'x',
    kind: kind.id,
    at: at,
    rot: rot,
    flip: flip,
    span: kind.pins.length == 2 && len != defaultSpan(kind.id) ? len : null,
  );
  for (final (i, def) in kind.pins.indexed) {
    if (part.pins[def.name] != points[i]) {
      throw BenchError(
        dip
            ? 'A ${kind.name.toLowerCase()} has two rows of pins three holes '
                  'apart: pins 1 to ${points.length ~/ 2} along one row and '
                  'the rest back along the other, across the centre channel, '
                  'so they do not fit those holes.'
            : 'A ${kind.name.toLowerCase()}\'s pins sit one hole apart in a '
                  'row, so they do not fit those holes.',
      );
    }
  }
  return (at: at, rot: rot, span: part.span);
}

BenchDoc _fromBench(Circuit c, List<CircuitIssue> issues) {
  void err(String path, String m) =>
      issues.add(CircuitIssue(IssueLevel.error, path, m));
  final layout = c.layout;
  final doc = BenchDoc(
    board: c.board,
    title: c.title,
    breadboard: layout?.breadboard ?? 'half',
    rails: layout?.rails,
    boardSide: layout?.board ?? 'left',
    boardAt: switch (layout?.boardAt) {
      (final x, final y) => GridPoint(x, y),
      null => null,
    },
    boardLayer: layout?.boardLayering ?? Layering.none,
    breadboardLayer: layout?.breadboardLayering ?? Layering.none,
    network: c.network,
  );
  final bb = doc.bb;
  final unplaced = <PartSpec>[];
  for (final (i, spec) in c.parts.indexed) {
    final kind = partKindById[spec.kind];
    if (kind == null) continue;
    final rot = spec.rot ?? 0;
    final flip = spec.flip ?? false;
    if (spec.seat case final seat?) {
      try {
        final pins = <String, String>{};
        for (final MapEntry(:key, :value) in seat.entries) {
          final def = kind.pin(key);
          if (def == null) {
            throw BenchError(
              '${kind.name} has no pin "$key". Its pins: '
              '${kind.pins.map((d) => d.name).join(', ')}.',
            );
          }
          pins[def.name] = value;
        }
        final place = placeForSeat(kind, pins, bb, flip: flip);
        doc.parts.add(
          BenchPart(
            id: spec.id,
            kind: spec.kind,
            props: {...spec.props},
            label: spec.label,
            layer: spec.layering,
            at: place.at,
            rot: place.rot,
            flip: flip,
            span: place.span,
          ),
        );
      } on BenchError catch (e) {
        err('parts[$i].seat', '${spec.id}: ${e.message}');
      }
    } else if (spec.at case (final x, final y)) {
      doc.parts.add(
        BenchPart(
          id: spec.id,
          kind: spec.kind,
          props: {...spec.props},
          label: spec.label,
          layer: spec.layering,
          at: GridPoint(x, y),
          rot: rot,
          flip: flip,
          span: spec.span,
        ),
      );
    } else {
      unplaced.add(spec);
      doc.parts.add(
        BenchPart(
          id: spec.id,
          kind: spec.kind,
          props: {...spec.props},
          label: spec.label,
          layer: spec.layering,
        ),
      );
    }
  }
  // A part with neither a seat nor a place goes where the layout would put
  // it, unwired.
  if (unplaced.isNotEmpty) {
    final placer = _Placer(doc, const {});
    final skip = {for (final p in unplaced) p.id};
    for (final MapEntry(key: who, value: hole) in doc.holeUse.seated.entries) {
      if (!skip.contains(who.split('.').first)) {
        placer.claimHole(hole, 'solo:$who');
      }
    }
    for (final spec in unplaced) {
      final i = doc.parts.indexWhere((p) => p.id == spec.id);
      doc.parts[i] = placer.place(doc.parts[i], spec.place);
    }
  }

  final board = doc.boardSpec;
  for (final (i, w) in (c.wires ?? const <WireSpec>[]).indexed) {
    final ends = <WireEnd>[];
    for (final (side, text) in [('from', w.from), ('to', w.to)]) {
      final end = WireEnd.tryParse(text);
      final why = end == null
          ? 'A wire end is a part pin (led1.anode), a board pin (board.D9) '
                'or a hole (e12), not "$text".'
          : _endProblem(doc, board, end);
      if (why != null) {
        err('wires[$i].$side', why);
        continue;
      }
      ends.add(switch (end!) {
        PinEnd(:final part, :final pin) => PinEnd(
          part,
          doc.part(part)!.partKind.pin(pin)!.name,
        ),
        final e => e,
      });
    }
    if (ends.length != 2) continue;
    doc.wires.add(
      BenchWire(
        id: w.id,
        from: ends[0],
        to: ends[1],
        bends: [for (final (x, y) in w.bends) GridPoint(x, y)],
        color: w.color ?? 'green',
        label: w.label,
        layer: w.layering,
      ),
    );
  }
  for (final n in c.nets) {
    if (n.name == null) continue;
    for (final p in n.pins) {
      doc.netNames.putIfAbsent(_pinLabel(doc, p), () => n.name!);
    }
  }
  return doc;
}

String _pinLabel(BenchDoc doc, PinRef p) {
  if (p.isBoard) return '$p';
  final def = doc.part(p.owner)?.partKind.pin(p.pin);
  return def == null ? '$p' : '${p.owner}.${def.name}';
}

/// Why [end] cannot be a wire end in [doc], or null when it can.
String? _endProblem(BenchDoc doc, BoardSpec board, WireEnd end) =>
    switch (end) {
      PinEnd(:final part, :final pin) => switch (doc.part(part)) {
        null => 'No part is called "$part".',
        final p when p.partKind.pin(pin) == null =>
          '${p.partKind.name} has no pin "$pin". Its pins: '
              '${p.partKind.pins.map((d) => d.name).join(', ')}.',
        _ => null,
      },
      BoardEnd(:final pin) =>
        board.resolve(pin) == null ? '${board.name} has no pin "$pin".' : null,
      HoleEnd(:final hole) =>
        doc.bb.has(hole)
            ? null
            : '"$hole" is not a hole on a ${doc.breadboard} breadboard.',
    };

// ------------------------------------------------------------- the layout

/// Which group of joined pins each part pin is in, by the circuit's nets.
/// A pin in no net has a group of its own.
class _Groups {
  _Groups(Circuit c, BoardSpec board) {
    String keyOf(PinRef ref) {
      if (ref.isBoard) return boardKey(board, ref.pin);
      final kind = partKindById[c.part(ref.owner)!.kind]!;
      return 'p:${ref.owner}.${kind.pin(ref.pin)!.name}';
    }

    for (final n in c.nets) {
      final keys = [for (final p in n.pins) keyOf(p)];
      for (final (i, k) in keys.indexed) {
        if (!_parent.containsKey(k)) order.add(k);
        _find(k);
        if (i > 0) _join(k, keys[0]);
      }
      for (final (i, p) in n.pins.indexed) {
        if (p.isBoard) boardNames.putIfAbsent(keys[i], () => p.pin);
      }
      if (n.color != null && keys.isNotEmpty) {
        colourHints.putIfAbsent(keys.first, () => n.color!);
      }
    }
  }

  final _parent = <String, String>{};

  /// Every key in the order the nets first name it.
  final order = <String>[];
  final boardNames = <String, String>{};
  final colourHints = <String, String>{};

  String _find(String k) {
    _parent.putIfAbsent(k, () => k);
    var r = k;
    while (_parent[r] != r) {
      r = _parent[r]!;
    }
    return r;
  }

  void _join(String a, String b) {
    final ra = _find(a), rb = _find(b);
    if (ra != rb) _parent[ra] = rb;
  }

  /// The group of [key]: its root, or the key itself for a pin in no net.
  String of(String key) => _parent.containsKey(key) ? _find(key) : 'solo:$key';

  String? colourOf(String group) {
    for (final MapEntry(:key, :value) in colourHints.entries) {
      if (_find(key) == group) return value;
    }
    return null;
  }
}

/// Seats parts on the breadboard one at a time, keeping each strip to one
/// group of joined pins.
class _Placer {
  _Placer(this.doc, this.groupOfPin);

  final BenchDoc doc;

  /// The group each part pin is in (`led1.anode` -> group); a pin not
  /// listed is a group of its own.
  final Map<String, String> groupOfPin;

  /// Which group holds each strip, and which holes are taken.
  final stripOwner = <String, String>{};
  final taken = <String>{};
  int _cursor = 2;
  int _offRow = 0;
  int _offX = 0;

  Breadboard get bb => doc.bb;

  String _group(String part, String pin) =>
      groupOfPin['$part.$pin'] ?? 'solo:$part.$pin';

  /// Whether [part] fits with each pin in a free hole, no strip shared
  /// with another group, and none of its own pins of different groups in
  /// one strip.
  bool _fits(BenchPart part) {
    if (!bb.present) return false;
    final claims = <String, String>{};
    for (final MapEntry(key: pin, value: at) in part.pins.entries) {
      final hole = bb.holeAt(at);
      if (hole == null || taken.contains(hole)) return false;
      final strip = bb.stripOf(hole);
      final g = _group(part.id, pin);
      final owner = stripOwner[strip] ?? claims[strip];
      if (owner != null && owner != g) return false;
      claims[strip] = g;
    }
    return true;
  }

  void _claim(BenchPart part) {
    for (final MapEntry(key: pin, value: at) in part.pins.entries) {
      final hole = bb.holeAt(at)!;
      taken.add(hole);
      stripOwner[bb.stripOf(hole)] = _group(part.id, pin);
    }
  }

  /// Seats a strip-holder that is not a part, such as a wire end.
  void claimHole(String hole, String group) {
    taken.add(hole);
    stripOwner.putIfAbsent(bb.stripOf(hole), () => group);
  }

  /// The part where its hint puts it when that fits, else in the next free
  /// strips, else off the breadboard.
  BenchPart place(BenchPart part, Placement? hint) {
    final kind = part.partKind;
    final span = kind.pins.length == 2 ? (hint?.span ?? part.span) : null;
    final base = part.copyWith(
      span: span == null || span == defaultSpan(kind.id) ? null : span,
      clearSpan: span == null || span == defaultSpan(kind.id),
    );
    // A part with one pin (a touch pad) has no way round, so it is never
    // turned: its seat gives no turn back, and the document stays the same
    // when it is saved and read again.
    if (kind.pins.length == 1) {
      final hole = hint?.hole;
      final holes = [
        if (hole != null && bb.has(hole)) hole,
        for (var col = _cursor; col <= bb.columns; col++)
          for (final row in ['e', 'f', 'd', 'g']) '$row$col',
      ];
      for (final h in holes) {
        final at = bb.point(h);
        if (at == null) continue;
        final p = base.copyWith(at: at, rot: 0, flip: false);
        if (_fits(p)) {
          _claim(p);
          if (h != hole) _cursor = max(_cursor, at.y + 3);
          return p;
        }
      }
      return _off(base).copyWith(rot: 0);
    }
    final hole = hint?.hole;
    if (hole != null && bb.has(hole)) {
      final at = bb.point(hole)!;
      // The hint first, then the other ways round from the same hole.
      final orient = hint!.orient;
      for (final rot in [_rotOf(orient), 90, 0, 270, 180]) {
        final p = base.copyWith(at: at, rot: rot, flip: false);
        if (_fits(p)) {
          _claim(p);
          return p;
        }
      }
    }
    if (hole == null && offBoardKinds.contains(kind.id)) return _off(base);
    // Down the left half's row e, then the right half's row f, a column
    // apart.
    for (var col = _cursor; col <= bb.columns; col++) {
      for (final (row, rot) in [('e', 90), ('f', 90), ('d', 90), ('g', 90)]) {
        final at = bb.point('$row$col');
        if (at == null) continue;
        final p = base.copyWith(at: at, rot: rot, flip: false);
        if (_fits(p)) {
          _claim(p);
          final last = p.pins.values.map((g) => g.y + 1).reduce(max);
          _cursor = max(_cursor, last + 2);
          return p;
        }
      }
    }
    return _off(base);
  }

  /// As the format reads a breadboard: right and left run along a row
  /// through the columns, down and up across the rows. Columns are drawn
  /// down the grid and rows across it.
  static int _rotOf(String orient) => switch (orient) {
    'down' => 0,
    'up' => 180,
    'left' => 270,
    _ => 90,
  };

  /// Off the breadboard, under everything, its pins down its left side.
  BenchPart _off(BenchPart part) {
    final fp = part.footprint;
    final board = doc.boardSpec;
    final boardBottom = doc.boardAt.y + benchBoardHeight(board);
    final top = bb.present ? max(bb.bottom, boardBottom) + 4 : doc.boardAt.y;
    final left = bb.present
        ? doc.boardAt.x + 1
        : doc.boardAt.x + benchBoardWidth + 6;
    final GridPoint at;
    if (bb.present) {
      at = GridPoint(left + _offX, top + _offRow);
      _offX += fp.across + 4;
      if (_offX > 40) {
        _offX = 0;
        _offRow += 10;
      }
    } else {
      at = GridPoint(left, top + _offRow);
      _offRow += max(fp.along, fp.length + 1) + 3;
    }
    return part.copyWith(at: at, rot: 90, flip: false);
  }
}

/// The document for a circuit that gives only nets and layout hints: the
/// board beside a breadboard, each part seated or hung off it, and wires
/// until the drawing joins what the nets join and nothing more.
BenchDoc layoutFromNets(Circuit c) {
  final board = boardById(c.board)!;
  final groups = _Groups(c, board);
  var size = c.layout?.breadboard;
  final onBoard = [
    for (final p in c.parts)
      if (p.place?.hole != null || !offBoardKinds.contains(p.kind)) p,
  ];
  if (size == null) {
    // With no size asked for, the smallest breadboard the parts fit on.
    var needed = 2;
    for (final p in onBoard) {
      final kind = partKindById[p.kind]!;
      final hole = p.place?.hole;
      if (hole != null) {
        needed = max(needed, int.parse(hole.substring(1)) + kind.pins.length);
      } else {
        needed += footprintOf(kind, span: p.place?.span).length + 2;
      }
    }
    size = onBoard.isEmpty
        ? 'none'
        : (needed <= 17 ? 'mini' : (needed <= 30 ? 'half' : 'full'));
  }
  final doc = BenchDoc(
    board: c.board,
    title: c.title,
    breadboard: size,
    rails: c.layout?.rails,
    boardSide: c.layout?.board ?? 'left',
    network: c.network,
  );
  final groupOfPin = <String, String>{};
  for (final p in c.parts) {
    final kind = partKindById[p.kind]!;
    for (final d in kind.pins) {
      groupOfPin['${p.id}.${d.name}'] = groups.of('p:${p.id}.${d.name}');
    }
  }
  final placer = _Placer(doc, groupOfPin);
  // Hinted parts first, so a part with no hint never takes a hinted hole.
  final ordered = [
    ...c.parts.where((p) => p.place?.hole != null),
    ...c.parts.where((p) => p.place?.hole == null),
  ];
  final placed = <String, BenchPart>{};
  for (final spec in ordered) {
    placed[spec.id] = placer.place(
      BenchPart(
        id: spec.id,
        kind: spec.kind,
        props: {...spec.props},
        label: spec.label,
      ),
      spec.place,
    );
  }
  doc.parts.addAll([for (final p in c.parts) placed[p.id]!]);
  for (final n in c.nets) {
    if (n.name == null) continue;
    for (final p in n.pins) {
      doc.netNames.putIfAbsent(_pinLabel(doc, p), () => n.name!);
    }
  }
  _Wirer(doc, groups, groupOfPin, placer).run();
  return doc;
}

/// Adds the wires that make each group of joined pins one net.
class _Wirer {
  _Wirer(this.doc, this.groups, this.groupOfPin, this.placer);

  final BenchDoc doc;
  final _Groups groups;
  final Map<String, String> groupOfPin;
  final _Placer placer;
  int _n = 0;
  int _signal = 0;

  Breadboard get bb => doc.bb;

  void _add(WireEnd a, WireEnd b, String colour) {
    _n++;
    doc.wires.add(BenchWire(id: 'w$_n', from: a, to: b, color: colour));
  }

  /// A free hole in [strip], the one nearest [near] when given, taken for
  /// [group]. Null when the strip is full.
  String? _free(String strip, String group, {GridPoint? near}) {
    String? best;
    var bestD = 1 << 30;
    for (final h in bb.holesOf(strip)) {
      if (placer.taken.contains(h)) continue;
      if (near == null) {
        best = h;
        break;
      }
      final d = bb.point(h)!.distanceSquared(near);
      if (d < bestD) {
        bestD = d;
        best = h;
      }
    }
    if (best != null) placer.claimHole(best, group);
    return best;
  }

  void run() {
    final use = doc.holeUse;
    // What each group has: board pins, strips its seated pins are in, and
    // pins of parts off the breadboard.
    final boardOf = <String, List<String>>{};
    final stripsOf = <String, Map<String, String>>{};
    final looseOf = <String, List<String>>{};
    final order = <String>[];
    void note(String g) {
      if (!order.contains(g)) order.add(g);
    }

    for (final k in groups.order) {
      final g = groups.of(k);
      note(g);
      if (k.startsWith('b:')) {
        final list = boardOf.putIfAbsent(g, () => []);
        if (!list.contains(k)) list.add(k);
      }
    }
    for (final p in doc.parts) {
      for (final pin in p.pins.keys) {
        final who = '${p.id}.$pin';
        final g = groupOfPin[who]!;
        if (!g.startsWith('solo:')) note(g);
        final hole = use.seated[who];
        if (hole == null) {
          looseOf.putIfAbsent(g, () => []).add(who);
        } else {
          stripsOf
              .putIfAbsent(g, () => {})
              .putIfAbsent(bb.stripOf(hole), () => who);
        }
      }
    }
    final railsTaken = <String>{};
    for (final g in order) {
      final boards = boardOf[g] ?? const [];
      final strips = stripsOf[g] ?? const {};
      final loose = looseOf[g] ?? const [];
      final colour = groups.colourOf(g) ?? _autoColour(boards);
      final rail = boards
          .where((k) => k.startsWith('b:rail:'))
          .map((k) => k.substring(7))
          .firstOrNull;
      if (rail != null &&
          bb.present &&
          strips.keys.any((s) => s[0] == 'L' || s[0] == 'R') &&
          _railed(g, rail, boards, strips, loose, colour, railsTaken)) {
        continue;
      }
      _chain(g, boards, strips, loose, colour);
    }
  }

  String _autoColour(List<String> boards) {
    if (boards.contains('b:rail:ground')) return 'black';
    if (boards.any((k) => k.startsWith('b:rail:'))) return 'red';
    final c = signalWireColours[_signal % signalWireColours.length];
    _signal++;
    return c;
  }

  WireEnd _boardEnd(String key) => BoardEnd(groups.boardNames[key]!);

  /// A supply net on the breadboard's rails: ground on the blue rails x and
  /// y, the first other supply on the red rails w and z. False when the
  /// rails it needs are taken, so it is wired as a chain instead.
  bool _railed(
    String g,
    String rail,
    List<String> boards,
    Map<String, String> strips,
    List<String> loose,
    String colour,
    Set<String> railsTaken,
  ) {
    final ground = rail == 'ground';
    final (leftRow, rightRow) = ground ? ('x', 'y') : ('w', 'z');
    if (!ground && railsTaken.contains('w')) return false;
    String railStrip(String row, int col) => bb.stripOf('$row$col');
    // The rail strip each terminal strip jumps to.
    final need = <String, String>{};
    for (final s in strips.keys) {
      if (s[0] != 'L' && s[0] != 'R') continue;
      final col = int.parse(s.substring(1));
      need[s] = railStrip(s[0] == 'L' ? leftRow : rightRow, col);
    }
    final railStrips = {
      ...need.values,
      for (final s in strips.keys)
        if (s[0] != 'L' && s[0] != 'R') s,
    }.toList()..sort();
    for (final r in railStrips) {
      final owner = placer.stripOwner[r];
      if (owner != null && owner != g) return false;
    }
    railsTaken.add(leftRow == 'x' ? 'x' : 'w');
    for (final r in railStrips) {
      placer.stripOwner[r] = g;
    }
    // The board feeds the first rail strip at its top end.
    final first = railStrips.first;
    for (final k in boards) {
      final top = _free(
        first,
        g,
        near: GridPoint(bb.point(bb.holesOf(first).first)!.x, -5),
      );
      if (top == null) return false;
      _add(_boardEnd(k), HoleEnd(top), colour);
    }
    // Rail strips joined one to the next by a jumper at their nearest
    // holes.
    for (var i = 1; i < railStrips.length; i++) {
      final link = _link(railStrips[i - 1], railStrips[i], g);
      if (link == null) return false;
      _add(HoleEnd(link.$1), HoleEnd(link.$2), colour);
    }
    for (final MapEntry(key: s, value: r) in need.entries) {
      final col = int.parse(s.substring(1));
      final rowOfRail = r[0];
      final from = _free(s, g, near: bb.point('$rowOfRail$col'));
      final to = _free(r, g, near: bb.point('$rowOfRail$col'));
      if (to == null) return false;
      _add(
        from == null ? _pinOf(strips[s]!) : HoleEnd(from),
        HoleEnd(to),
        colour,
      );
    }
    for (final who in loose) {
      final last = bb.holesOf(first).last;
      final end = _free(first, g, near: bb.point(last));
      if (end == null) return false;
      _add(HoleEnd(end), _pinOf(who), colour);
    }
    return true;
  }

  PinEnd _pinOf(String who) {
    final dot = who.indexOf('.');
    return PinEnd(who.substring(0, dot), who.substring(dot + 1));
  }

  /// The nearest free holes of two strips, taken for [g].
  (String, String)? _link(String a, String b, String g) {
    (String, String)? best;
    var bestD = 1 << 30;
    for (final ha in bb.holesOf(a)) {
      if (placer.taken.contains(ha)) continue;
      final pa = bb.point(ha)!;
      for (final hb in bb.holesOf(b)) {
        if (placer.taken.contains(hb)) continue;
        final d = pa.distanceSquared(bb.point(hb)!);
        if (d < bestD) {
          bestD = d;
          best = (ha, hb);
        }
      }
    }
    if (best != null) {
      placer
        ..claimHole(best.$1, g)
        ..claimHole(best.$2, g);
    }
    return best;
  }

  /// Any other net: a chain from the board pin through each strip to each
  /// part off the breadboard.
  void _chain(
    String g,
    List<String> boards,
    Map<String, String> strips,
    List<String> loose,
    String colour,
  ) {
    // Each point is a board pin, a strip (by a member pin) or a loose pin.
    final points = <(String, String)>[
      for (final k in boards) ('board', k),
      for (final MapEntry(:key, :value) in strips.entries)
        ('strip', '$key|$value'),
      for (final who in loose) ('pin', who),
    ];
    for (var i = 1; i < points.length; i++) {
      final (ka, va) = points[i - 1];
      final (kb, vb) = points[i];
      if (ka == 'strip' && kb == 'strip') {
        final sa = va.split('|'), sb = vb.split('|');
        final link = _link(sa[0], sb[0], g);
        _add(
          link == null ? _pinOf(sa[1]) : HoleEnd(link.$1),
          link == null ? _pinOf(sb[1]) : HoleEnd(link.$2),
          colour,
        );
        continue;
      }
      _add(_endFor(ka, va, g), _endFor(kb, vb, g), colour);
    }
  }

  WireEnd _endFor(String kind, String value, String g) {
    switch (kind) {
      case 'board':
        return _boardEnd(value);
      case 'pin':
        return _pinOf(value);
    }
    final s = value.split('|');
    // Wires from the board come in at the breadboard's outer edge.
    final hole = _free(s[0], g);
    return hole == null ? _pinOf(s[1]) : HoleEnd(hole);
  }
}
