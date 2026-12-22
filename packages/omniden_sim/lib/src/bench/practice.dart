/// Wiring practice: what a drawing does that works but invites a mistake,
/// as gentle notes, and the one thing that stops it working, power that
/// relies on crossing the gap in a split rail.
library;

import '../boards/boards.dart';
import '../circuit/circuit.dart';
import 'geometry.dart';
import '../parts/catalog.dart';
import '../parts/part.dart' show PinRole;
import 'document.dart';

/// One note about how a drawing is wired.
class BenchNote {
  const BenchNote({
    required this.code,
    required this.message,
    required this.reason,
    required this.lesson,
    this.where = const [],
    this.warning = false,
  });

  final String code;

  /// What the drawing does, in a line.
  final String message;

  /// Why it matters, in a line.
  final String reason;

  /// The lesson that teaches it.
  final String lesson;

  /// The parts, wires and holes it is about.
  final List<String> where;

  /// True when the circuit does not work as drawn; false for a habit that
  /// only invites a mistake.
  final bool warning;

  Map<String, Object?> toJson() => {
    'code': code,
    'severity': warning ? 'warning' : 'note',
    'message': message,
    'reason': reason,
    'lesson': lesson,
    'where': where,
  };
}

/// The lesson that teaches breadboard rails.
const railsLesson = 'breadboard-rails';

/// The lesson the wiring practice notes point at.
const practiceLesson = 'wiring-practice';

/// The rows that carry + and - on each side, as printed in red and blue.
const _plusRows = {'w', 'z'};
const _sides = [
  (name: 'left', plus: 'w', minus: 'x'),
  (name: 'right', plus: 'z', minus: 'y'),
];

