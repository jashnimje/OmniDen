/// Checks every lesson against its track, its circuit and the simulator:
/// the sections, the circuit, the board, the check, the exercises and the
/// quiz. `lessons/FORMAT.md` is the rule book.
library;

import 'package:omniden_sim/omniden_sim.dart';

import 'lesson.dart';
import 'scenes.dart';

/// Kinds of part a check can read a current from.
const _currentKinds = {'resistor', 'led', 'diode', 'motor'};

/// Every problem with the lessons in [set], beyond what reading them found.
/// [requireHex] also asks for the compiled program of every sketch and
/// answer, as the shipped lessons have.
List<LessonIssue> validateLessons(LessonSet set, {bool requireHex = true}) {
  final out = [...set.issues];
  final ids = <String>{};
  for (final t in set.tracks) {
    for (final b in t.boards) {
      if (boardById(b) == null) {
        out.add(LessonIssue('tracks.yaml', '${t.id}: no board called "$b".'));
      }
    }
    for (final a in t.after) {
      if (set.track(a) == null) {
        out.add(LessonIssue('tracks.yaml', '${t.id}: no track called "$a".'));
      }
    }
  }
  for (final l in set.lessons) {
    if (!ids.add(l.id)) {
      out.add(LessonIssue(l.folder, 'Two lessons are ${l.id}.'));
    }
    out.addAll(validateLesson(l, set, requireHex: requireHex));
  }
  return out;
}

/// Every problem with lesson [l].
List<LessonIssue> validateLesson(
  Lesson l,
  LessonSet set, {
  bool requireHex = true,
}) {
  final out = <LessonIssue>[];
  void issue(String where, String message) =>
      out.add(LessonIssue('${l.folder}/$where', message));

  final track = set.track(l.track);
  if (track == null) {
    issue('lesson.md', 'The track ${l.track} is not in tracks.yaml.');
  } else if (!track.boards.contains(l.board)) {
    issue(
      'lesson.md',
      'The board is ${l.board}, but the ${track.title} track is for '
          '${track.boards.join(' and ')}.',
    );
  }
  for (final kind in l.needs) {
    if (partKindById.containsKey(kind)) {
      issue(
        'lesson.md',
        'needs lists $kind, which the simulator does model. Take it out.',
      );
    }
  }
  for (final p in l.parts) {
    if (p.kind != null &&
        !partKindById.containsKey(p.kind) &&
        !l.needs.contains(p.kind)) {
      issue(
        'lesson.md',
        'The part ${p.name} is kind ${p.kind}, which the simulator does not '
            'model. List it under needs.',
      );
    }
  }
  if (l.next != null && set.byId[l.next] == null) {
    issue('lesson.md', 'next names ${l.next}, which is not a lesson.');
  }
  for (final MapEntry(key: section, value: md) in l.sections.entries) {
    for (final line in lessonSceneLinesIn(md)) {
      for (final why in lessonSceneLineProblems(
        line,
        board: l.board,
        circuit: l.circuit,
      )) {
        issue('lesson.md', '$section: "$line": $why');
      }
      final kind = lessonSceneKinds[parseLessonSceneLine(line)?.kind];
      if (!l.simulates && kind != null && kind.needsLesson) {
        issue(
          'lesson.md',
          '$section: "$line": a ${kind.id} scene runs the lesson, which '
              'needs ${l.needs.join(', ')} the simulator does not model.',
        );
      }
    }
  }
  final circuit = _circuit(l.circuit, l.board, 'circuit.yaml', issue);
  _checkRefs(l.check, circuit, l.simulates, 'lesson.md: check', issue);
  // Boards with no chip model run their sketch on the interpreter, so
  // their lessons have no compiled program.
  final compiles = boardById(l.board)?.hasChipModel ?? true;
  if (requireHex && compiles && l.hex == null) {
    issue('sketch', 'There is no sketch.hex. Run tool/lesson_hex.dart.');
  }
  if (l.hex != null) _hexLoads(l.hex!, 'sketch/sketch.hex', issue);
  if (!l.sketch.contains('void setup') || !l.sketch.contains('void loop')) {
    issue('sketch/sketch.ino', 'A sketch has setup() and loop().');
  }
  for (final e in l.exercises) {
    final dir = 'exercises/${e.number}-${e.slug}';
    final c = e.circuit == null
        ? circuit
        : _circuit(
            e.circuit!,
            l.board,
            '$dir/circuit.yaml',
            issue,
            openOnPurpose: e.check.allowProblems.contains(openPinProblem),
          );
    _checkRefs(e.check, c, l.simulates, '$dir/exercise.yaml: check', issue);
    if (requireHex && compiles && e.answerHex == null) {
      issue('$dir/answer', 'There is no answer.hex. Run tool/lesson_hex.dart.');
    }
    if (e.answerHex != null) {
      _hexLoads(e.answerHex!, '$dir/answer/answer.hex', issue);
    }
  }
  return out;
}

/// The `allow_problems` code an exercise lists when its circuit leaves a
/// pin unconnected on purpose: a fault for the learner to find, such as the
/// far half of a split rail.
const openPinProblem = 'open_pin';

