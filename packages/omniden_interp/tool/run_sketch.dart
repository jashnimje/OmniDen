// Runs a sketch file on the offline interpreter and prints its serial
// output: dart run tool/run_sketch.dart <file.ino> [board] [seconds]
import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: run_sketch <file.ino> [board] [seconds]');
    exit(64);
  }
  final board = Board.byId(args.length > 1 ? args[1] : 'uno') ?? Board.uno;
  final seconds = args.length > 2 ? double.parse(args[2]) : 1.0;
  final source = File(args[0]).readAsStringSync();
  try {
    final sketch = Sketch.compile(source, board: board);
    final hal = FakeHal();
    final run = sketch.start(hal);
    final sw = Stopwatch()..start();
    run.runFor(Duration(microseconds: (seconds * 1e6).round()));
    sw.stop();
    stdout.write(hal.serialText);
    if (run.error != null) stdout.writeln('ERROR: ${run.error}');
    stderr.writeln(
      '[${board.id}] ${run.steps} steps, ${run.loopCount} loops, '
      '${sw.elapsedMilliseconds} ms wall for ${seconds}s simulated',
    );
  } on SketchError catch (e) {
    stdout.writeln('ERROR: $e');
    exit(1);
  }
}
