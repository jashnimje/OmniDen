// Runs every app sample through the offline interpreter on every board it
// names and prints a coverage table in markdown:
//   dart run tool/sample_coverage.dart [path/to/samples]
import 'dart:convert';
import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';

void main(List<String> args) {
  final dir = args.isNotEmpty ? args.first : '../omniden_app/assets/samples';
  final index = jsonDecode(
    File('$dir/index.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  const boards = ['uno', 'esp32', 'esp8266', 'pico_w'];
  final rows = <String>[];
  var runs = 0, total = 0;
  for (final s in (index['samples'] as List).cast<Map<String, dynamic>>()) {
    final id = s['id'] as String;
    final src = File('$dir/${s['file']}').readAsStringSync();
    final listed = (s['boards'] as List).cast<String>();
    final cells = <String>[];
    final reasons = <String>{};
    for (final b in boards) {
      if (!listed.contains(b)) {
        cells.add('-');
        continue;
      }
      total++;
      final r = check(src, Board.byId(b)!);
      if (r == null) {
        runs++;
        cells.add('runs');
      } else {
        cells.add('fails');
        reasons.add(r);
      }
    }
    rows.add(
      '| $id | ${cells.join(' | ')} | ${reasons.isEmpty ? '' : reasons.join(' / ')} |',
    );
  }
  stdout.writeln('| Sample | Uno | ESP32 | ESP8266 | Pico W | Why it fails |');
  stdout.writeln('| --- | --- | --- | --- | --- | --- |');
  rows.forEach(stdout.writeln);
  stdout.writeln();
  stdout.writeln('$runs of $total sample and board pairs run.');
}

/// Null when the sample compiles and runs for 5 simulated seconds.
String? check(String src, Board board) {
  try {
    final run = Sketch.compile(src, board: board).start(FakeHal());
    run.runFor(const Duration(seconds: 5));
    final e = run.error;
    if (e != null) return 'runtime: ${e.message}';
    return null;
  } on SketchError catch (e) {
    return _short(e);
  }
}

String _short(SketchError e) {
  final m = RegExp(r'library behind <([^>]+)>').firstMatch(e.message);
  if (m != null) return 'no model of <${m.group(1)}>';
  final u = RegExp(r'^(.*) is not supported by the offline interpreter')
      .firstMatch(e.message);
  if (u != null) return 'unsupported: ${u.group(1)} (line ${e.loc.line})';
  return '${e.message} (line ${e.loc.line})';
}
