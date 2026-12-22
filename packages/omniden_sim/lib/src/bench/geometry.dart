/// Where things sit on the workbench: a grid of 0.1 inch steps (one
/// breadboard hole pitch), the breadboard's holes and strips on it, and each
/// part kind's pin row.
library;

import 'dart:math';

import '../parts/catalog.dart';
import '../parts/part.dart';

/// A point on the workbench grid, in steps of 0.1 inch. x runs right and y
/// runs down. The breadboard's hole w1 is at (0, 0).
class GridPoint {
  const GridPoint(this.x, this.y);

  static const zero = GridPoint(0, 0);

  /// Reads `[x, y]` or `{x, y}`. Null when it is neither.
  static GridPoint? tryParse(Object? json) {
    if (json is List && json.length == 2 && json[0] is int && json[1] is int) {
      return GridPoint(json[0] as int, json[1] as int);
    }
    if (json is Map && json['x'] is int && json['y'] is int) {
      return GridPoint(json['x'] as int, json['y'] as int);
    }
    return null;
  }

  final int x;
  final int y;

  GridPoint operator +(GridPoint o) => GridPoint(x + o.x, y + o.y);
  GridPoint operator -(GridPoint o) => GridPoint(x - o.x, y - o.y);

  /// The squared distance to [o], in grid steps.
  int distanceSquared(GridPoint o) =>
      (x - o.x) * (x - o.x) + (y - o.y) * (y - o.y);

  /// This point turned [rot] degrees clockwise about the origin. [rot] is
  /// 0, 90, 180 or 270.
  GridPoint rotated(int rot) => switch (rot % 360) {
    90 => GridPoint(-y, x),
    180 => GridPoint(-x, -y),
    270 => GridPoint(y, -x),
    _ => this,
  };

  List<int> toJson() => [x, y];

  @override
  bool operator ==(Object other) =>
      other is GridPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => '($x, $y)';
}

/// The breadboard sizes a circuit can ask for, by their column count.
const breadboardColumns = {'none': 0, 'mini': 17, 'half': 30, 'full': 63};

/// The last column of the first half of a full breadboard's rails, when
/// they are split in the middle: columns 1 to 31 and 32 to 63 are then two
/// strips each, as on most 830-hole boards.
const fullRailSplit = 31;

/// The rails a breadboard of [size] has unless the circuit says: split on
/// a full board, continuous on any other.
String defaultRails(String size) => size == 'full' ? 'split' : 'continuous';

/// The breadboard: its holes on the grid and the strips that join them.
///
/// Drawn upright, as the simulator draws it: rows a to e, the channel, f to
/// j across, and columns 1 to N down. The rails w and x sit left of a, y
/// and z right of j. Each column of a to e is one strip, as is each column
/// of f to j; each rail is one strip down its length, or two when a full
/// board's rails are [split].
class Breadboard {
  const Breadboard(this.size, {String? rails}) : railsAsked = rails;

  /// none, mini, half or full.
  final String size;

  /// The rails the circuit asks for, or null for the default.
  final String? railsAsked;

  /// `split` or `continuous`: as asked, else the default for [size]. Only a
  /// full board's rails can be split.
  String get rails => size == 'full' ? (railsAsked ?? 'split') : 'continuous';

  /// Whether each rail is two strips, with a gap after [fullRailSplit].
  bool get split => rails == 'split';

  int get columns => breadboardColumns[size] ?? 30;
  bool get present => columns > 0;

  /// The x of each row, in grid steps from rail w.
  static const rowX = {
    'w': 0,
    'x': 1,
    'a': 3,
    'b': 4,
    'c': 5,
    'd': 6,
    'e': 7,
    'f': 10,
    'g': 11,
    'h': 12,
    'i': 13,
    'j': 14,
    'y': 16,
    'z': 17,
  };

  /// Every row, left to right.
  static const rows = 'wxabcdefghijyz';

  /// The breadboard's outline on the grid, holes inset by one step.
  static const left = -1, right = 18;
  int get top => -1;
  int get bottom => columns;

  static bool isRail(String row) => 'wxyz'.contains(row);

  /// `e12` as its row and column, or null when it is not written as a hole.
  static (String, int)? parseHole(String name) {
    final m = _hole.firstMatch(name.trim().toLowerCase());
    if (m == null) return null;
    return (m.group(1)!, int.parse(m.group(2)!));
  }

  static final _hole = RegExp(r'^([a-jw-z])([1-9][0-9]?)$');

  /// Whether [name] is a hole on this board.
  bool has(String name) {
    final h = parseHole(name);
    return h != null && h.$2 <= columns;
  }

  GridPoint? point(String name) {
    final h = parseHole(name);
    if (h == null || h.$2 > columns) return null;
    return GridPoint(rowX[h.$1]!, h.$2 - 1);
  }

  /// The hole at [p], or null when no hole is there.
  String? holeAt(GridPoint p) {
    if (p.y < 0 || p.y >= columns) return null;
    for (final MapEntry(key: row, value: x) in rowX.entries) {
      if (x == p.x) return '$row${p.y + 1}';
    }
    return null;
  }

  /// The strip [hole] is in: `L12` or `R12` for a column of terminal holes,
  /// `w` for a rail, or `w1` and `w2` for the two halves of a full board's
  /// rail.
  String stripOf(String hole) {
    final (row, col) = parseHole(hole)!;
    if (isRail(row)) {
      if (split) return '$row${col <= fullRailSplit ? 1 : 2}';
      return row;
    }
    return '${'abcde'.contains(row) ? 'L' : 'R'}$col';
  }

