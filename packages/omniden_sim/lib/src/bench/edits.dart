/// Every edit to a workbench document as a command: add, move, rotate,
/// flip, delete, wire, bend, colour, set a property, seat and paste. Each
/// records exactly what it changed, part by part and wire by wire, so undo
/// puts back the same document and redo makes the same one again.
library;

import 'dart:math';

import '../boards/boards.dart';
import '../circuit/circuit.dart';
import '../parts/catalog.dart';
import 'document.dart';
import 'from_circuit.dart';
import 'geometry.dart';

/// One thing an edit changed: a part, a wire or the document's own fields,
/// before and after, with where it sat in its list.
class BenchChange {
  const BenchChange(this.what, this.id, this.index, this.before, this.after);

  factory BenchChange.fromJson(Map<String, Object?> j) => BenchChange(
    j['what'] as String,
    j['id'] as String,
    j['index'] as int,
    (j['before'] as Map?)?.cast<String, Object?>(),
    (j['after'] as Map?)?.cast<String, Object?>(),
  );

  /// `part`, `wire` or `doc`.
  final String what;
  final String id;

  /// Where it is in its list: where it was put, or where it was taken from.
  final int index;

  /// Null when the edit added it.
  final Map<String, Object?>? before;

  /// Null when the edit removed it.
  final Map<String, Object?>? after;

  BenchChange get inverse => BenchChange(what, id, index, after, before);

  Map<String, Object?> toJson() => {
    'what': what,
    'id': id,
    'index': index,
    'before': ?before,
    'after': ?after,
  };

  void applyTo(BenchDoc doc) {
    switch (what) {
      case 'doc':
        // Only the fields this edit changed, so a field changed outside the
        // history since (the title a rename gives) stays as it is.
        final now = doc.metaState();
        final was = before ?? const {};
        final next = after!;
        for (final k in {...was.keys, ...next.keys}) {
          if ('${was[k]}' == '${next[k]}') continue;
          if (next[k] == null) {
            now.remove(k);
          } else {
            now[k] = next[k];
          }
        }
        doc.setMeta(now);
      case 'part':
        _apply(
          doc.parts,
          (p) => p.id == id,
          after == null ? null : BenchPart.fromState(after!),
        );
      case 'wire':
        _apply(
          doc.wires,
          (w) => w.id == id,
          after == null ? null : BenchWire.fromState(after!),
        );
    }
  }

  void _apply<T>(List<T> list, bool Function(T) isIt, T? next) {
    if (before == null) {
      list.insert(index, next as T);
    } else if (next == null) {
      list.removeAt(index);
    } else {
      list[list.indexWhere(isIt)] = next;
    }
  }
}

/// One edit: the command and its arguments as given, and every change it
/// made, in order.
class BenchEdit {
  const BenchEdit(this.command, this.args, this.changes);

  factory BenchEdit.fromJson(Map<String, Object?> j) => BenchEdit(
    j['command'] as String,
    (j['args'] as Map? ?? const {}).cast<String, Object?>(),
    [
      for (final c in (j['changes'] as List? ?? const []))
        BenchChange.fromJson((c as Map).cast<String, Object?>()),
    ],
  );

  final String command;
  final Map<String, Object?> args;
  final List<BenchChange> changes;

  /// What the edit made: the ids of parts and wires it added.
  List<String> get added => [
    for (final c in changes)
      if (c.before == null && c.what != 'doc') c.id,
  ];

  void redo(BenchDoc doc) {
    for (final c in changes) {
      c.applyTo(doc);
    }
  }

  void undo(BenchDoc doc) {
    for (final c in changes.reversed) {
      c.inverse.applyTo(doc);
    }
  }

  Map<String, Object?> toJson() => {
    'command': command,
    if (args.isNotEmpty) 'args': args,
    'changes': [for (final c in changes) c.toJson()],
  };
}

/// Records changes while it makes them, so an edit is built by doing it.
class _Recorder {
  _Recorder(this.doc);

  final BenchDoc doc;
  final changes = <BenchChange>[];

  void _do(BenchChange c) {
    c.applyTo(doc);
    changes.add(c);
  }

  void addPart(BenchPart p, {int? at}) =>
      _do(BenchChange('part', p.id, at ?? doc.parts.length, null, p.toState()));

  void setPart(BenchPart next) {
    final i = doc.parts.indexWhere((p) => p.id == next.id);
    final before = doc.parts[i].toState();
    final after = next.toState();
    if (_same(before, after)) return;
    _do(BenchChange('part', next.id, i, before, after));
  }

  void removePart(String id) {
    final i = doc.parts.indexWhere((p) => p.id == id);
    _do(BenchChange('part', id, i, doc.parts[i].toState(), null));
  }

  void addWire(BenchWire w, {int? at}) =>
      _do(BenchChange('wire', w.id, at ?? doc.wires.length, null, w.toState()));

  void setWire(BenchWire next) {
    final i = doc.wires.indexWhere((w) => w.id == next.id);
    final before = doc.wires[i].toState();
    final after = next.toState();
    if (_same(before, after)) return;
    _do(BenchChange('wire', next.id, i, before, after));
  }

