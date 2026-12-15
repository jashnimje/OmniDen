@Tags(['benchmark'])
library;

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Runs [seconds] of simulated time and returns the real-time factor.
double measure(Simulation sim, double seconds) {
  final sw = Stopwatch()..start();
  sim.runFor(Duration(microseconds: (seconds * 1e6).round()));
  return seconds / (sw.elapsedMicroseconds / 1e6);
}

void main() {
  test('real-time factor of a CPU-bound sketch on the Uno model', () {
    final sim = simulate('bench_crc', '''
format: 1
board: uno
parts:
  - {id: r1, kind: resistor, props: {ohms: 220}}
  - {id: led1, kind: led}
nets:
  - [board.D9, r1.a]
  - [r1.b, led1.anode]
  - [led1.cathode, board.GND]
''');
    measure(sim, 0.5);
    final before = sim.chip!.instructions;
    final sw = Stopwatch()..start();
    const seconds = 3.0;
    sim.runFor(const Duration(seconds: 3));
    final wall = sw.elapsedMicroseconds / 1e6;
    final rtf = seconds / wall;
    final mips = (sim.chip!.instructions - before) / wall / 1e6;
    // ignore: avoid_print
    print(
      'bench_crc: ${rtf.toStringAsFixed(2)}x real time, ${mips.toStringAsFixed(1)} M instructions/s',
    );
    expect(sim.serialText, contains(' '));
    expect(rtf, greaterThan(1.0));

    final blink = simulate('blink', bareUno);
    measure(blink, 0.5);
    final idle = measure(blink, 5);
    // ignore: avoid_print
    print('blink: ${idle.toStringAsFixed(2)}x real time');
    expect(idle, greaterThan(1.0));
  });
}
