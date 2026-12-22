import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

void main() {
  test('a function taking Stream & reads Serial and a SoftwareSerial', () {
    const src = '''
#include <SoftwareSerial.h>
SoftwareSerial link(10, 11);
String a, b;
bool readLine(Stream &s, String &line) {
  while (s.available() > 0) {
    char c = s.read();
    if (c == '\\n') return true;
    line += c;
  }
  return false;
}
void say(Print &p, const char *t) { p.println(t); }
void setup() { Serial.begin(9600); link.begin(9600); }
void loop() {
  if (readLine(Serial, a)) { say(Serial, a.c_str()); a = ""; }
  if (readLine(link, b)) { b = ""; }
}
''';
    final hal = FakeHal();
    final run = Sketch.compile(src).start(hal);
    run.runFor(const Duration(milliseconds: 5));
    hal.sendSerial('hello\n');
    run.runFor(const Duration(milliseconds: 5));
    expect(run.error, isNull, reason: run.error?.describe);
    expect(hal.serialText, 'hello\n');
  });

  test('a Stream cannot be made, and a non-stream is refused', () {
    expect(
      () => Sketch.compile('Stream s; void setup() {} void loop() {}'),
      throwsA(isA<SketchError>()),
    );
    expect(
      () => Sketch.compile('''
#include <Servo.h>
Servo m;
void f(Stream &s) {}
void setup() { f(m); }
void loop() {}
'''),
      throwsA(isA<SketchError>()),
    );
  });
}
