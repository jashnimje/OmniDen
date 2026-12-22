import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// The one wiring check finds what a simulation built only for its
/// problems used to find, on every shipped circuit, without building one.
void main() {
  final circuits = {
    for (final l in builtInLessons.lessons) ...{
      l.id: l.circuit,
      for (final e in l.exercises)
        if (e.circuit != null) '${l.id} exercise ${e.number}': e.circuit!,
    },
  };

  test('agrees with a simulation on every lesson circuit', () async {
    expect(circuits.length, greaterThan(50));
    for (final MapEntry(key: name, value: text) in circuits.entries) {
      final circuit = loadCircuit(text).orThrow;
      final sim = Simulation(circuit);
      final want = [for (final p in sim.problems) p.key]..sort();
      await sim.dispose();
      final got = [for (final p in circuitProblems(circuit)) p.key]..sort();
      expect(got, want, reason: name);
    }
  });

  test('finds a short and says where', () {
    final circuit = loadCircuit('''
format: 1
board: uno
parts: []
nets:
  - [board.5V, board.GND]
''').orThrow;
    final problems = circuitProblems(circuit);
    expect(problems.map((p) => p.code), contains('supply_short'));
    expect(problems.first.where, isNotEmpty);
  });
}
