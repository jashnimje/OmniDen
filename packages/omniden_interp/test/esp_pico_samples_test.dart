import 'dart:convert';
import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// The samples for the ESP32, the ESP8266 and the Pico W have no chip
/// model, so the interpreter is what runs their source in a test. Every one
/// runs on every board it lists for three simulated seconds with no error.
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
  final index =
      jsonDecode(File('${dir.path}/index.json').readAsStringSync()) as Map;

  var ran = 0;
  var total = 0;
  for (final s in (index['samples'] as List).cast<Map>()) {
    final src = File('${dir.path}/${s['file']}').readAsStringSync();
    for (final id in (s['boards'] as List).cast<String>()) {
      if (id == 'uno' || id == 'nano') continue;
      final board = Board.byId(id)!;
      total++;
      test('${s['id']} on $id runs', () {
        final hal = FakeHal();
        final run = Sketch.compile(src, board: board).start(hal);
        run.runFor(const Duration(seconds: 3));
        expect(run.error, isNull, reason: run.error?.describe);
        expect(run.state, RunState.running);
        expect(run.steps, greaterThan(0));
        ran++;
      });
    }
  }

  test('every one of them runs', () => expect(ran, total));
}
