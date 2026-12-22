import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/tools/samples/sample_index.dart';
import 'package:omniden_app/ui/simulator/sample_simulator.dart';
import 'package:omniden_sim/omniden_sim.dart';

class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

final _samples = parseSampleIndex(
  File('assets/samples/index.json').readAsStringSync(),
);

/// Every sample, on each board without a chip model it is written for.
final _interpreted = [
  for (final s in _samples)
    for (final b in s.boards)
      if (!canSimulate(b)) (s, b),
];

void main() {
  test('every sample has a circuit, and every board it lists runs in the '
      'simulator', () {
    for (final s in _samples) {
      expect(
        File(sampleCircuitAsset(s)).existsSync(),
        isTrue,
        reason: '${s.id} has a circuit for the bench',
      );
      for (final b in s.boards) {
        expect(simulates(b), isTrue, reason: '${s.id} on the $b');
      }
    }
  });

  test('the boards without a chip model run samples too', () {
    expect(_interpreted.length, greaterThan(40));
    for (final b in ['esp32', 'esp8266', 'pico_w']) {
      expect(simulates(b), isTrue, reason: b);
      expect(canSimulate(b), isFalse, reason: b);
    }
    expect(simulates('teensy'), isFalse);
  });

  test(
    'blink moves onto the ESP32: the LED wire goes from D2 to IO27',
    () async {
      final blink = _samples.firstWhere((s) => s.id == 'blink');
      expect(sampleGpioMap(blink, 'uno', 'esp32'), {2: 27});
      final source = (await loadSampleSim(_FileBundle(), blink, 'esp32'))!;
      expect(source.hex, isNull);
      expect(source.sketch, contains('LED_PIN'));
      final c = loadCircuit(source.circuit).orThrow;
      expect(c.board, 'esp32');
      expect('${c.nets.first.pins}', contains('board.IO27'));
      final sim = Simulation(c, sketch: source.sketch);
      final levels = <bool?>{};
      for (var i = 0; i < 6; i++) {
        sim.runFor(const Duration(milliseconds: 300));
        levels.add(sim.wiring.pins[27]?.level);
      }
      expect(sim.sketchError, isNull);
      expect(levels, containsAll([true, false]), reason: 'the LED blinks');
      await sim.dispose();
    },
  );

  for (final (sample, board) in _interpreted) {
    test(
      '${sample.id} on the $board runs its source on the interpreter',
      () async {
        final source = await loadSampleSim(_FileBundle(), sample, board);
        expect(source, isNotNull, reason: 'the circuit moves onto the $board');
        final c = loadCircuit(source!.circuit).orThrow;
        expect(c.board, board);
        final sim = Simulation(c, sketch: source.sketch);
        sim.runFor(const Duration(milliseconds: 200));
        expect(sim.sketchError?.describe, isNull);
        await sim.dispose();
      },
    );
  }

  // Samples are what learners copy, so each one's circuit, on each board it
  // lists, passes every wiring and part check with nothing to report.
  for (final s in _samples) {
    for (final board in s.boards) {
      test('${s.id} on the $board has no wiring or part problem', () async {
        final source = (await loadSampleSim(_FileBundle(), s, board))!;
        final c = loadCircuit(source.circuit).orThrow;
        final sim = source.hex != null
            ? Simulation(c, hex: source.hex)
            : Simulation(c, sketch: source.sketch);
        sim.runFor(const Duration(milliseconds: 1500));
        expect(sim.sketchError?.describe, isNull);
        expect([
          for (final p in sim.problems) '${p.code}: ${p.message}',
        ], isEmpty);
        await sim.dispose();
      });
    }
  }
}