  /// Every hole of [strip], from the outer edge in for a terminal strip and
  /// from the top down for a rail.
  List<String> holesOf(String strip) {
    final kind = strip[0];
    if (kind == 'L' || kind == 'R') {
      final col = int.parse(strip.substring(1));
      return [
        for (final r in (kind == 'L' ? 'abcde' : 'jihgf').split('')) '$r$col',
      ];
    }
    final (from, to) = switch (strip.length) {
      1 => (1, columns),
      _ => strip[1] == '1' ? (1, fullRailSplit) : (fullRailSplit + 1, columns),
    };
    return [for (var c = from; c <= to; c++) '$kind$c'];
  }

  /// Every hole, row by row.
  Iterable<String> get holes sync* {
    for (final r in rows.split('')) {
      for (var c = 1; c <= columns; c++) {
        yield '$r$c';
      }
    }
  }
}

/// How a part kind's pins sit: in a row along the part's own x axis, at
/// these offsets in grid steps, with the body beside or between them.
class Footprint {
  const Footprint(
    this.offsets, {
    required this.along,
    required this.across,
    this.bendable = false,
    this.rows,
  });

  /// Each pin's place along the part, in the kind's pin order.
  final List<int> offsets;

  /// Each pin's place across the part, for a chip with two rows of pins
  /// (a DIP): 0 for the row with pin 1, [dipRowGap] for the other. Null
  /// when every pin is in one row.
  final List<int>? rows;

  /// A chip with two rows of pins, which sits across the breadboard's
  /// centre channel.
  bool get dip => rows != null;

  /// How far the body reaches along the pin row and away from it, in grid
  /// steps, for laying parts out without overlap.
  final int along;
  final int across;

  /// Two legs that bend to any span, as a resistor's leads do.
  final bool bendable;

  /// How many holes the pin row reaches, from its first pin to its last.
  int get length => offsets.isEmpty ? 0 : offsets.reduce(max);
}

/// The rows of a DIP chip are 0.3 inch apart: three holes, so pins 1 to
/// n/2 sit in row f and the rest in row e, across the centre channel.
const dipRowGap = 3;

/// Part kinds made as DIP chips, two rows of pins 0.1 inch apart along
/// each row and 0.3 inch across: pin 1 at one end of the first row, the
/// count running along it and back down the other.
const dipKinds = {'shift_register_74hc595'};

/// A DIP footprint of [n] pins: pins 1 to n/2 along the first row, then
/// n/2 + 1 to n back along the second.
Footprint dipFootprint(int n) {
  final half = n ~/ 2;
  return Footprint(
    [for (var i = 0; i < n; i++) i < half ? i : n - 1 - i],
    rows: [for (var i = 0; i < n; i++) i < half ? 0 : dipRowGap],
    along: half,
    across: dipRowGap,
  );
}

/// The legs a two-pin part reaches across unless told otherwise, in holes
/// of 0.1 inch (2.54 mm), as the parts are made: a 1/4 W resistor or a
/// 1N4148 diode lies flat at 0.4 inch, a 6 mm tactile button's legs are
/// 0.2 inch apart along a side, a 12 mm buzzer's pins 7.6 mm (0.3 inch),
/// and a 5 mm LED's or a light sensor's legs sit one hole apart.
int defaultSpan(String kind) => switch (kind) {
  'resistor' || 'diode' => 4,
  'buzzer' => 3,
  'button' || 'motor' => 2,
  _ => 1,
};

/// Parts too big to sit on a breadboard: they hang off it on wires.
const offBoardKinds = {
  'servo',
  'lcd1602_i2c',
  'motor',
  'relay',
  'relay_module',
  'led_strip',
  // Held in the hand or plugged into the wall, not in the breadboard.
  'ir_remote',
  'rfid_card',
  'rf433_socket',
  'rc522',
  'ld2410',
};

/// The footprint of [kind], with a two-pin part's legs [span] holes apart.
Footprint footprintOf(PartKind kind, {int? span}) {
  final n = kind.pins.length;
  if (n == 2) {
    return Footprint(
      [0, span ?? defaultSpan(kind.id)],
      along: max(1, span ?? defaultSpan(kind.id)),
      across: switch (kind.id) {
        'button' || 'buzzer' => 2,
        'motor' => 4,
        _ => 1,
      },
      bendable: true,
    );
  }
  if (dipKinds.contains(kind.id)) return dipFootprint(n);
  final offsets = [for (var i = 0; i < n; i++) i];
  final (along, across) = switch (kind.id) {
    'lcd1602_i2c' => (6, 17),
    'servo' => (4, 7),
    'relay' => (5, 6),
    'hcsr04' => (5, 4),
    'dht22' => (3, 3),
    'knob' => (3, 3),
    // A TO-92 case: three legs one hole apart, flat face forward.
    'npn_transistor' || 'ds18b20' => (3, 2),
    // Modules on a 0.1 inch header, with their boards beside it.
    'pir' => (4, 9),
    'relay_module' => (10, 10),
    'hc05' => (6, 15),
    'bme280' => (4, 5),
    'ssd1306' => (11, 10),
    'led_strip' => (3, 4),
    'touch_pad' => (2, 2),
    // A part with no model yet: a box with no pins, big enough to name it.
    'placeholder' => (6, 4),
    // The radio parts: a remote, a card and a socket have no pins.
    'ir_receiver' => (3, 3),
    'ir_remote' => (4, 8),
    'rfid_card' => (6, 4),
    'rf433_socket' => (6, 6),
    'rf433_transmitter' => (3, 4),
    'rf433_receiver' => (4, 8),
    'rc522' => (8, 12),
    'ld2410' => (5, 4),
    _ => (n, 3),
  };
  return Footprint(offsets, along: max(along, n), across: across);
}

/// The footprint of the part kind [id].
Footprint footprintOfKind(String id, {int? span}) =>
    footprintOf(partKindById[id]!, span: span);
