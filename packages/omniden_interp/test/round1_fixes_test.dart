import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// Runs [body] as setup() on [board] and returns the serial text, or the
/// error the run stopped with.
String _run(String body, {Board? board, String before = ''}) {
  board ??= Board.uno;
  final hal = FakeHal();
  final r = Sketch.compile(
    '$before\nvoid setup() { Serial.begin(9600); $body }\nvoid loop() {}\n',
    board: board,
  ).start(hal);
  r.runFor(const Duration(milliseconds: 100));
  final out = hal.serialText.replaceAll('\r', '');
  return r.error == null ? out : '$out!${r.error!.message}';
}

void main() {
  group('a sketch fault stops the run with a message, never a crash', () {
    test('%s given a number', () {
      expect(
        _run('char b[8]; sprintf(b, "%s", 5);', before: ''),
        contains('!%s was given a number'),
      );
      expect(
        _run('Serial.printf("%s\\n", 42);', board: Board.esp32),
        contains('!%s was given a number'),
      );
    });

    test('Serial.write past the end of its array', () {
      expect(
        _run('char b[3] = "ab"; Serial.write(b, 10);'),
        contains('!A pointer reads or writes outside its array'),
      );
    });

    test('a reference to an element past the end', () {
      expect(
        _run('int &r = a[3]; r = 1;', before: 'int a[3];'),
        contains('!A pointer reads or writes outside its array'),
      );
    });

    test('printf with more than 20 digits prints them all', () {
      expect(
        _run(
          'char b[80]; sprintf(b, "%.25f", 1.0); Serial.println(b); '
          'sprintf(b, "%.22e", 1.0); Serial.println(b); '
          'sprintf(b, "%.21f", 0.1); Serial.println(b);',
          board: Board.esp32,
        ),
        '1.0000000000000000000000000\n'
        '1.0000000000000000000000e+00\n'
        '0.100000000000000005551\n',
      );
    });
  });

  group('the same output as the real core', () {
    test('map rounds on the ESP8266 and truncates elsewhere', () {
      const body =
          'Serial.println(map(2, 0, 3, 0, 10)); '
          'Serial.println(map(5, 0, 10, 0, 255));';
      expect(_run(body, board: Board.esp8266), '7\n128\n');
      expect(_run(body, board: Board.esp32), '6\n127\n');
      expect(_run(body), '6\n127\n');
    });

    test('the ESP8266 prints a large float in full, never "ovf"', () {
      expect(
        _run('Serial.println(5e9);', board: Board.esp8266),
        '5000000000.00\n',
      );
      expect(_run('Serial.println(5e9);', board: Board.esp32), 'ovf\n');
    });

    test('a negative long in hex is its bits on the ESP8266', () {
      const body =
          'Serial.println(String(-1L, HEX)); '
          'Serial.println(String(-255L, 16));';
      expect(_run(body, board: Board.esp8266), 'ffffffff\nffffff01\n');
      expect(_run(body, board: Board.esp32), '-1\n-ff\n');
    });

    test('min, max and abs read each argument once off the AVR', () {
      const before = 'int calls = 0;\nint next() { return ++calls; }';
      const body =
          'int a = 1; min(a++, 5); Serial.println(a); '
          'calls = 0; abs(next() - 10); Serial.println(calls); '
          'calls = 0; Serial.println(abs(next() - 10)); '
          'calls = 0; max(next(), 0); Serial.println(calls);';
      expect(_run(body, before: before), '3\n2\n8\n2\n');
      for (final b in [Board.esp32, Board.esp8266, Board.picoW]) {
        expect(
          _run(body, before: before, board: b),
          '2\n1\n9\n1\n',
          reason: b.id,
        );
      }
      expect(
        _run(
          'Serial.println(min(2.5, 3)); Serial.println(abs(-7));',
          board: Board.esp32,
        ),
        '2.50\n7\n',
      );
    });

    test('strtol sets the end pointer and saturates', () {
      expect(
        _run(
          'char *end = NULL; long v = strtol("123abc", &end, 10); '
          'Serial.println(v); Serial.println(end); '
          'Serial.println(strtol("99999999999", NULL, 10)); '
          'Serial.println(strtol("-99999999999", NULL, 10)); '
          'Serial.println(strtoul("99999999999", NULL, 10));',
        ),
        '123\nabc\n2147483647\n-2147483648\n4294967295\n',
      );
    });

    test('lastIndexOf finds nothing for empty text and past-the-end chars', () {
      expect(
        _run(
          'String s = "abcabc"; '
          'Serial.println(s.lastIndexOf("")); '
          'Serial.println(s.lastIndexOf(String("c"), 10)); '
          'Serial.println(s.lastIndexOf((char)99, 10)); '
          'Serial.println(s.lastIndexOf((char)99));',
        ),
        '-1\n5\n-1\n5\n',
      );
    });

    test('the AVR random sequence reads its seed as a signed long', () {
      expect(
        _run('randomSeed(4000000000UL); Serial.println(random());'),
        '1024397051\n',
      );
    });
  });

  group('the preprocessor', () {
    test('#if compares as unsigned once an operand is unsigned', () {
      expect(
        _run(
          '\n#if (-1 > 0u)\nSerial.println("u");\n#else\nSerial.println("s");'
          '\n#endif\n'
          '#if (-1 > 0)\nSerial.println("u");\n#else\nSerial.println("s");'
          '\n#endif\n',
        ),
        'u\ns\n',
      );
    });

    test('a stray quote inside #if 0 is not an error', () {
      expect(
        _run(
          'Serial.println("ok");',
          before: "#if 0\nit's a note @ here\n#endif",
        ),
        'ok\n',
      );
    });

    test('a stray quote in live code is still an error', () {
      expect(
        () => Sketch.compile("void setup() { it's }\nvoid loop() {}\n"),
        throwsA(isA<SketchError>()),
      );
    });
  });
}
