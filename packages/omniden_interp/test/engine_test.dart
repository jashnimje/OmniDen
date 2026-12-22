import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

String run(
  String src, {
  Board? board,
  Duration time = const Duration(seconds: 1),
  FakeHal? hal,
}) {
  board ??= Board.uno;
  final h = hal ?? FakeHal();
  final r = Sketch.compile(src, board: board).start(h);
  r.runFor(time);
  expect(r.error, isNull);
  return h.serialText;
}

void main() {
  test('30000 + 10000 is -25536 on the Uno and 40000 on the ESP32', () {
    const src =
        'void setup() { int a = 30000; a += 10000; Serial.println(a); }\nvoid loop() {}\n';
    expect(run(src), '-25536\n');
    expect(run(src, board: Board.esp32), '40000\n');
    expect(run(src, board: Board.esp8266), '40000\n');
    expect(run(src, board: Board.picoW), '40000\n');
    expect(run(src, board: Board.nano), '-25536\n');
  });

  test('an endless loop gives control back and simulated time moves', () {
    final hal = FakeHal();
    final r = Sketch.compile(
      'void setup() { while (true) {} }\nvoid loop() {}\n',
    ).start(hal);
    final sw = Stopwatch()..start();
    expect(r.runFor(const Duration(milliseconds: 200)), RunState.running);
    sw.stop();
    expect(hal.micros, greaterThanOrEqualTo(200000));
    expect(sw.elapsedMilliseconds, lessThan(5000));
  });

  test('the instruction cap sets how fast a busy loop sees millis() move', () {
    final out = run(
      'unsigned long n = 0;\nvoid setup() {\n  unsigned long t = millis();\n'
      '  while (millis() - t < 100) n++;\n  Serial.println(n > 1000 ? "spun" : "too few");\n}\nvoid loop() {}\n',
    );
    expect(out, 'spun\n');
  });

  test('a busy wait for a button ends when the button is pressed', () {
    final hal = FakeHal();
    hal.setInputAt(300000, 7, true);
    final out = run(
      'void setup() {\n  pinMode(7, INPUT);\n  while (digitalRead(7) == LOW) {}\n'
      '  Serial.println(millis());\n}\nvoid loop() {}\n',
      hal: hal,
    );
    expect(out, '300\n');
  });

  test('a long delay can be run in short slices', () {
    final hal = FakeHal();
    final r = Sketch.compile(
      'void setup() { Serial.println("a"); delay(5000); Serial.println("b"); }\nvoid loop() {}\n',
    ).start(hal);
    for (var i = 0; i < 49; i++) {
      r.runFor(const Duration(milliseconds: 100));
    }
    expect(hal.serialText, 'a\n');
    r.runFor(const Duration(milliseconds: 200));
    expect(hal.serialText, 'a\nb\n');
  });

  test('loop() runs again and again', () {
    final hal = FakeHal();
    final r = Sketch.compile(
      'int n = 0;\nvoid setup() {}\nvoid loop() { n++; delay(10); if (n == 5) Serial.println(n); }\n',
    ).start(hal);
    r.runFor(const Duration(milliseconds: 200));
    expect(hal.serialText, '5\n');
    expect(r.loopCount, greaterThan(10));
  });

  test('blink toggles the pin at the right simulated times', () {
    final hal = FakeHal();
    Sketch.compile(
      'void setup() { pinMode(13, OUTPUT); }\nvoid loop() { digitalWrite(13, HIGH); delay(500); digitalWrite(13, LOW); delay(500); }\n',
    ).start(hal).runFor(const Duration(milliseconds: 2100));
    final times = hal.writes
        .where((w) => w.$2 == 13)
        .map((w) => w.$1 ~/ 1000)
        .toList();
    expect(times, [0, 500, 1000, 1500, 2000]);
  });

  test('millis() wraps after 49.7 days', () {
    final hal = FakeHal(startMicros: (4294967295 - 10) * 1000);
    final out = run(
      'void setup() {\n  unsigned long a = millis();\n  delay(20);\n  unsigned long b = millis();\n'
      '  Serial.println(b < a ? "wrapped" : "no wrap");\n  Serial.println(b - a);\n}\nvoid loop() {}\n',
      hal: hal,
    );
    expect(out, 'wrapped\n20\n');
  });

  test('a CPU-bound sketch runs faster than real time', () {
    const src = '''
uint16_t crc16(const uint8_t *data, int len) {
  uint16_t crc = 0xFFFF;
  for (int i = 0; i < len; i++) {
    crc ^= data[i];
    for (int b = 0; b < 8; b++) crc = (crc & 1) ? (crc >> 1) ^ 0xA001 : crc >> 1;
  }
  return crc;
}
uint8_t buf[64];
unsigned long rounds = 0;
void setup() {
  Serial.begin(115200);
  for (int i = 0; i < 64; i++) buf[i] = i * 7;
}
void loop() {
  uint16_t c = crc16(buf, 64);
  buf[rounds % 64] = c & 0xFF;
  rounds++;
  analogWrite(9, c & 0xFF);
  if (rounds % 100 == 0) {
    Serial.print(millis());
    Serial.print(' ');
    Serial.println(c, HEX);
  }
}
''';
    final hal = FakeHal();
    final r = Sketch.compile(src).start(hal);
    final sw = Stopwatch()..start();
    r.runFor(const Duration(seconds: 2));
    sw.stop();
    expect(r.error, isNull);
    final simMs = hal.micros / 1000;
    final factor = simMs / sw.elapsedMilliseconds;
    final stepsPerSecond = r.steps / sw.elapsedMicroseconds * 1e6;
    stdout.writeln(
      'CPU-bound CRC sketch: ${r.steps} steps in ${sw.elapsedMilliseconds} ms wall for '
      '${simMs.toStringAsFixed(0)} ms simulated: ${factor.toStringAsFixed(1)}x real time, '
      '${(stepsPerSecond / 1e6).toStringAsFixed(1)} million steps a second',
    );
    expect(factor, greaterThan(1.0));
  });

  test('a delay-bound sketch runs far faster than real time', () {
    final hal = FakeHal();
    final r = Sketch.compile(
      File('../omniden_app/assets/samples/blink/blink.ino').existsSync()
          ? File('../omniden_app/assets/samples/blink/blink.ino')
                .readAsStringSync()
          : 'void setup() {}\nvoid loop() { delay(500); }\n',
    ).start(hal);
    final sw = Stopwatch()..start();
    r.runFor(const Duration(minutes: 10));
    sw.stop();
    expect(r.error, isNull);
    final factor = 600000 / (sw.elapsedMilliseconds + 1);
    stdout.writeln(
      'Blink: 10 simulated minutes in ${sw.elapsedMilliseconds} ms, about ${factor.round()}x real time',
    );
    expect(factor, greaterThan(100));
  });
}