  void removeWire(String id) {
    final i = doc.wires.indexWhere((w) => w.id == id);
    _do(BenchChange('wire', id, i, doc.wires[i].toState(), null));
  }

  void setMeta(void Function(BenchDoc) change) {
    final before = doc.metaState();
    change(doc);
    final after = doc.metaState();
    doc.setMeta(before);
    if (_same(before, after)) return;
    _do(BenchChange('doc', 'doc', 0, before, after));
  }

  static bool _same(Object? a, Object? b) => '$a' == '$b';
}

/// The commands, each a function of the document and its arguments that
/// makes the edit and returns its record. A command that cannot be done
/// throws [BenchError] and leaves the document as it was.
abstract final class BenchCommands {
  /// The id the next part of [kind] takes: `led1`, then `led2`.
  static String nextPartId(BenchDoc doc, String kind) {
    final prefix = _prefixes[kind] ?? kind.replaceAll(RegExp('[^a-z]'), '');
    var n = 1;
    while (doc.part('$prefix$n') != null) {
      n++;
    }
    return '$prefix$n';
  }

  static const _prefixes = {
    'resistor': 'r',
    'led': 'led',
    'rgb_led': 'rgb',
    'button': 'btn',
    'knob': 'knob',
    'light_sensor': 'ldr',
    'buzzer': 'bz',
    'servo': 'servo',
    'lcd1602_i2c': 'lcd',
    'dht22': 'dht',
    'hcsr04': 'sonar',
    'diode': 'd',
    'motor': 'm',
    'relay': 'k',
  };

  static String nextWireId(BenchDoc doc) {
    var n = doc.wires.length + 1;
    while (doc.wire('w$n') != null) {
      n++;
    }
    return 'w$n';
  }

  static BenchEdit _edit(
    BenchDoc doc,
    String command,
    Map<String, Object?> args,
    void Function(_Recorder r) body,
  ) {
    final r = _Recorder(doc);
    try {
      body(r);
    } catch (_) {
      // Put back whatever the command had already changed.
      for (final c in r.changes.reversed) {
        c.inverse.applyTo(doc);
      }
      rethrow;
    }
    return BenchEdit(command, args, r.changes);
  }

