import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

SketchError compileError(String src, {Board? board}) {
  board ??= Board.uno;
  try {
    Sketch.compile(src, board: board);
  } on SketchError catch (e) {
    return e;
  }
  fail('expected a compile error');
}

SketchError runtimeError(
  String src, {
  Duration time = const Duration(seconds: 1),
}) {
  final run = Sketch.compile(src).start(FakeHal());
  final state = run.runFor(time);
  expect(state, RunState.failed);
  return run.error!;
}

void main() {
  group('compile errors', () {
    test('an unknown function names it, with line and column', () {
      final e = compileError(
        'void setup() {\n  blinkLed(3);\n}\nvoid loop() {}\n',
      );
      expect(e.kind, SketchErrorKind.unknownName);
      expect(e.message, contains('There is no function called blinkLed'));
      expect(e.loc.line, 2);
      expect(e.loc.column, 3);
    });

    test('a close spelling is suggested', () {
      final e = compileError(
        'void setup() { digitalWrit(13, HIGH); }\nvoid loop() {}\n',
      );
      expect(e.message, contains('Did you mean digitalWrite?'));
    });

    test('an unknown variable', () {
      final e = compileError('void setup() { count = 3; }\nvoid loop() {}\n');
      expect(
        e.message,
        contains('There is no variable or function called count'),
      );
      expect(e.loc.line, 1);
    });

    test('a missing semicolon', () {
      final e = compileError(
        'void setup() {\n  int a = 3\n  a++;\n}\nvoid loop() {}\n',
      );
      expect(e.kind, SketchErrorKind.syntax);
      expect(e.message, contains('Expected ";"'));
      expect(e.loc.line, 3);
    });

    test('a template is named as unsupported and runs elsewhere', () {
      final e = compileError(
        'template <typename T> T twice(T v) { return v * 2; }\nvoid setup() {}\nvoid loop() {}\n',
      );
      expect(e.kind, SketchErrorKind.unsupported);
      expect(
        e.message,
        startsWith('A template is not supported by the offline interpreter.'),
      );
      expect(
        e.message,
        contains('runs exactly when it is compiled on the hub or the computer'),
      );
      expect(e.loc.line, 1);
    });

    test('other unsupported features are named', () {
      expect(
        compileError(
          'union U { int a; float b; };\nvoid setup() {}\nvoid loop() {}\n',
        ).message,
        startsWith('A union is not supported'),
      );
      expect(
        compileError('void setup() { goto end; }\nvoid loop() {}\n').message,
        startsWith('goto is not supported'),
      );
      expect(
        compileError('void setup() { int *p = new int; }\nvoid loop() {}\n')
            .message,
        startsWith(
          'new for anything but one object of a class is not supported',
        ),
      );
      expect(
        compileError(
          'class A {};\nclass B : public A {};\nvoid setup() {}\nvoid loop() {}\n',
        ).message,
        startsWith('Class inheritance is not supported'),
      );
      expect(
        compileError(
          'void setup() { auto f = [](int x) { return x; }; }\nvoid loop() {}\n',
        ).message,
        startsWith(
          'A lambda that returns a value without "-> type" is not supported',
        ),
      );
    });

    test('a library with no model says so', () {
      final e = compileError(
        '#include <TM1637Display.h>\nvoid setup() {}\nvoid loop() {}\n',
      );
      expect(e.kind, SketchErrorKind.unsupported);
      expect(
        e.message,
        contains('no model of the library behind <TM1637Display.h>'),
      );
      expect(e.loc.line, 1);
    });

    test('#error stops with its text', () {
      final e = compileError(
        '#if defined(ESP32)\n#else\n#error "Needs an ESP32"\n#endif\nvoid setup() {}\nvoid loop() {}\n',
      );
      expect(e.kind, SketchErrorKind.preprocessor);
      expect(e.message, contains('Needs an ESP32'));
      expect(e.loc.line, 3);
    });

    test('a sketch without loop() says both are needed', () {
      final e = compileError('void setup() {}\n');
      expect(e.message, contains('needs both setup() and loop()'));
    });

    test('Serial.printf does not exist on the Uno', () {
      final e = compileError(
        'void setup() { Serial.printf("%d", 1); }\nvoid loop() {}\n',
      );
      expect(e.message, contains('printf does not exist on Uno'));
      expect(
        Sketch.compile(
          'void setup() { Serial.printf("%d", 1); }\nvoid loop() {}\n',
          board: Board.esp32,
        ),
        isA<Sketch>(),
      );
    });

    test('wrong argument count', () {
      final e = compileError(
        'int add(int a, int b) { return a + b; }\nvoid setup() { add(1); }\nvoid loop() {}\n',
      );
      expect(e.message, contains('add takes 2 arguments, but 1 was given'));
      expect(e.loc.line, 2);
    });
  });

  group('runtime errors', () {
    test('division by zero names the line', () {
      final e = runtimeError(
        'int zero = 0;\nvoid setup() {\n  int a = 10;\n  int b = a / zero;\n}\nvoid loop() {}\n',
      );
      expect(e.kind, SketchErrorKind.runtime);
      expect(e.message, contains('Division by zero'));
      expect(e.loc.line, 4);
    });

    test('an array index out of bounds says the size', () {
      final e = runtimeError(
        'int values[5];\nvoid setup() {\n  for (int i = 0; i <= 5; i++) values[i] = i;\n}\nvoid loop() {}\n',
      );
      expect(
        e.message,
        'Array index 5 is out of bounds: "values" has 5 elements, numbered 0 to 4.',
      );
      expect(e.loc.line, 3);
    });

    test('a NULL pointer', () {
      final e = runtimeError(
        'int *p = nullptr;\nvoid setup() {\n  *p = 3;\n}\nvoid loop() {}\n',
      );
      expect(e.message, contains('NULL pointer'));
      expect(e.loc.line, 3);
    });

    test('endless recursion', () {
      final e = runtimeError(
        'int down(int n) { return down(n + 1); }\nvoid setup() { down(0); }\nvoid loop() {}\n',
      );
      expect(e.message, contains('Too many function calls inside each other'));
    });

    test('a text that overflows its array', () {
      final e = runtimeError(
        'char buf[4];\nvoid setup() {\n  strcpy(buf, "too long");\n}\nvoid loop() {}\n',
      );
      expect(e.message, contains('needs 9 characters'));
      expect(e.loc.line, 3);
    });

    test('delay inside an interrupt handler', () {
      final hal = FakeHal();
      final run = Sketch.compile(
        'void isr() { delay(10); }\nvoid setup() { attachInterrupt(0, isr, RISING); }\nvoid loop() {}\n',
      ).start(hal);
      hal.setInputAt(1000, 2, true);
      run.runFor(const Duration(milliseconds: 10));
      expect(run.error?.message, contains('An interrupt handler cannot wait'));
    });
  });
}
