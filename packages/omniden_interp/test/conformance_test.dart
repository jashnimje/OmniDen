import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

import 'conformance/fixtures.dart';

void main() {
  final dir = conformanceDir();
  final sketches =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.ino'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  test('the suite has at least 40 sketches', () {
    expect(sketches.length, greaterThanOrEqualTo(40));
  });

  for (final f in sketches) {
    final name = f.uri.pathSegments.last.replaceAll('.ino', '');
    for (final board in boardsFor(name)) {
      test('$name on ${board.id}', () {
        final expected = File('${dir.path}/expected/$name.${board.id}.txt');
        expect(
          expected.existsSync(),
          isTrue,
          reason: 'no expected output for $name on ${board.id}',
        );
        final (out, _, run) = runConformance(name, f.readAsStringSync(), board);
        expect(run.error, isNull);
        expect(out, expected.readAsStringSync());
      });
    }
  }

  group('what the libraries send to the hardware', () {
    String src(String name) => File('${dir.path}/$name.ino').readAsStringSync();

    test('the LCD shows the two lines', () {
      final (_, hal, _) = runConformance('lib_lcd', src('lib_lcd'), Board.uno);
      final lcd = hal.i2c[0x27] as FakeLcdBackpack;
      expect(lcd.line(0), 'Temp 21.5ßC     ');
      expect(lcd.line(1), '   42 ok        ');
      expect(lcd.backlight, isTrue);
    });

    test('the servo pulse is the last angle written', () {
      final (_, hal, _) = runConformance(
        'lib_servo',
        src('lib_servo'),
        Board.uno,
      );
      expect(hal.pulses[10], (975, 20000));
      expect(hal.pulses[9], (0, 0));
    });

    test('the strip gets its pixels in GRB order', () {
      final (_, hal, _) = runConformance(
        'lib_neopixel',
        src('lib_neopixel'),
        Board.uno,
      );
      final bytes = hal.strips[6]!;
      expect(bytes.sublist(0, 3), [25, 50, 0]);
      expect(bytes.sublist(3, 6), [3, 1, 5]);
    });

    test('MQTT publishes the retained state', () {
      final (_, hal, _) = runConformance(
        'lib_network',
        src('lib_network'),
        Board.esp32,
      );
      expect(hal.network.published, contains(('den/state', 'up', true)));
      expect(hal.network.subscriptions, contains('den/led'));
    });

    test('the stepper drives its coils in the library order', () {
      final (_, hal, _) = runConformance(
        'lib_stepper',
        src('lib_stepper'),
        Board.uno,
      );
      final first = hal.writes
          .where((w) => w.$2 >= 8 && w.$2 <= 11)
          .take(4)
          .map((w) => w.$3 ? 1 : 0);
      expect(first.toList(), [0, 1, 1, 0]);
    });
  });
}
