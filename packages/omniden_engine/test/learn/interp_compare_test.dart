import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:omniden_engine/src/learn/sim_hal.dart';
import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// Where the offline interpreter and the compiled program print different
/// serial output for a shipped sketch, with what differs. Each is reported
/// here rather than fixed in the interpreter. A sketch that starts to match
/// must come off this list, and a new difference fails until it is added
/// with its reason.
const knownMismatches = <String, String>{
  'uno-19':
      'the free-RAM function casts a pointer to int, which the interpreter '
      'refuses with a clear message',
  'uno-19 exercise 3': 'the same free-RAM function',
};

/// Runs [source] on the interpreter against [circuit], doing [check]'s
/// steps at their times, and returns what it printed.
String interpreterSerial(LessonCheck check, String source, String circuit) {
  final sketch = Sketch.compile(source);
  final eeprom = List.filled(1024, 0xff);
  final printed = StringBuffer();
  var sim = Simulation.load(circuit);
  var hal = SimHal(sim, eeprom);
  var run = sketch.start(hal);
  var base = 0;
  void runTo(int ms) {
    final us = ms * 1000 - base - hal.micros;
    if (us > 0 && run.error == null) run.runForMicros(us);
  }

  for (final s in check.steps) {
    runTo(s.atMs);
    switch (s.action) {
      case 'press':
        sim.control(s.part!, 'pressed', true);
      case 'release':
        sim.control(s.part!, 'pressed', false);
      case 'set':
        sim.control(s.part!, s.control!, s.value);
      case 'send':
        hal.send(s.text!);
      case 'reset':
        printed.write(hal.serial);
        base += hal.micros;
        sim = Simulation.load(circuit);
        hal = SimHal(sim, eeprom);
        run = sketch.start(hal);
    }
  }
  runTo(check.runMs);
  printed.write(hal.serial);
  if (run.error case final e?) printed.write('\n[interpreter error] $e');
  return printed.toString();
}

/// Why two serial texts differ, or null when they agree. The run stops at
/// the same simulated time on both, so the last line may be cut at a
/// slightly different point: one line more or less at the end is the same
/// output.
String? difference(String compiled, String interpreted) {
  final a = serialLinesOf(compiled.replaceAll('\r\n', '\n'));
  final b = serialLinesOf(interpreted.replaceAll('\r\n', '\n'));
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final last = i == n - 1 && a.length != b.length;
    if (a[i] != b[i] &&
        !(last && (a[i].startsWith(b[i]) || b[i].startsWith(a[i])))) {
      return 'line ${i + 1}: compiled "${a[i]}", interpreter "${b[i]}"';
    }
  }
  if ((a.length - b.length).abs() > 1) {
    return 'compiled printed ${a.length} lines, interpreter ${b.length}'
        '${b.length > n ? ', ending "${b.last}"' : ', ending "${a.last}"'}';
  }
  return null;
}

void main() {
  final found = <String, String>{};
  final printed = <String>{};

  void compare(
    String name,
    LessonCheck check,
    String source,
    String circuit,
    String hex,
  ) {
    test(name, () {
      // Both run for the check's time with its steps, whatever its kind,
      // so a manual check is compared too.
      final run = LessonCheck(
        kind: 'serial',
        runMs: check.runMs,
        steps: check.steps,
      );
      final compiled = runCheckInSimulator(
        run,
        circuit: circuit,
        hex: hex,
      ).serial;
      final String interpreted;
      try {
        interpreted = interpreterSerial(run, source, circuit);
      } on SketchError catch (e) {
        found[name] = 'does not compile on the interpreter: $e';
        return;
      }
      final why = difference(compiled, interpreted);
      if (why != null) found[name] = why;
      if (serialLinesOf(compiled).isNotEmpty) printed.add(name);
    });
  }

  group('the interpreter prints what the compiled program prints', () {
    for (final l in builtInLessons.lessons) {
      // Only a lesson with a compiled program has one to compare with: the
      // ESP lessons run on the interpreter alone.
      if (!l.simulates || l.hex == null) continue;
      compare(l.id, l.check, l.sketch, l.circuit, l.hex!);
      for (final e in l.exercises) {
        compare(
          '${l.id} exercise ${e.number}',
          e.check,
          e.answer,
          e.circuit ?? l.circuit,
          e.answerHex!,
        );
      }
    }
  });

  tearDownAll(() {
    final report = [for (final e in found.entries) '${e.key}: ${e.value}']
        .join('\n');
    if (report.isNotEmpty) print('Interpreter mismatches:\n$report');
    print(
      'Compared ${printed.length} sketches that print, '
      '${found.length} differ.',
    );
    // The comparison means something only where the sketch prints.
    expect(printed.length, greaterThan(60));
    expect(
      found.keys.toSet(),
      knownMismatches.keys.toSet(),
      reason: 'the interpreter and the compiled program differ on:\n$report',
    );
  });
}
