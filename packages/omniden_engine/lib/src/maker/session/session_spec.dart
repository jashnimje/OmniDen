/// What a session runs: a circuit, a program and the target it runs on,
/// with the target chosen once, when the session opens.
library;

import 'package:omniden_sim/omniden_sim.dart';

import '../../api/api_error.dart';

/// The simulator targets a session can run on. Real boards and debug
/// probes are later targets, named `board:<port>` and `probe:<id>`.
abstract final class SessionTarget {
  /// The compiled program on the board's chip model.
  static const chip = 'sim.chip';

  /// The sketch source on the interpreter, with board calls answered by the
  /// simulator.
  static const interp = 'sim.interp';

  static const all = [chip, interp];

  /// How exact a target is: `cycle` for the Uno's chip model, `source` for
  /// the interpreter.
  static String fidelity(String target) => target == chip ? 'cycle' : 'source';
}

/// The line the interpreter target shows, so the maker always sees which
/// of the two runs their code.
const interpNote =
    'Runs your code, not the real chip. Timing and Wi-Fi are simulated.';

/// One program on one target with one circuit. Plain data, so it crosses to
/// the session's isolate as it is.
class SessionSpec {
  const SessionSpec({
    required this.circuit,
    required this.target,
    this.hex,
    this.sketch,
    this.note,
    this.label,
  });

  /// Resolves [target] from what is given, or checks the one asked for:
  /// the most exact target the board and the program allow.
  factory SessionSpec.resolve({
    required String circuit,
    String? hex,
    String? sketch,
    String? target,
    String? note,
    String? label,
  }) {
    final load = loadCircuit(circuit);
    final c = load.circuit;
    if (!load.ok || c == null) {
      final e = load.errors.firstOrNull;
      throw ApiError(
        'invalid',
        e == null
            ? 'the circuit did not load'
            : 'the circuit did not load: ${e.path}: ${e.message}',
      );
    }
    return SessionSpec(
      circuit: circuit,
      target: resolveTarget(c.board, hex: hex, sketch: sketch, asked: target),
      hex: hex,
      sketch: sketch,
      note: note,
      label: label,
    );
  }

  /// The circuit text, JSON or YAML.
  final String circuit;

  /// [SessionTarget.chip] or [SessionTarget.interp].
  final String target;
  final String? hex;
  final String? sketch;

  /// What the simulator leaves out or stands in for, in a line.
  final String? note;

  /// What the maker calls this run, such as the lesson's title.
  final String? label;

  String get fidelity => SessionTarget.fidelity(target);

  /// Builds the simulation for [target]: the chip model gets the compiled
  /// program, the interpreter gets only the source.
  Simulation build() {
    try {
      return target == SessionTarget.chip
          ? Simulation.load(circuit, hex: hex, sketch: sketch)
          : Simulation.load(circuit, sketch: sketch);
    } on UnsupportedError catch (e) {
      throw ApiError('unsupported', '${e.message}');
    } on FormatException catch (e) {
      throw ApiError('invalid', 'the program is not Intel HEX: ${e.message}');
    } on ArgumentError catch (e) {
      throw ApiError('invalid', '${e.message}');
    }
  }

  Map<String, Object?> toJson() => {
    'circuit': circuit,
    'target': target,
    'hex': ?hex,
    'sketch': ?sketch,
    'note': ?note,
    'label': ?label,
  };

  static SessionSpec fromJson(Map<String, Object?> j) => SessionSpec(
    circuit: j['circuit'] as String,
    target: j['target'] as String,
    hex: j['hex'] as String?,
    sketch: j['sketch'] as String?,
    note: j['note'] as String?,
    label: j['label'] as String?,
  );
}

/// The target a program runs on, on [board]: the one [asked] for when the
/// board and the program allow it, else the most exact one there is. Throws
/// with the reason when no target can run it.
String resolveTarget(
  String board, {
  String? hex,
  String? sketch,
  String? asked,
}) {
  final spec = boardById(board);
  if (spec == null) throw ApiError('invalid', 'no board $board');
  final chipModel = spec.hasChipModel;
  switch (asked) {
    case null:
      if (hex != null && chipModel) return SessionTarget.chip;
      if (sketch != null) return SessionTarget.interp;
      if (hex != null) {
        throw ApiError(
          'unsupported',
          'There is no chip model for the ${spec.name} yet, so it cannot run '
              'a compiled program. Give its sketch source to run it on the '
              'interpreter',
        );
      }
      return chipModel ? SessionTarget.chip : SessionTarget.interp;
    case SessionTarget.chip:
      if (!chipModel) {
        throw ApiError(
          'unsupported',
          'The ${spec.name} has no chip model yet, so sim.chip cannot run it. '
              'sim.interp runs its sketch',
        );
      }
      if (hex == null && sketch != null) {
        throw ApiError(
          'invalid',
          'sim.chip runs a compiled program: give hex, or open the sketch on '
              'sim.interp',
        );
      }
      return SessionTarget.chip;
    case SessionTarget.interp:
      if (sketch == null && hex != null) {
        throw ApiError(
          'invalid',
          'sim.interp runs sketch source: give the sketch, or open the '
              'compiled program on sim.chip',
        );
      }
      return SessionTarget.interp;
    case final String t when t.startsWith('board:') || t.startsWith('probe:'):
      throw ApiError(
        'unsupported',
        'a real board as a session target comes later. omni board flash '
            'writes a program to one',
      );
    default:
      throw ApiError(
        'invalid',
        'target is ${SessionTarget.all.join(' or ')}, not $asked',
      );
  }
}
