// Reads an lcov file and fails when a package's line coverage drops below
// its minimum, so CI catches a change that leaves code untested.
//
//   dart tool/coverage_gate.dart <lcov.info> <minimum percent> [name]
//
// Generated files (*.g.dart) are left out: they are written by tools, and
// a large one would move the number without any code changing.
import 'dart:io';

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln(
      'usage: dart tool/coverage_gate.dart <lcov.info> <min> [name]',
    );
    exit(64);
  }
  final file = File(args[0]);
  final minimum = double.tryParse(args[1]);
  final name = args.length > 2 ? args[2] : file.path;
  if (!file.existsSync() || minimum == null) {
    stderr.writeln('$name: no coverage at ${file.path}, or a bad minimum');
    exit(64);
  }
  final (found, hit) = lineTotals(file.readAsLinesSync());
  if (found == 0) {
    stderr.writeln('$name: the coverage file has no lines');
    exit(1);
  }
  final percent = hit * 100 / found;
  final line =
      '$name: ${percent.toStringAsFixed(2)}% of $found lines '
      '(minimum ${minimum.toStringAsFixed(2)}%)';
  if (percent < minimum) {
    stderr.writeln('$line. Coverage dropped: add tests for the new code.');
    exit(1);
  }
  stdout.writeln(line);
}

/// The lines found and hit across every source file in an lcov report,
/// generated files left out.
(int, int) lineTotals(List<String> lcov) {
  var found = 0;
  var hit = 0;
  var skip = false;
  for (final line in lcov) {
    if (line.startsWith('SF:')) {
      skip = line.endsWith('.g.dart');
    } else if (!skip && line.startsWith('DA:')) {
      final parts = line.substring(3).split(',');
      if (parts.length < 2) continue;
      found++;
      if ((int.tryParse(parts[1]) ?? 0) > 0) hit++;
    }
  }
  return (found, hit);
}