Circuit? _circuit(
  String text,
  String board,
  String where,
  void Function(String, String) issue, {
  bool openOnPurpose = false,
}) {
  final load = loadCircuit(text);
  for (final i in load.issues) {
    if (openOnPurpose && !i.isError && i.message.endsWith('not connected.')) {
      continue;
    }
    issue(
      where,
      '${i.isError ? 'Error' : 'Warning'} at ${i.path}: ${i.message}',
    );
  }
  final c = load.circuit;
  if (c == null || !load.ok) return null;
  if (c.board != board) {
    issue(
      where,
      'The circuit is for ${c.board}, but the lesson is for $board.',
    );
  }
  for (final why in dipStraddleProblems(c)) {
    issue(where, why);
  }
  return c;
}

/// What is wrong with how [c] seats its DIP chips: each must straddle the
/// breadboard's centre channel, one row of pins in row e and the other in
/// row f, or two of its pins share a strip and short together. A chip
/// with no breadboard, or hung off it on wires, is not seated, which is
/// also a problem when the circuit has a breadboard.
List<String> dipStraddleProblems(Circuit c) {
  if (!c.parts.any((p) => dipKinds.contains(p.kind))) return const [];
  final doc = benchFromCircuit(c);
  if (!doc.bb.present) return const [];
  final out = <String>[];
  for (final p in doc.parts) {
    if (!dipKinds.contains(p.kind)) continue;
    final holes = doc.seatsOf(p);
    final rows = {
      for (final h in holes.values)
        if (h != null) Breadboard.parseHole(h)?.$1,
    };
    final half = p.partKind.pins.length ~/ 2;
    final pins = p.partKind.pins;
    final firstRow = {
      for (final d in pins.take(half))
        if (holes[d.name] case final h?) Breadboard.parseHole(h)?.$1,
    };
    final secondRow = {
      for (final d in pins.skip(half))
        if (holes[d.name] case final h?) Breadboard.parseHole(h)?.$1,
    };
    final straddles =
        !holes.values.contains(null) &&
        rows.length == 2 &&
        rows.containsAll(const ['e', 'f']) &&
        firstRow.length == 1 &&
        secondRow.length == 1;
    if (!straddles) {
      final where = holes.values.contains(null)
          ? 'is not seated in the breadboard'
          : 'sits in row${rows.length == 1 ? '' : 's'} '
                '${(rows.toList()..sort()).join(' and ')}';
      out.add(
        'The ${p.partKind.name} ${p.id} $where. A DIP chip straddles the '
        'centre channel, one row of pins in row e and the other in row f, '
        'so no two of its pins share a strip.',
      );
    }
  }
  return out;
}

void _hexLoads(String hex, String where, void Function(String, String) issue) {
  try {
    if (parseIntelHex(hex).isEmpty) issue(where, 'The program is empty.');
  } on Object catch (e) {
    issue(where, 'Not Intel HEX: $e');
  }
}

/// Whether the parts and pins [check] names are in [c].
void _checkRefs(
  LessonCheck check,
  Circuit? c,
  bool simulates,
  String where,
  void Function(String, String) issue,
) {
  if (c == null || !simulates) return;
  final board = boardById(c.board)!;
  PartKind? kindOf(String id) {
    final p = c.part(id);
    return p == null ? null : partKindById[p.kind];
  }

  for (final (i, s) in check.steps.indexed) {
    final at = '$where.steps[$i]';
    if (s.part == null || s.action == 'publish') continue;
    final kind = kindOf(s.part!);
    if (kind == null) {
      issue(where, '$at: no part is called ${s.part}.');
    } else if (s.action == 'press' || s.action == 'release') {
      if (!kind.controls.any((d) => d.name == 'pressed')) {
        issue(where, '$at: ${s.part} is a ${kind.name}, which is not pressed.');
      }
    } else if (!kind.controls.any((d) => d.name == s.control)) {
      issue(
        where,
        '$at: ${s.part} has no control ${s.control}. It has '
        '${kind.controls.map((d) => d.name).join(', ')}.',
      );
    }
  }
  if (check.through case final id?) {
    final kind = kindOf(id);
    if (kind == null) {
      issue(where, '$where.through: no part is called $id.');
    } else if (!_currentKinds.contains(kind.id)) {
      issue(where, '$where.through: a ${kind.name} has no current to read.');
    }
  }
  for (final pin in check.between ?? const <String>[]) {
    final ref = PinRef.tryParse(pin);
    final ok = switch (ref) {
      null => false,
      PinRef(isBoard: true) =>
        board.resolve(ref.pin)?.unmodelled == null &&
            board.resolve(ref.pin) != null,
      _ => kindOf(ref.owner)?.pin(ref.pin) != null,
    };
    if (!ok) issue(where, '$where.between: $pin is not a pin in the circuit.');
  }
  if (check.part case final id?) {
    final kind = kindOf(id)?.id;
    if (kind == null) {
      issue(where, '$where.part: no part is called $id.');
    } else if (kind != 'ssd1306' && kind != 'lcd1602_i2c') {
      issue(where, '$where.part: $id is not a display.');
    }
  }
  if ((check.kind == 'web' || check.kind == 'mqtt') && board.hasChipModel) {
    issue(
      where,
      '$where: a ${check.kind} check needs a board with Wi-Fi, which runs on the interpreter.',
    );
  }
  if (check.kind == 'mqtt' && c.network?.mqtt == null) {
    issue(where, '$where: an mqtt check needs network.mqtt in the circuit.');
  }
  for (final p in check.pins) {
    if (board.resolve(p.pin)?.gpio == null) {
      issue(where, '$where.expect: ${board.name} has no pin ${p.pin}.');
    }
  }
}