  /// Adds a part of [kind]: seated with its first pin in [hole] and the
  /// rest running [orient] (as a circuit's `place` reads), or at [at]
  /// turned [rot]. With neither, in the next free strips.
  static BenchEdit add(
    BenchDoc doc,
    String kind, {
    String? id,
    Map<String, Object?> props = const {},
    String? label,
    String? hole,
    String orient = 'right',
    GridPoint? at,
    int rot = 90,
    bool flip = false,
    int? span,
  }) => _edit(
    doc,
    'add',
    {
      'kind': kind,
      'id': ?id,
      if (props.isNotEmpty) 'props': props,
      'label': ?label,
      'hole': ?hole,
      if (hole != null) 'orient': orient,
      if (at != null) 'at': at.toJson(),
      'rot': rot,
    },
    (r) {
      final k = partKindById[kind];
      if (k == null) {
        throw BenchError(
          'Unknown part "$kind". Parts: ${partKindById.keys.join(', ')}.',
        );
      }
      final newId = id ?? nextPartId(doc, kind);
      if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(newId) || newId == 'board') {
        throw BenchError(
          'A part id starts with a lowercase letter and uses only lowercase '
          'letters, digits and _, and "board" is taken.',
        );
      }
      if (doc.part(newId) != null) {
        throw BenchError('There is already a part called "$newId".');
      }
      if (rot % 90 != 0) throw BenchError('rot is 0, 90, 180 or 270.');
      _checkProps(k.id, props);
      var part = BenchPart(
        id: newId,
        kind: kind,
        props: {...newPartProps[kind] ?? const {}, ...props},
        label: label,
        at: at ?? GridPoint.zero,
        rot: rot % 360,
        flip: flip,
        span: span == null || span == defaultSpan(kind) ? null : span,
      );
      if (hole != null) {
        final p = doc.bb.point(hole);
        if (p == null) {
          throw BenchError('"$hole" is not a hole on this breadboard.');
        }
        part = part.copyWith(at: p, rot: _rotOfOrient(orient));
      } else if (at == null) {
        part = _freeSpot(doc, part);
      }
      r.addPart(part);
    },
  );

  /// What a new part of each kind starts with, for the properties it
  /// cannot go without.
  static const newPartProps = {
    'resistor': {'ohms': 220},
  };

  static int _rotOfOrient(String orient) => switch (orient) {
    'down' => 0,
    'up' => 180,
    'left' => 270,
    'right' => 90,
    _ => throw BenchError('orient is right, down, left or up, not "$orient".'),
  };

  /// [part] in the first place on the breadboard where every pin is in a
  /// free hole of its own strip, or on open ground below the breadboard.
  static BenchPart _freeSpot(BenchDoc doc, BenchPart part) {
    final b = doc.bb;
    final holders = doc.holeUse.holders;
    final strips = {for (final h in holders.keys) b.stripOf(h)};
    if (b.present && !offBoardKinds.contains(part.kind)) {
      for (var col = 2; col <= b.columns; col++) {
        for (final row in ['e', 'f']) {
          final p = part.copyWith(at: b.point('$row$col'), rot: 90);
          final holes = [for (final g in p.pins.values) b.holeAt(g)];
          if (holes.any((h) => h == null)) continue;
          final used = {for (final h in holes) b.stripOf(h!)};
          if (used.length == holes.length &&
              used.every((s) => !strips.contains(s))) {
            return p;
          }
        }
      }
    }
    final bottom = max(
      b.bottom,
      doc.boardAt.y + benchBoardHeight(doc.boardSpec),
    );
    final turned = part.copyWith(rot: 90);
    return turned.copyWith(
      at: openGroundNear(doc, turned, GridPoint(doc.boardAt.x + 1, bottom + 4)),
    );
  }

  static void _checkProps(String kind, Map<String, Object?> props) {
    final k = partKindById[kind]!;
    for (final MapEntry(:key, :value) in props.entries) {
      final def = k.prop(key);
      if (def == null) {
        throw BenchError(
          '${k.name} has no property "$key"'
          '${k.props.isEmpty ? '' : ' (it has ${k.props.map((d) => d.name).join(', ')})'}.',
        );
      }
      final why = def.check(value);
      if (why != null) throw BenchError('$key $why, not "$value".');
    }
  }

  /// Refuses an edit that would move or rewire [id] while it is locked.
  static void _unlocked(BenchDoc doc, String id) {
    if (doc.layerOf(id)?.locked != true) return;
    final what = switch (id) {
      'board' => 'The board',
      'breadboard' => 'The breadboard',
      _ when doc.wire(id) != null => 'Wire $id',
      _ => id,
    };
    throw BenchError('$what is locked. Unlock it to change it.');
  }

  /// [ids] with every group named in it given as its members, each once.
  /// An id that is neither an item nor a group is an error.
  static List<String> _items(BenchDoc doc, List<String> ids) {
    if (ids.isEmpty) throw BenchError('Name a part, a wire or a group.');
    final out = <String>[];
    for (final id in ids) {
      if (doc.layerOf(id) != null) {
        if (!out.contains(id)) out.add(id);
        continue;
      }
      final members = doc.groupMembers(id);
      if (members.isEmpty) {
        throw BenchError('There is no part, wire or group called "$id".');
      }
      for (final m in members) {
        if (!out.contains(m)) out.add(m);
      }
    }
    return out;
  }

  /// Sets how [ids] are drawn and whether they take part: [hidden],
  /// [locked] and [disabled], each left as it is when null. A group's name
  /// stands for its members. The board and the breadboard hide and lock
  /// but are never turned off.
  static BenchEdit layer(
    BenchDoc doc,
    String command,
    List<String> ids, {
    bool? hidden,
    bool? locked,
    bool? disabled,
  }) => _edit(doc, command, {'items': ids}, (r) {
    final items = _items(doc, ids);
    for (final id in items) {
      if (disabled != null && (id == 'board' || id == 'breadboard')) {
        throw BenchError('The $id stays on; hide or lock it instead.');
      }
    }
    for (final id in items) {
      Layering next(Layering l) =>
          l.copyWith(hidden: hidden, locked: locked, disabled: disabled);
      switch (id) {
        case 'board':
          r.setMeta((m) => m.boardLayer = next(m.boardLayer));
        case 'breadboard':
          r.setMeta((m) => m.breadboardLayer = next(m.breadboardLayer));
        case _ when doc.part(id) != null:
          final p = doc.part(id)!;
          r.setPart(p.copyWith(layer: next(p.layer)));
        case _:
          final w = doc.wireOrThrow(id);
          r.setWire(w.copyWith(layer: next(w.layer)));
      }
    }
  });

  /// The name the next group takes: `group1`, then `group2`.
  static String nextGroup(BenchDoc doc) {
    final used = {
      for (final p in doc.parts) ?p.layer.group,
      for (final w in doc.wires) ?w.layer.group,
    };
    var n = 1;
    while (used.contains('group$n')) {
      n++;
    }
    return 'group$n';
  }

  /// Puts [ids] (parts and wires) in group [name], or a new group, so
  /// they move, hide, lock and turn off together.
  static BenchEdit group(BenchDoc doc, List<String> ids, {String? name}) =>
      _edit(doc, 'group', {'items': ids, 'name': ?name}, (r) {
        final items = _items(doc, ids);
        if (items.any((i) => i == 'board' || i == 'breadboard')) {
          throw BenchError('Only parts and wires go in a group.');
        }
        if (items.length < 2 && name == null) {
          throw BenchError('A group is two or more parts or wires.');
        }
        final to = name ?? nextGroup(doc);
        if (doc.part(to) != null || doc.wire(to) != null) {
          throw BenchError('"$to" is already a part or a wire.');
        }
        for (final id in items) {
          if (doc.part(id) case final p?) {
            r.setPart(p.copyWith(layer: p.layer.copyWith(group: to)));
          } else {
            final w = doc.wireOrThrow(id);
            r.setWire(w.copyWith(layer: w.layer.copyWith(group: to)));
          }
        }
      });

  /// Takes [ids], or every member of a group named in it, out of their
  /// group.
  static BenchEdit ungroup(BenchDoc doc, List<String> ids) =>
      _edit(doc, 'ungroup', {'items': ids}, (r) {
        for (final id in _items(doc, ids)) {
          if (doc.part(id) case final p?) {
            r.setPart(p.copyWith(layer: p.layer.copyWith(clearGroup: true)));
          } else if (doc.wire(id) case final w?) {
            r.setWire(w.copyWith(layer: w.layer.copyWith(clearGroup: true)));
          }
        }
      });

  /// Moves [id] in the drawing order of its list, parts or wires: `front`
  /// (drawn last, on top), `back`, `up` or `down` one, or to index [to].
  static BenchEdit order(BenchDoc doc, String id, Object to) =>
      _edit(doc, 'order', {'item': id, 'to': to}, (r) {
        final isPart = doc.part(id) != null;
        if (!isPart) doc.wireOrThrow(id);
        final ids = isPart
            ? [for (final p in doc.parts) p.id]
            : [for (final w in doc.wires) w.id];
        final from = ids.indexOf(id);
        final last = ids.length - 1;
        final at = switch (to) {
          'front' => last,
          'back' => 0,
          'up' => min(last, from + 1),
          'down' => max(0, from - 1),
          final int i when i >= 0 && i <= last => i,
          _ => throw BenchError(
            'to is front, back, up, down or a place from 0 to $last.',
          ),
        };
        if (at == from) return;
        // Taken out and put back, so undo restores the exact place.
        if (isPart) {
          final p = doc.part(id)!;
          r.removePart(id);
          r.addPart(p, at: at);
        } else {
          final w = doc.wire(id)!;
          r.removeWire(id);
          r.addWire(w, at: at);
        }
      });

  /// Moves [ids] by ([dx], [dy]) grid steps. `board` moves the board.
  /// Wires whose two ends are both on moved parts take their bends along.
  static BenchEdit move(BenchDoc doc, List<String> ids, int dx, int dy) =>
      _edit(doc, 'move', {'ids': ids, 'dx': dx, 'dy': dy}, (r) {
        if (ids.isEmpty) throw BenchError('Name a part to move.');
        final d = GridPoint(dx, dy);
        final moved = <String>{};
        for (final id in ids) {
          _unlocked(doc, id);
        }
        for (final id in ids) {
          if (id == 'board') {
            r.setMeta((m) => m.boardAt = m.boardAt + d);
            continue;
          }
          final p = doc.partOrThrow(id);
          r.setPart(p.copyWith(at: p.at + d));
          moved.add(id);
        }
        bool onMoved(WireEnd e) =>
            (e is PinEnd && moved.contains(e.part)) ||
            (e is BoardEnd && ids.contains('board'));
        for (final w in [...doc.wires]) {
          if (w.bends.isEmpty || !onMoved(w.from) || !onMoved(w.to)) continue;
          r.setWire(w.copyWith(bends: [for (final b in w.bends) b + d]));
        }
      });

  /// Puts [id] with its pin row starting at [at].
  static BenchEdit moveTo(BenchDoc doc, String id, GridPoint at) {
    final p = id == 'board' ? null : doc.partOrThrow(id);
    final from = p?.at ?? doc.boardAt;
    return move(doc, [id], at.x - from.x, at.y - from.y);
  }

  /// Turns [id] by [by] degrees clockwise (90, 180 or 270) about its first
  /// pin.
  static BenchEdit rotate(BenchDoc doc, String id, {int by = 90}) =>
      _edit(doc, 'rotate', {'id': id, 'by': by}, (r) {
        if (by % 90 != 0) throw BenchError('A part turns in steps of 90.');
        final p = doc.partOrThrow(id);
        _unlocked(doc, id);
        final first = p.pins.values.first;
        final turned = p.copyWith(rot: (p.rot + by) % 360);
        // Keep the first pin where it was.
        r.setPart(
          turned.copyWith(at: turned.at + (first - turned.pins.values.first)),
        );
      });

  /// Mirrors [id]'s pins along its row, so its two ends swap holes.
  static BenchEdit flip(BenchDoc doc, String id) =>
      _edit(doc, 'flip', {'id': id}, (r) {
        final p = doc.partOrThrow(id);
        _unlocked(doc, id);
        r.setPart(p.copyWith(flip: !p.flip));
      });

  /// Deletes [parts] with every wire on their pins, and [wires].
  static BenchEdit delete(
    BenchDoc doc, {
    List<String> parts = const [],
    List<String> wires = const [],
  }) => _edit(
    doc,
    'delete',
    {
      if (parts.isNotEmpty) 'parts': parts,
      if (wires.isNotEmpty) 'wires': wires,
    },
    (r) {
      if (parts.isEmpty && wires.isEmpty) {
        throw BenchError('Name a part or a wire to delete.');
      }
      for (final id in parts.toSet()) {
        if (id == 'board') throw BenchError('The board stays on the bench.');
        doc.partOrThrow(id);
      }
      for (final id in wires) {
        doc.wireOrThrow(id);
      }
      final gone = {...parts};
      final wiresGone = {
        ...wires,
        for (final w in doc.wires)
          if (w.ends.any((e) => e is PinEnd && gone.contains(e.part))) w.id,
      };
      for (final w in [...doc.wires]) {
        if (wiresGone.contains(w.id)) r.removeWire(w.id);
      }
      for (final id in parts.toSet()) {
        r.removePart(id);
      }
    },
  );

  /// A new wire from [from] to [to] through [bends]. With no [color], black
  /// on ground, red on a supply, else the next signal colour.
  static BenchEdit wire(
    BenchDoc doc,
    WireEnd from,
    WireEnd to, {
    List<GridPoint> bends = const [],
    String? color,
    String? id,
  }) => _edit(
    doc,
    'wire',
    {
      'from': from.text,
      'to': to.text,
      if (bends.isNotEmpty) 'bends': [for (final b in bends) b.toJson()],
      'color': ?color,
    },
    (r) {
      final a = _checkEnd(doc, from), b = _checkEnd(doc, to);
      if (a == b) throw BenchError('A wire needs two different ends.');
      final wireId = id ?? nextWireId(doc);
      if (doc.wire(wireId) != null) {
        throw BenchError('There is already a wire called "$wireId".');
      }
      if (color != null) _checkColour(color);
      r.addWire(
        BenchWire(
          id: wireId,
          from: a,
          to: b,
          bends: bends,
          color: color ?? autoColour(doc, a, b),
        ),
      );
    },
  );

  /// [end] with a part pin under its kind's own name, or an error when it
  /// is not on the bench or its hole is taken.
  static WireEnd _checkEnd(BenchDoc doc, WireEnd end) {
    switch (end) {
      case PinEnd(:final part, :final pin):
        return PinEnd(part, doc.pinName(part, pin));
      case BoardEnd(:final pin):
        boardKey(doc.boardSpec, pin);
        return end;
      case HoleEnd(:final hole):
        if (!doc.bb.has(hole)) {
          throw BenchError('"$hole" is not a hole on this breadboard.');
        }
        final holder = doc.holeUse.holders[hole];
        if (holder != null) {
          throw BenchError(
            'Hole $hole already holds $holder. Wire to that pin, or to '
            'another hole in its strip.',
          );
        }
        return end;
    }
  }

  static void _checkColour(String color) {
    if (!wireColours.contains(color)) {
      throw BenchError('A wire is ${wireColours.join(', ')}, not "$color".');
    }
  }

  /// The colour a new wire from [a] to [b] takes: black on ground, red on
  /// a supply, else the signal colour after the last signal wire's.
  static String autoColour(BenchDoc doc, WireEnd a, WireEnd b) {
    final board = doc.boardSpec;
    final probe = doc.copy()
      ..wires.add(BenchWire(id: '#', from: a, to: b, color: 'black'));
    final pins = probe.netOf(a)?.pins ?? const <PinRef>[];
    final keys = {
      for (final e in [a, b])
        if (e is BoardEnd) boardKey(board, e.pin),
      for (final p in pins)
        if (p.isBoard) boardKey(board, p.pin),
    };
    if (keys.contains('b:rail:ground')) return 'black';
    if (keys.any((k) => k.startsWith('b:rail:'))) return 'red';
    final lastSignal = doc.wires.reversed
        .map((w) => w.color)
        .where(signalWireColours.contains)
        .firstOrNull;
    final i = lastSignal == null ? -1 : signalWireColours.indexOf(lastSignal);
    return signalWireColours[(i + 1) % signalWireColours.length];
  }

  /// Moves wire [id]'s ends to [from] and [to], and its bends to [bends],
  /// each left as it is when not given. The wire keeps its id and colour,
  /// so one undo puts it back. An end may stay in its own hole; any other
  /// hole must be free.
  static BenchEdit reroute(
    BenchDoc doc,
    String id, {
    WireEnd? from,
    WireEnd? to,
    List<GridPoint>? bends,
  }) => _edit(
    doc,
    'reroute',
    {
      'wire': id,
      'from': ?from?.text,
      'to': ?to?.text,
      if (bends != null) 'bends': [for (final b in bends) b.toJson()],
    },
    (r) {
      final w = doc.wireOrThrow(id);
      _unlocked(doc, id);
      WireEnd check(WireEnd? next, WireEnd now) {
        if (next == null || next == now) return now;
        // Its own hole is free for it: the hole it holds is not taken.
        if (next is HoleEnd && w.ends.contains(next)) return next;
        return _checkEnd(doc, next);
      }

      final a = check(from, w.from), b = check(to, w.to);
      if (a == b) throw BenchError('A wire needs two different ends.');
      r.setWire(w.copyWith(from: a, to: b, bends: bends ?? w.bends));
    },
  );

  /// Removes the wire [id].
  static BenchEdit unwire(BenchDoc doc, String id) =>
      _edit(doc, 'unwire', {'id': id}, (r) {
        doc.wireOrThrow(id);
        r.removeWire(id);
      });

  /// Sets the bends of wire [id].
  static BenchEdit bend(BenchDoc doc, String id, List<GridPoint> bends) =>
      _edit(
        doc,
        'bend',
        {
          'id': id,
          'bends': [for (final b in bends) b.toJson()],
        },
        (r) {
          final w = doc.wireOrThrow(id);
          _unlocked(doc, id);
          r.setWire(w.copyWith(bends: bends));
        },
      );

  /// Colours wire [id].
  static BenchEdit colour(BenchDoc doc, String id, String color) =>
      _edit(doc, 'colour', {'id': id, 'color': color}, (r) {
        _checkColour(color);
        r.setWire(doc.wireOrThrow(id).copyWith(color: color));
      });

  /// Sets property [name] of part [id] to [value], or back to its default
  /// when [value] is null. `label` sets the part's label.
  static BenchEdit set(BenchDoc doc, String id, String name, Object? value) =>
      _edit(doc, 'set', {'id': id, 'name': name, 'value': value}, (r) {
        if (id == 'board' && name == 'title') {
          r.setMeta((m) => m.title = value?.toString());
          return;
        }
        if (id == 'board' && name == 'breadboard') {
          if (!breadboardColumns.containsKey(value)) {
            throw BenchError('breadboard is none, mini, half or full.');
          }
          // A wire end in a hole the new size lacks would save a file
          // that does not load.
          final to = Breadboard('$value', rails: doc.rails);
          final off = {
            for (final w in doc.wires)
              for (final e in w.ends)
                if (e is HoleEnd && !to.has(e.hole)) e.hole,
          };
          if (off.isNotEmpty) {
            throw BenchError(
              'Move the wires in ${off.join(', ')} first: a $value '
              'breadboard has no such holes.',
            );
          }
          r.setMeta((m) => m.breadboard = '$value');
          return;
        }
        if (id == 'board' && name == 'rails') {
          if (value != null && !railKinds.contains(value)) {
            throw BenchError('rails is split or continuous.');
          }
          r.setMeta((m) => m.rails = value as String?);
          return;
        }
        if (id == 'board' && name == 'board') {
          final to = boardById('$value');
          if (to == null) {
            throw BenchError('There is no board "$value".');
          }
          // Wires stay on the pins of the same name, so every wired pin
          // must exist on the new board too.
          final missing = {
            for (final w in doc.wires)
              for (final e in w.ends)
                if (e is BoardEnd && to.resolve(e.pin) == null) e.pin,
          };
          if (missing.isNotEmpty) {
            throw BenchError(
              'Move the wires on ${missing.join(', ')} first: '
              '${to.name} has no such pin.',
            );
          }
          r.setMeta((m) => m.board = to.id);
          return;
        }
        if (doc.wire(id) case final w?) {
          if (name != 'label') {
            throw BenchError(
              'A wire has a label; its colour is set by colour.',
            );
          }
          final text = value?.toString().trim();
          r.setWire(
            text == null || text.isEmpty
                ? w.copyWith(clearLabel: true)
                : w.copyWith(label: text),
          );
          return;
        }
        final p = doc.partOrThrow(id);
        if (name == 'label') {
          r.setPart(
            value == null
                ? p.copyWith(clearLabel: true)
                : p.copyWith(label: '$value'),
          );
          return;
        }
        if (name == 'span') {
          if (p.partKind.pins.length != 2 || (value != null && value is! int)) {
            throw BenchError('Only a two-pin part has a span, in holes.');
          }
          final span = value as int?;
          if (span != null && span < 1) {
            throw BenchError('A span is 1 or more.');
          }
          r.setPart(
            span == null || span == defaultSpan(p.kind)
                ? p.copyWith(clearSpan: true)
                : p.copyWith(span: span),
          );
          return;
        }
        final props = {...p.props};
        if (value == null) {
          final def = p.partKind.prop(name);
          if (def == null) {
            throw BenchError('${p.partKind.name} has no property "$name".');
          }
          if (def.required) {
            throw BenchError('A ${p.partKind.name.toLowerCase()} needs $name.');
          }
          props.remove(name);
        } else {
          _checkProps(p.kind, {name: value});
          props[name] = value;
        }
        r.setPart(p.copyWith(props: props));
      });

  /// Seats part [id] with each pin in the hole [pins] names.
  static BenchEdit seat(BenchDoc doc, String id, Map<String, String> pins) =>
      _edit(doc, 'seat', {'id': id, 'pins': pins}, (r) {
        final p = doc.partOrThrow(id);
        _unlocked(doc, id);
        final named = {
          for (final MapEntry(:key, :value) in pins.entries)
            doc.pinName(id, key): value.toLowerCase(),
        };
        final place = placeForSeat(p.partKind, named, doc.bb, flip: p.flip);
        r.setPart(
          p.copyWith(
            at: place.at,
            rot: place.rot,
            span: place.span,
            clearSpan: place.span == null,
          ),
        );
      });

  /// What copying [ids] carries: the parts, and the wires whose two ends
  /// are both on them.
  static Map<String, Object?> copy(BenchDoc doc, List<String> ids) {
    final set = ids.toSet();
    for (final id in ids) {
      doc.partOrThrow(id);
    }
    return {
      'parts': [
        for (final p in doc.parts)
          if (set.contains(p.id)) p.toState(),
      ],
      'wires': [
        for (final w in doc.wires)
          if (w.ends.every((e) => e is PinEnd && set.contains(e.part)))
            w.toState(),
      ],
    };
  }

  /// Pastes what [copy] gave, moved by ([dx], [dy]), with fresh ids. The
  /// pasted parts and wires are the edit's [BenchEdit.added].
  static BenchEdit paste(
    BenchDoc doc,
    Map<String, Object?> clip, {
    int dx = 2,
    int dy = 2,
  }) => _edit(doc, 'paste', {'dx': dx, 'dy': dy}, (r) {
    final d = GridPoint(dx, dy);
    final ids = <String, String>{};
    final parts = [
      for (final p in (clip['parts'] as List? ?? const []))
        BenchPart.fromState((p as Map).cast<String, Object?>()),
    ];
    if (parts.isEmpty) throw BenchError('Nothing to paste.');
    for (final p in parts) {
      if (partKindById[p.kind] == null) {
        throw BenchError('Unknown part "${p.kind}".');
      }
      final id = nextPartId(doc, p.kind);
      ids[p.id] = id;
      r.addPart(p.copyWith(id: id, at: p.at + d));
    }
    for (final w in (clip['wires'] as List? ?? const [])) {
      final wire = BenchWire.fromState((w as Map).cast<String, Object?>());
      WireEnd remap(WireEnd e) => switch (e) {
        PinEnd(:final part, :final pin) when ids.containsKey(part) => PinEnd(
          ids[part]!,
          pin,
        ),
        final other => other,
      };
      final from = remap(wire.from), to = remap(wire.to);
      if (from is! PinEnd || to is! PinEnd) continue;
      r.addWire(
        wire.copyWith(
          id: nextWireId(doc),
          from: from,
          to: to,
          bends: [for (final b in wire.bends) b + d],
        ),
      );
    }
  });

  /// Runs the command [name] with JSON [args], as the engine and the CLI
  /// send it.
  static BenchEdit run(BenchDoc doc, String name, Map<String, Object?> args) {
    String str(String k) => switch (args[k]) {
      final String s when s.isNotEmpty => s,
      _ => throw BenchError('$k is needed.'),
    };
    List<String> strs(String k) => switch (args[k]) {
      final String s => [s],
      final List l => [for (final x in l) '$x'],
      null => const [],
      _ => throw BenchError('$k is a list of ids.'),
    };
    GridPoint? point(String k) => switch (args[k]) {
      null => null,
      final v =>
        GridPoint.tryParse(v) ?? (throw BenchError('$k is [x, y] in steps.')),
    };
    List<GridPoint> points(String k) => [
      for (final v in (args[k] as List? ?? const []))
        GridPoint.tryParse(v) ?? (throw BenchError('A bend is [x, y].')),
    ];
    int? integer(String k) => switch (args[k]) {
      null => null,
      final int n => n,
      _ => throw BenchError('$k is a whole number.'),
    };
    return switch (name) {
      'add' || 'place' => add(
        doc,
        str('kind'),
        id: args['part'] as String? ?? args['partId'] as String?,
        props: (args['props'] as Map? ?? const {}).cast<String, Object?>(),
        label: args['label'] as String?,
        hole: args['hole'] as String?,
        orient: args['orient'] as String? ?? 'right',
        at: point('at'),
        rot: integer('rot') ?? 90,
        flip: args['flip'] == true,
        span: integer('span'),
      ),
      'move' => switch ((point('to'), args['hole'])) {
        (final to?, _) => moveTo(doc, str('part'), to),
        (_, final String hole) => () {
          final p = doc.partOrThrow(str('part'));
          final target =
              doc.bb.point(hole) ??
              (throw BenchError('"$hole" is not a hole on this breadboard.'));
          final first = p.pins.values.first;
          return move(doc, [p.id], target.x - first.x, target.y - first.y);
        }(),
        _ => move(
          doc,
          strs('part').isEmpty ? strs('parts') : strs('part'),
          integer('dx') ?? 0,
          integer('dy') ?? 0,
        ),
      },
      'rotate' => rotate(doc, str('part'), by: integer('by') ?? 90),
      'flip' => flip(doc, str('part')),
      'delete' => delete(doc, parts: strs('parts'), wires: strs('wires')),
      // With `wire`, the wire of that id goes to the ends given.
      'wire' || 'reroute' when args['wire'] != null => reroute(
        doc,
        str('wire'),
        from: args['from'] == null ? null : WireEnd.parse(str('from')),
        to: args['to'] == null ? null : WireEnd.parse(str('to')),
        bends: args['bends'] == null ? null : points('bends'),
      ),
      'wire' => wire(
        doc,
        WireEnd.parse(str('from')),
        WireEnd.parse(str('to')),
        bends: points('bends'),
        color: args['color'] as String?,
      ),
      'unwire' => unwire(doc, str('wire')),
      'hide' => layer(doc, name, strs('items'), hidden: true),
      'unhide' => layer(doc, name, strs('items'), hidden: false),
      'lock' => layer(doc, name, strs('items'), locked: true),
      'unlock' => layer(doc, name, strs('items'), locked: false),
      'disable' => layer(doc, name, strs('items'), disabled: true),
      'enable' => layer(doc, name, strs('items'), disabled: false),
      'group' => group(doc, strs('items'), name: args['name'] as String?),
      'ungroup' => ungroup(doc, strs('items')),
      'order' => order(doc, str('item'), switch (args['to']) {
        final int i => i,
        final String t when int.tryParse(t) != null => int.parse(t),
        final String t => t,
        _ => throw BenchError('to is front, back, up, down or a place.'),
      }),
      'bend' => bend(doc, str('wire'), points('bends')),
      'colour' || 'color' => colour(doc, str('wire'), str('color')),
      'set' => set(doc, str('part'), str('name'), args['value']),
      'seat' => seat(
        doc,
        str('part'),
        (args['pins'] as Map? ?? const {}).map((k, v) => MapEntry('$k', '$v')),
      ),
      'paste' => paste(
        doc,
        (args['clip'] as Map? ?? const {}).cast<String, Object?>(),
        dx: integer('dx') ?? 2,
        dy: integer('dy') ?? 2,
      ),
      _ => throw BenchError('No edit called "$name".'),
    };
  }
}