/// Every note [doc]'s wiring earns, the warning about a split rail first.
List<BenchNote> wiringNotes(BenchDoc doc) {
  final b = doc.bb;
  final board = boardById(doc.board);
  if (board == null) return const [];
  Set<Rail> supplies(List<PinRef> pins) => {
    for (final p in pins)
      if (p.isBoard) ?board.resolve(p.pin)?.rail,
  };
  bool hasPower(Set<Rail> s) =>
      s.contains(Rail.fiveVolt) ||
      s.contains(Rail.threeVolt) ||
      s.contains(Rail.vin);
  String name(String id) {
    final p = doc.part(id);
    return partDisplayName(id, kind: p?.kind, label: p?.label);
  }

  final out = <BenchNote>[];
  if (b.present) {
    // Each rail strip, with the net its leads and wire ends make.
    final held = doc.holeUse.holders.keys;
    final railNet = <String, List<PinRef>>{};
    final railHole = <String, String>{};
    final railUsed = <String>{};
    for (final h in held) {
      final row = Breadboard.parseHole(h)?.$1;
      if (row == null || !Breadboard.isRail(row)) continue;
      final strip = b.stripOf(h);
      railUsed.add(strip);
      if (!railHole.containsKey(strip)) {
        railHole[strip] = h;
        railNet[strip] = doc.pinsJoinedTo(HoleEnd(h));
      }
    }
    bool joined(String a, String c) =>
        doc.holesJoinedTo(HoleEnd(railHole[a]!)).contains(railHole[c]);
    String railWords(String row) => _plusRows.contains(row)
        ? 'red + rail on the ${row == 'w' ? 'left' : 'right'}'
        : 'blue - rail on the ${row == 'x' ? 'left' : 'right'}';

    if (b.split) {
      for (final row in 'wxyz'.split('')) {
        final a = '${row}1', c = '${row}2';
        if (!railUsed.contains(a) || !railUsed.contains(c)) continue;
        if (joined(a, c)) continue;
        final na = railNet[a]!, nc = railNet[c]!;
        final sa = supplies(na), sc = supplies(nc);
        final fed = sa.isNotEmpty ? sa : sc;
        final starved = sa.isNotEmpty ? nc : na;
        if (fed.isEmpty || supplies(starved).isNotEmpty) continue;
        final parts = {
          for (final p in starved)
            if (!p.isBoard) p.owner,
        };
        if (parts.isEmpty) continue;
        final half = sa.isNotEmpty
            ? 'columns ${fullRailSplit + 1} to ${b.columns}'
            : 'columns 1 to $fullRailSplit';
        out.add(
          BenchNote(
            code: 'split_rail',
            warning: true,
            message:
                'The ${railWords(row)} is split in the middle, and nothing '
                'bridges the gap: ${parts.map(name).join(', ')} in $half '
                '${parts.length == 1 ? 'gets' : 'get'} none of what the other '
                'half carries.',
            reason:
                'On this breadboard each rail is two strips with a gap at '
                'column $fullRailSplit; a short wire across the gap joins '
                'them.',
            lesson: railsLesson,
            where: [...parts, a, c],
          ),
        );
      }
    }

    for (final MapEntry(key: strip, value: net) in railNet.entries) {
      final row = strip[0];
      final s = supplies(net);
      if (_plusRows.contains(row) && s.contains(Rail.ground) && !hasPower(s)) {
        out.add(
          BenchNote(
            code: 'ground_on_plus',
            message: 'Ground is on the ${railWords(row)}.',
            reason:
                'By habit a red + rail carries the supply and a blue - rail '
                'ground, so a part plugged in later by habit goes in '
                'backwards.',
            lesson: practiceLesson,
            where: [strip],
          ),
        );
      }
      if (!_plusRows.contains(row) && hasPower(s)) {
        out.add(
          BenchNote(
            code: 'power_on_minus',
            message: 'The supply is on the ${railWords(row)}.',
            reason:
                'By habit a blue - rail carries ground and a red + rail the '
                'supply, so a part plugged in later by habit goes in '
                'backwards.',
            lesson: practiceLesson,
            where: [strip],
          ),
        );
      }
    }

    // The same rail on each side, both used but not joined.
    List<String> stripsOf(String row) => [
      for (final s in railUsed)
        if (s[0] == row) s,
    ];
    for (final (plus, left, right) in [(true, 'w', 'z'), (false, 'x', 'y')]) {
      final l = stripsOf(left), r = stripsOf(right);
      if (l.isEmpty || r.isEmpty) continue;
      if (joined(l.first, r.first)) continue;
      final ls = supplies(railNet[l.first]!), rs = supplies(railNet[r.first]!);
      // A side that carries a supply of its own on purpose is not a slip.
      if (ls.isNotEmpty && rs.isNotEmpty) continue;
      out.add(
        BenchNote(
          code: 'rails_not_joined',
          message:
              'Both ${plus ? 'red + rails' : 'blue - rails'} are used, but '
              'they are not joined to each other.',
          reason:
              'Each side\'s rails are their own strips, so a part on one side '
              'does not get what the other side carries until a wire joins '
              'them.',
          lesson: practiceLesson,
          where: [l.first, r.first],
        ),
      );
    }

    for (final side in _sides) {
      final all = <Rail>{
        for (final MapEntry(key: strip, value: net) in railNet.entries)
          if (strip[0] == side.plus || strip[0] == side.minus) ...supplies(net),
      };
      if (all.contains(Rail.fiveVolt) && all.contains(Rail.threeVolt)) {
        out.add(
          BenchNote(
            code: 'mixed_supplies',
            message: '5 V and 3.3 V are both on the rails on the ${side.name}.',
            reason:
                'Parts on one pair of rails are usually all at one voltage, '
                'so a 3.3 V part plugged in by habit can get 5 V and be '
                'damaged.',
            lesson: practiceLesson,
            where: [side.plus, side.minus],
          ),
        );
      }
    }
  }

  for (final w in doc.wires) {
    final s = supplies(doc.pinsJoinedTo(w.from));
    final colour = w.color;
    final wrong = switch (colour) {
      'red' when s.contains(Rail.ground) && !hasPower(s) => 'ground',
      'black' when hasPower(s) && !s.contains(Rail.ground) => 'the supply',
      _ => null,
    };
    if (wrong == null) continue;
    out.add(
      BenchNote(
        code: 'wire_colour',
        message: 'A $colour wire carries $wrong.',
        reason:
            'By habit red is the supply and black is ground, so a wire of the '
            'other colour is easy to plug in backwards later.',
        lesson: practiceLesson,
        where: [w.id],
      ),
    );
  }

  // A part with a supply on its power pin and nothing on its ground pin.
  for (final p in doc.parts) {
    final kind = p.partKind;
    final power = kind.pins.where((d) => d.role == PinRole.power).toList();
    final ground = kind.pins.where((d) => d.role == PinRole.ground).toList();
    if (power.isEmpty || ground.isEmpty) continue;
    final powered = power.any(
      (d) => hasPower(supplies(doc.pinsJoinedTo(PinEnd(p.id, d.name)))),
    );
    final grounded = ground.any(
      (d) =>
          supplies(doc.pinsJoinedTo(PinEnd(p.id, d.name)))
              .contains(Rail.ground),
    );
    if (!powered || grounded) continue;
    out.add(
      BenchNote(
        code: 'no_ground',
        message:
            '${name(p.id)} is powered but its ground is not joined to the '
            "board's ground.",
        reason:
            'Current has to come back to where it came from, so two powered '
            'things share one ground; without it the part does not work and '
            'its signals mean nothing.',
        lesson: practiceLesson,
        where: [p.id],
      ),
    );
  }

  // An IC wants a 100 nF capacitor across its supply pins, close by. The
  // parts list has no IC and no capacitor yet; the note joins this list
  // with them.
  return [...out.where((n) => n.warning), ...out.where((n) => !n.warning)];
}

