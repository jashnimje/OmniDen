import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// The six Uno lessons that needed a part the simulator lacked: their
/// circuits now hold the part, and it does in the simulator what each
/// lesson's Simulate section says it does.
void main() {
  Lesson lesson(String id) => builtInLessons.byId[id]!;
  Simulation run(String id, {String Function(String)? edit}) {
    final l = lesson(id);
    final circuit = edit == null ? l.circuit : edit(l.circuit);
    return Simulation.load(circuit, hex: l.hex)..historyLimit = 1 << 20;
  }

  test('none of them lists a missing part any more', () {
    for (final id in [
      'uno-10',
      'uno-12',
      'uno-14',
      'uno-15',
      'uno-16',
      'uno-20',
    ]) {
      expect(lesson(id).needs, isEmpty, reason: id);
      expect(lesson(id).simulates, isTrue, reason: id);
    }
  });

  test('uno-12: the base takes about 4.3 mA and the transistor saturates', () {
    final sim = run('uno-12');
    sim.runUntil(
      () => sim.wiring.pins[8]!.level == true,
      limit: const Duration(milliseconds: 100),
      every: const Duration(microseconds: 20),
    );
    final q = sim.partState('q1');
    expect(q['mode'], 'saturated');
    expect(q['ib_ma'] as num, closeTo(4.3, 0.2));
    expect(q['vce'] as num, closeTo(0.5, 0.1));
    expect(q['ic_ma'] as num, closeTo(300, 30));
    expect(sim.problems.where((p) => p.severity == Severity.danger), isEmpty);
  });

  test('uno-14: the LED on NO lights while pin 7 is low', () {
    final sim = run('uno-14');
    sim.runFor(const Duration(milliseconds: 500));
    expect(sim.partState('relay')['energized'], isTrue);
    expect(sim.partState('led1')['on'], isTrue);
    sim.runFor(const Duration(milliseconds: 1000));
    expect(sim.partState('relay')['energized'], isFalse);
    expect(sim.partState('led1')['on'], isFalse);
  });

  test('uno-15: pin 11 straight on RXD is flagged, the divider is not', () {
    final ok = run('uno-15')..runFor(const Duration(milliseconds: 300));
    expect(ok.problems.map((p) => p.code), isNot(contains('part_overvoltage')));
    final direct = run(
      'uno-15',
      edit: (c) => c
          .replaceFirst(
            'pins: [board.D11, r_top.a]',
            'pins: [board.D11, bt.rxd]',
          )
          .replaceFirst(
            'pins: [r_top.b, r_bottom.a, bt.rxd]',
            'pins: [r_top.b, r_top.a, r_bottom.a]',
          ),
    )..runFor(const Duration(milliseconds: 300));
    expect(direct.problems.map((p) => p.code), contains('part_overvoltage'));
  });

  test('uno-20: the row shows each pattern, and 220 Ohm overloads VCC', () {
    final sim = run('uno-20');
    sim.runFor(const Duration(milliseconds: 250));
    expect([
      for (var i = 0; i < 8; i++) sim.partState('led$i')['on'],
    ], everyElement(isTrue));
    sim.runFor(const Duration(milliseconds: 500));
    // 10101010, Q7 first.
    expect(
      [for (var i = 7; i >= 0; i--) sim.partState('led$i')['on']],
      [true, false, true, false, true, false, true, false],
    );
    final hot = run(
      'uno-20',
      edit: (c) => c.replaceAll('props: {ohms: 1000}', 'props: {ohms: 220}'),
    )..runFor(const Duration(milliseconds: 250));
    expect(
      hot.problems.map((p) => p.code),
      contains('chip_supply_overcurrent'),
    );
  });
}
