import 'dart:convert';
import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// Every app sample either runs or fails with a plain SketchError, never an
/// internal crash. tool/sample_coverage.dart prints the full table.
void main() {
  final dir = Directory('../omniden_app/assets/samples');
  if (!dir.existsSync()) {
    test(
      'samples',
      () {},
      skip: 'the app samples are not next to this package',
    );
    return;
  }
  final index = jsonDecode(
    File('${dir.path}/index.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  var runs = 0;
  for (final s in (index['samples'] as List).cast<Map<String, dynamic>>()) {
    final src = File('${dir.path}/${s['file']}').readAsStringSync();
    for (final id in (s['boards'] as List).cast<String>()) {
      final board = Board.byId(id);
      if (board == null) continue;
      test('${s['id']} on $id', () {
        try {
          final r = Sketch.compile(src, board: board).start(FakeHal());
          r.runFor(const Duration(seconds: 3));
          expect(r.error, isNull);
          runs++;
        } on SketchError catch (e) {
          expect(e.kind, isNot(SketchErrorKind.runtime));
          expect(e.loc.line, greaterThan(0));
        }
      });
    }
  }
  test('the samples that run today still run', () {
    expect(runs, greaterThanOrEqualTo(66));
  });
}