/// What a wire from one end to another would join, worked out before it
/// lands, so the bench can show it while the finger is still down.
class WirePreview {
  const WirePreview({
    required this.joins,
    this.there = const [],
    this.warning,
    this.short = false,
  });

  /// Every part pin and board pin the wire's net would hold.
  final List<PinRef> joins;

  /// The pins already joined where the wire's second end lands.
  final List<PinRef> there;

  /// What the wire would do that is likely a mistake, in a line: a short,
  /// two board pins joined, or two nets that were apart joined.
  final String? warning;

  /// The wire joins a supply to ground, or two supplies: a short.
  final bool short;
}

/// What a wire from [from] to [to] would join. With [replacing], the wire
/// of that id is taken out first, as moving its end or the whole of it
/// does.
WirePreview previewWire(
  BenchDoc doc,
  WireEnd from,
  WireEnd to, {
  String? replacing,
}) {
  final base = doc.copy();
  if (replacing != null) base.wires.removeWhere((w) => w.id == replacing);
  final board = base.boardSpec;
  // A pin no wire reaches yet is still on its own side.
  List<PinRef> side(WireEnd e) {
    final pins = base.pinsJoinedTo(e);
    final own = switch (e) {
      PinEnd(:final part, :final pin) => PinRef(part, pin),
      BoardEnd(:final pin) => PinRef('board', pin),
      HoleEnd() => null,
    };
    return own == null || pins.isNotEmpty ? pins : [own];
  }

  final a = side(from), b = side(to);
  final joins = [
    ...a,
    for (final p in b)
      if (!a.contains(p)) p,
  ];
  Set<Rail> rails(List<PinRef> pins) => {
    for (final p in pins)
      if (p.isBoard) ?board.resolve(p.pin)?.rail,
  };
  String nameOf(List<PinRef> pins, Rail rail) => pins
      .where((p) => p.isBoard && board.resolve(p.pin)?.rail == rail)
      .map((p) => p.pin)
      .first;
  bool shorted(Set<Rail> r) =>
      (r.contains(Rail.ground) && r.length > 1) ||
      r.where((x) => x != Rail.ground).length > 1;
  final all = rails(joins);
  if (shorted(all) && !shorted(rails(a)) && !shorted(rails(b))) {
    final supplies = all.where((r) => r != Rail.ground).toList();
    final first = nameOf(joins, supplies.first);
    final other = all.contains(Rail.ground)
        ? nameOf(joins, Rail.ground)
        : nameOf(joins, supplies.last);
    return WirePreview(
      joins: joins,
      there: b,
      short: true,
      warning: 'This joins $first to $other, a short.',
    );
  }
  Set<String> keys(List<PinRef> pins) => {
    for (final p in pins)
      if (p.isBoard && board.resolve(p.pin) != null) boardKey(board, p.pin),
  };
  final ka = keys(a), kb = keys(b);
  if (ka.isNotEmpty && kb.isNotEmpty && ka.intersection(kb).isEmpty) {
    String first(List<PinRef> pins) => pins.firstWhere((p) => p.isBoard).pin;
    return WirePreview(
      joins: joins,
      there: b,
      warning: 'This joins ${first(a)} and ${first(b)}, two board pins.',
    );
  }
  final apart = a.length > 1 && b.length > 1 && !a.any(b.contains);
  return WirePreview(
    joins: joins,
    there: b,
    warning: apart ? 'This joins two nets that were apart.' : null,
  );
}