/// A document open for editing, with its undo and redo, unlimited for the
/// session.
class BenchSession {
  BenchSession(this.doc, {List<BenchEdit>? done, List<BenchEdit>? undone})
    : done = done ?? [],
      undone = undone ?? [];

  final BenchDoc doc;

  /// The edits made, oldest first, and the ones undone, the last undone
  /// last.
  final List<BenchEdit> done;
  final List<BenchEdit> undone;

  bool get canUndo => done.isNotEmpty;
  bool get canRedo => undone.isNotEmpty;

  /// Runs [command] and keeps it for undo. A new edit drops the redo list.
  BenchEdit apply(String command, Map<String, Object?> args) {
    final e = BenchCommands.run(doc, command, args);
    if (e.changes.isNotEmpty) {
      done.add(e);
      undone.clear();
    }
    return e;
  }

  /// Keeps an edit already made on [doc].
  void record(BenchEdit e) {
    if (e.changes.isEmpty) return;
    done.add(e);
    undone.clear();
  }

  BenchEdit undo() {
    if (done.isEmpty) throw BenchError('Nothing to undo.');
    final e = done.removeLast()..undo(doc);
    undone.add(e);
    return e;
  }

  BenchEdit redo() {
    if (undone.isEmpty) throw BenchError('Nothing to redo.');
    final e = undone.removeLast()..redo(doc);
    done.add(e);
    return e;
  }
}

