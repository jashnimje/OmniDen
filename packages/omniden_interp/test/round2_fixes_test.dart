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

/// The duty each analogWrite in [body] leaves on [pin], as (duty, range).
(int, int)? _pwm(String body, int pin, {Board? board}) {
  board ??= Board.uno;
  final hal = FakeHal();
  final r = Sketch.compile(
    'void setup() { $body }\nvoid loop() {}\n',
    board: board,
  ).start(hal);
  r.runFor(const Duration(milliseconds: 10));
  expect(r.error, isNull);
  return hal.pwm[pin];
}

void main() {
  group('analogWrite on the Uno, as wiring_analog.c writes it', () {
    test('0 is low and 255 is high on every pin', () {
      for (final pin in [3, 6, 9, 4]) {
        expect(_pwm('analogWrite($pin, 0);', pin), (0, 255), reason: '$pin');
        expect(_pwm('analogWrite($pin, 255);', pin), (255, 255));
      }
    });

    test('timers 0 and 2 keep the low 8 bits of the value', () {
      // 256 goes into an 8-bit compare register as 0, -1 as 255 and 300
      // as 44, where clamping would give 255, 0 and 255.
      for (final pin in [3, 5, 6, 11]) {
        expect(_pwm('analogWrite($pin, 256);', pin), (0, 255), reason: '$pin');
        expect(_pwm('analogWrite($pin, -1);', pin), (255, 255));
        expect(_pwm('analogWrite($pin, 300);', pin), (44, 255));
        expect(_pwm('analogWrite($pin, 128);', pin), (128, 255));
      }
    });

    test('timer 1 keeps 16 bits, and a value past 255 leaves the pin as it '
        'was', () {
      for (final pin in [9, 10]) {
        expect(_pwm('analogWrite($pin, 300);', pin), (0, 255), reason: '$pin');
        expect(_pwm('analogWrite($pin, -1);', pin), (0, 255));
        expect(
          _pwm(
            'pinMode($pin, OUTPUT); digitalWrite($pin, HIGH); '
            'analogWrite($pin, 1000);',
            pin,
          ),
          (255, 255),
        );
        expect(_pwm('analogWrite($pin, 100);', pin), (100, 255));
      }
    });

    test('a pin with no timer is low below 128 and high from it, read as '
        'the signed value', () {
      expect(_pwm('analogWrite(4, 127);', 4), (0, 255));
      expect(_pwm('analogWrite(4, 128);', 4), (255, 255));
      expect(_pwm('analogWrite(4, -5);', 4), (0, 255));
      expect(_pwm('analogWrite(4, 1000);', 4), (255, 255));
    });

    test('the ESP8266 still clamps to its range', () {
      expect(_pwm('analogWrite(4, 300);', 4, board: Board.esp8266), (255, 255));
      expect(_pwm('analogWrite(4, -3);', 4, board: Board.esp8266), (0, 255));
    });

    test('the ESP32 goes through LEDC, where all bits set or more is fully '
        'on, and a negative value is a huge unsigned duty', () {
      (int, int, int)? ledc(String body) {
        final hal = FakeHal();
        Sketch.compile(
          'void setup() { $body }\nvoid loop() {}\n',
          board: Board.esp32,
        ).start(hal).runFor(const Duration(milliseconds: 10));
        return hal.ledc[4];
      }

      expect(ledc('analogWrite(4, 300);'), (1000, 8, 256));
      expect(ledc('analogWrite(4, 255);'), (1000, 8, 256));
      expect(ledc('analogWrite(4, 100);'), (1000, 8, 100));
      expect(ledc('analogWrite(4, -3);'), (1000, 8, 256));
    });
  });

  group('std::min, std::max and std::abs on the other boards', () {
    test('are constant with constant arguments, as constexpr calls are', () {
      for (final board in [Board.esp32, Board.esp8266, Board.picoW]) {
        expect(
          _run(
            'char buf[max(4, 8)]; Serial.println(sizeof(buf)); '
            'const int n = max(3, 9); int a[n]; '
            'Serial.println(sizeof(a) / sizeof(a[0])); '
            'int b[min(2, 5)]; Serial.println(sizeof(b) / sizeof(b[0])); '
            'int c[abs(-3)]; Serial.println(sizeof(c) / sizeof(c[0])); '
            'switch (3) { case max(2, 3): Serial.println("three"); }',
            board: board,
          ),
          '8\n9\n2\n3\nthree\n',
          reason: board.id,
        );
      }
    });

    test('still read each argument once', () {
      expect(
        _run(
          'int i = 0; int m = max(i++, 0); Serial.println(i); '
          'Serial.println(m);',
          board: Board.esp32,
        ),
        '1\n0\n',
      );
    });

    test('abs(-0.0) is 0.0', () {
      expect(
        _run(
          'char b[16]; sprintf(b, "%f", abs(-0.0)); Serial.println(b);',
          board: Board.esp32,
        ),
        '0.000000\n',
      );
    });
  });
}