/// The ground [part] covers on the grid, its pins and its body: the pin
/// row grown by the body's reach on both sides of it, as the drawing puts
/// the body to one side or the other with the turn.
({int l, int t, int r, int b}) partGround(BenchPart part) {
  final pins = part.pins.values.toList();
  final fp = part.footprint;
  if (pins.isEmpty) {
    return (
      l: part.at.x,
      t: part.at.y,
      r: part.at.x + fp.along,
      b: part.at.y + fp.across,
    );
  }
  final l = pins.map((g) => g.x).reduce(min);
  final r = pins.map((g) => g.x).reduce(max);
  final t = pins.map((g) => g.y).reduce(min);
  final b = pins.map((g) => g.y).reduce(max);
  final reach = max(fp.along - fp.length, 0);
  // The row runs along x when the part is turned 0 or 180 degrees.
  final alongX = part.rot % 180 == 0;
  return alongX
      ? (l: l, t: t - fp.across, r: r + reach, b: b + fp.across)
      : (l: l - fp.across, t: t, r: r + fp.across, b: b + reach);
}

/// The place nearest [at] where [part] lies on open ground: off the
/// breadboard and the board, and clear of every other part by a step, so
/// a part that has no free strip never lands on top of another one.
GridPoint openGroundNear(BenchDoc doc, BenchPart part, GridPoint at) {
  final bb = doc.bb;
  final taken = [
    for (final p in doc.parts)
      if (p.id != part.id) partGround(p),
    if (bb.present)
      (l: Breadboard.left, t: bb.top, r: Breadboard.right, b: bb.bottom),
    // The board as drawn, its corners and USB socket a little past its
    // header.
    (
      l: doc.boardAt.x - 1,
      t: doc.boardAt.y - 1,
      r: doc.boardAt.x + benchBoardWidth + 1,
      b: doc.boardAt.y + benchBoardHeight(doc.boardSpec) + 2,
    ),
  ];
  bool clear(GridPoint spot) {
    final g = partGround(part.copyWith(at: spot));
    return !taken.any(
      (o) =>
          g.l <= o.r + 1 && o.l <= g.r + 1 && g.t <= o.b + 1 && o.t <= g.b + 1,
    );
  }

  // Rings outward from [at], so the nearest open ground wins.
  for (var ring = 0; ring <= 80; ring++) {
    GridPoint? best;
    var bestD = 1 << 30;
    for (var dy = -ring; dy <= ring; dy++) {
      for (var dx = -ring; dx <= ring; dx++) {
        if (max(dx.abs(), dy.abs()) != ring) continue;
        final spot = at + GridPoint(dx, dy);
        final d = dx * dx + dy * dy;
        if (d < bestD && clear(spot)) {
          best = spot;
          bestD = d;
        }
      }
    }
    if (best != null) return best;
  }
  return at;
}
