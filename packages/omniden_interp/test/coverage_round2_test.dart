import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// Runs [src] on [board] and returns what it printed, then `!` and the
/// message of the error it stopped with, if any.
String _out(String src, {Board? board, FakeHal? hal, int ms = 100}) {
  board ??= Board.uno;
  hal ??= FakeHal();
  final r = Sketch.compile(src, board: board).start(hal);
  r.runFor(Duration(milliseconds: ms));
  final out = hal.serialText;
  return r.error == null ? out : '$out!${r.error!.message}';
}

/// A sketch whose setup() opens Serial and runs [body], after [before].
String _sk(String body, {String before = ''}) =>
    '$before\nvoid setup() {\n  Serial.begin(9600);\n$body\n}\nvoid loop() {}\n';

SketchError _compileError(String src, {Board? board}) {
  board ??= Board.uno;
  try {
    Sketch.compile(src, board: board);
  } on SketchError catch (e) {
    return e;
  }
  fail('expected a compile error');
}

/// A test that [src] does not compile, with [message] on [line].
void _rejects(
  String name,
  String src,
  String message, {
  required int line,
  Board? board,
}) {
  board ??= Board.uno;
  test(name, () {
    final e = _compileError(src, board: board);
    expect(e.message, contains(message));
    expect(e.loc.line, line);
  });
}

const _loop = '\nvoid loop() {}\n';

/// The bytes a LiquidCrystal_I2C sends, decoded the way the HD44780
/// reads them once it is in 4-bit mode: (is data, byte).
class _LcdBytes implements FakeI2cDevice {
  final List<(bool, int)> sent = [];
  int _last = 0;
  int? _high;
  bool _fourBit = false;

  List<int> get commands => [
    for (final (data, v) in sent)
      if (!data) v,
  ];

  @override
  bool write(List<int> bytes) {
    for (final b in bytes) {
      if (_last & 0x04 != 0 && b & 0x04 == 0) _nibble(b);
      _last = b;
    }
    return true;
  }

  void _nibble(int b) {
    final n = b >> 4;
    if (!_fourBit) {
      if (b & 0x01 == 0 && n == 0x2) _fourBit = true;
      return;
    }
    if (_high == null) {
      _high = n;
      return;
    }
    sent.add((b & 0x01 != 0, (_high! << 4) | n));
    _high = null;
  }

  @override
  List<int> read(int count) => List.filled(count, 0);
}

void main() {
  group('classes and methods', () {
    test('a method calls another method and a function-pointer member by '
        'its bare name', () {
      expect(
        _out(
          _sk(
            '  c.hook = show;\n  c.bump();\n  c.bump();\n  c.fire();\n'
            '  c.hook(7);',
            before:
                'struct Counter {\n'
                '  int n = 0;\n'
                '  void (*hook)(int);\n'
                '  void bump() { n++; report(); }\n'
                '  void report() { Serial.println(n); }\n'
                '  void fire() { hook(n); }\n'
                '};\n'
                'void show(int v) { Serial.print("hook "); Serial.println(v); }\n'
                'Counter c;',
          ),
        ),
        '1\n2\nhook 2\nhook 7\n',
      );
    });

    test('a global function pointer is called by name and through *', () {
      expect(
        _out(
          _sk(
            '  Serial.println(op(21));\n'
            '  int (*q)(int) = twice;\n'
            '  Serial.println(q(4));\n'
            '  Serial.println((*op)(5));',
            before:
                'int twice(int x) { return 2 * x; }\nint (*op)(int) = twice;',
          ),
        ),
        '42\n8\n10\n',
      );
    });

    test('this, ->, and a method that returns this', () {
      expect(
        _out(
          _sk(
            '  P p = {3, 4};\n  Serial.println(p.sum());\n  P* q = &p;\n'
            '  q->x = 10;\n  Serial.println(q->sum());\n'
            '  Serial.println(p.self()->x);',
            before:
                'struct P { int x; int y;\n'
                '  int sum() { return this->x + (*this).y; }\n'
                '  P* self() { return this; } };',
          ),
        ),
        '7\n14\n10\n',
      );
    });

    test('a method calls its sibling as Class::method()', () {
      expect(
        _out(
          _sk(
            '  A a;\n  Serial.println(a.quad());',
            before:
                'struct A { int v = 2; int dbl() { return v * 2; }\n'
                '  int quad() { return A::dbl() * 2; } };',
          ),
        ),
        '8\n',
      );
    });

    test('a static data member is read and written through its class', () {
      expect(
        _out(
          _sk(
            '  Serial.println(Cfg::level);\n  Cfg::level = 9;\n'
            '  Serial.println(Cfg::level);',
            before: 'struct Cfg { static int level; };\nint Cfg::level = 4;',
          ),
        ),
        '4\n9\n',
      );
    });

    test('a constructor declared in the class and defined outside it with '
        'an initializer list', () {
      expect(
        _out(
          _sk(
            '  A a(2);\n  Serial.println(a.x);\n  led.on();',
            before:
                'struct A { int x; A(int v); };\n'
                'A::A(int v) : x(v * 3) {}\n'
                'class Led { public: Led(int p); void on(); int pin; };\n'
                'Led::Led(int p) { pin = p; }\n'
                'void Led::on() { Serial.println(pin); }\n'
                'Led led(13);',
          ),
        ),
        '6\n13\n',
      );
    });

    test('an enum class with an underlying type has its size and values', () {
      expect(
        _out(
          _sk(
            '  Mode m = Mode::Blink;\n  Serial.println((int)m);\n'
            '  Serial.println(sizeof(Mode));\n  Serial.println(C);',
            before:
                'enum class Mode : uint8_t { Off, On = 5, Blink };\n'
                'enum E { A = 1 << 3, B = A | 2, C };',
          ),
        ),
        '6\n1\n11\n',
      );
    });
  });

  group('making objects', () {
    test('a struct copied with ( ) keeps its values, and default member '
        'values fill the rest', () {
      expect(
        _out(
          _sk(
            '  P a;\n  a.x = 1;\n  P b(a);\n  Serial.println(b.x);\n'
            '  Serial.println(b.y);\n  P c{};\n  Serial.println(c.y);\n'
            '  P d;\n  Serial.println(d.x);',
            before: 'struct P { int x = 5; int y = 6; };',
          ),
        ),
        '1\n6\n6\n5\n',
      );
    });

    test('every element of an array of objects runs its constructor', () {
      expect(
        _out(
          _sk(
            '  L ls[3];\n  Serial.println(ls[2].pin);',
            before: 'struct L { int pin; L() { pin = 13; Serial.print("ctor "); } };',
          ),
        ),
        'ctor ctor ctor 13\n',
      );
    });

    test('a constructor runs for braces, for = value and for a temporary', () {
      expect(
        _out(
          _sk(
            '  V a{4};\n  Serial.println(a.v);\n  V b = 5;\n'
            '  Serial.println(b.v);\n  V c = V(6);\n  Serial.println(c.v);',
            before: 'struct V { int v; V(int x) { v = x * 10; } };',
          ),
        ),
        '40\n50\n60\n',
      );
    });

    test('a function returns a struct from a list in braces', () {
      expect(
        _out(
          _sk(
            '  P p = make();\n  Serial.println(p.y);',
            before: 'struct P { int x; int y; };\nP make() { return {3, 4}; }',
          ),
        ),
        '4\n',
      );
    });

    test('a scalar set from braces takes the one value, or zero', () {
      expect(
        _out(
          _sk(
            '  int a = {7};\n  Serial.println(a);\n  int b{};\n'
            '  Serial.println(b);',
          ),
        ),
        '7\n0\n',
      );
    });

    test('auto globals take the type of their value', () {
      expect(
        _out(
          _sk(
            '  Serial.println(g);\n  Serial.println(h);\n'
            '  Serial.println(sizeof(g));\n  Serial.println(k);',
            before: 'auto g = 5;\nauto h = 2.5;\nconst auto k = 7;',
          ),
        ),
        '5\n2.50\n2\n7\n',
      );
    });
  });

  group('mistakes in classes and calls stop with a message', () {
    _rejects(
      'an unknown method on a struct',
      'struct P { int x; };\nvoid setup() { P p; p.go(); }$_loop',
      'P has no method called go.',
      line: 2,
    );
    _rejects(
      'an unknown String method',
      'void setup() { String s = "a"; s.shout(); }$_loop',
      'String has no method called shout.',
      line: 1,
    );
    _rejects(
      'a method the library model does not have',
      'void setup() { Serial.blink(); }$_loop',
      "HardwareSerial has no method called blink in the offline interpreter's model",
      line: 1,
    );
    _rejects(
      'a method called on a number',
      'void setup() { int a = 3; a.go(); }$_loop',
      '.go() needs an object, but this is a int.',
      line: 1,
    );
    _rejects(
      'an unknown method through the class name',
      'struct P { int x; };\nvoid setup() { P::nope(); }$_loop',
      'P has no method called nope.',
      line: 2,
    );
    _rejects(
      '-> on an object that is not a pointer',
      'struct P { int x; };\nvoid setup() { P p; p->x = 1; }$_loop',
      '-> needs a pointer, but this is a P.',
      line: 2,
    );
    _rejects(
      'a function declared but never given a body',
      'void f();\nvoid setup() { f(); }$_loop',
      'The function f is declared but never given a body.',
      line: 2,
    );
    _rejects(
      'no overload takes that many arguments',
      'void f(int a) {}\nvoid f(int a, int b) {}\nvoid setup() { f(1, 2, 3); }$_loop',
      'No version of f takes 3 arguments.',
      line: 3,
    );
    _rejects(
      'calling a number',
      'void setup() { int a = 3; a(); }$_loop',
      'This is a int, not a function, so it cannot be called.',
      line: 1,
    );
    _rejects(
      'a function pointer called with the wrong count',
      'int g(int x) { return x; }\nvoid setup() { int (*p)(int) = g; p(1, 2); }$_loop',
      'This function takes 1 arguments, but 2 were given.',
      line: 2,
    );
    _rejects(
      'a list in braces where a pin number goes',
      'void setup() { digitalWrite({13}, HIGH); }$_loop',
      'digitalWrite does not take a list in braces.',
      line: 1,
    );
    _rejects(
      'a method named without ( )',
      'struct P { int x; int get() { return x; } };\nvoid setup() { P p; int v = p.get; }$_loop',
      'get is a method of P, so it needs ( ) to be called.',
      line: 2,
    );
    _rejects(
      'an unknown member',
      'struct P { int x; };\nvoid setup() { P p; p.y = 3; }$_loop',
      'P has no member called y.',
      line: 2,
    );
    _rejects(
      'String.length without ( )',
      'void setup() { String s = "ab"; int n = s.length; }$_loop',
      'length is a method, so it needs ( ) to be called, such as .length().',
      line: 1,
    );
    _rejects(
      'a member of a number',
      'void setup() { int a = 3; int b = a.x; }$_loop',
      '.x needs a struct or an object, but this is a int.',
      line: 1,
    );
    _rejects(
      'an int built from two values',
      'void setup() { int a(1, 2); }$_loop',
      'A int takes one value, but 2 were given.',
      line: 1,
    );
    _rejects(
      'an array set with ( )',
      'void setup() { int a[3](1); }$_loop',
      'An array is set with a list in braces, not ( ).',
      line: 1,
    );
    _rejects(
      'a struct set from a number',
      'struct P { int x; };\nvoid setup() { P p = 5; }$_loop',
      'A int cannot be used as a P.',
      line: 2,
    );
    _rejects(
      'an int array set from text',
      'void setup() { int a[4] = "abc"; }$_loop',
      'Only a char array can be set from text.',
      line: 1,
    );
    _rejects(
      'text longer than its char array',
      'void setup() { char a[3] = "abcd"; }$_loop',
      'The text has 4 characters but the array has room for 3.',
      line: 1,
    );
    _rejects(
      'more values than array elements',
      'void setup() { int a[2] = {1, 2, 3}; }$_loop',
      'The array has 2 elements but 3 values were given.',
      line: 1,
    );
    _rejects(
      'more values than struct members',
      'struct P { int x; int y; };\nvoid setup() { P p = {1, 2, 3}; }$_loop',
      'P has 2 members, but 3 values were given.',
      line: 2,
    );
    _rejects(
      'two values in braces for an int',
      'void setup() { int c = {1, 2}; }$_loop',
      'A int takes one value in braces.',
      line: 1,
    );
    _rejects(
      'an out-of-class method of an unknown class',
      'void Ghost::go() {}\nvoid setup() {}$_loop',
      'There is no class called "Ghost".',
      line: 1,
    );
    _rejects(
      'a method defined twice',
      'struct A { void go() {} };\nvoid A::go() {}\nvoid setup() {}$_loop',
      'The method A::go is defined twice.',
      line: 2,
    );
    _rejects(
      'a function defined twice',
      'void f() {}\nvoid f() {}\nvoid setup() {}$_loop',
      'The function f is defined twice.',
      line: 2,
    );
    _rejects(
      'a function that returns an array',
      'int f()[3];\nvoid setup() {}$_loop',
      'A function cannot return an array.',
      line: 1,
    );
    _rejects(
      'a struct defined twice',
      'struct A { int x; };\nstruct A { int y; };\nvoid setup() {}$_loop',
      'The struct A is defined twice.',
      line: 2,
    );
    _rejects(
      'a struct with no closing brace',
      'struct A { int x;\nvoid setup() {}$_loop',
      'This struct is missing its closing "}".',
      line: 1,
    );
    _rejects(
      'a member declared twice',
      'struct A { int x; int x; };\nvoid setup() {}$_loop',
      'The member x is declared twice in A.',
      line: 1,
    );
    _rejects(
      'an initializer list entry without ( )',
      'struct A { int x; A() : x = 4 {} };\nvoid setup() {}$_loop',
      'Expected "(" after x in the initializer list.',
      line: 1,
    );
    _rejects(
      'an initializer list naming an unknown member',
      'struct A { int x; A() : y(4) {} };\nvoid setup() {}$_loop',
      'A has no member called y.',
      line: 1,
    );
    _rejects(
      'an enum based on a float',
      'enum class Mode : float { Off };\nvoid setup() {}$_loop',
      'Expected an integer type for the enum.',
      line: 1,
    );
    _rejects(
      'an enum value that is not a constant',
      'int k = 3;\nenum E { A = k };\nvoid setup() {}$_loop',
      'The value of A must be a whole-number constant.',
      line: 2,
    );
    _rejects(
      'an unknown enum',
      'void setup() { enum Nope x; }$_loop',
      'There is no enum called Nope.',
      line: 1,
    );
    _rejects(
      'a pure virtual method',
      'class S { public: virtual int read() = 0; };\nvoid setup() {}$_loop',
      'A pure virtual method (= 0) is not supported',
      line: 1,
    );
    _rejects(
      'operator overloading',
      'struct V { int x; V operator+(V o) { return V{x + o.x}; } };\nvoid setup() {}$_loop',
      'Operator overloading is not supported',
      line: 1,
    );
    _rejects(
      'a bit-field',
      'struct F { int a : 3; };\nvoid setup() {}$_loop',
      'A bit-field is not supported',
      line: 1,
    );
    _rejects(
      'exceptions',
      'void setup() { try { } catch (...) {} }$_loop',
      'Exceptions (try, catch and throw) is not supported',
      line: 1,
    );
    _rejects(
      'inline assembly',
      'void setup() { asm("nop"); }$_loop',
      'Inline assembly is not supported',
      line: 1,
    );
    _rejects(
      'the standard library',
      'void setup() { std::vector<int> v; }$_loop',
      'The C++ standard library (std::) is not supported',
      line: 1,
    );
    _rejects(
      'a designated initializer',
      'struct P { int x; int y; };\nvoid setup() { P p = {.x = 1, .y = 2}; }$_loop',
      'A designated initializer (.name = value) is not supported',
      line: 2,
    );
    _rejects(
      'wide characters',
      'void setup() { wchar_t c = L\'a\'; }$_loop',
      'Wide characters (wchar_t) is not supported',
      line: 1,
    );
    _rejects(
      'a template class',
      'void setup() { Array<int> a; }$_loop',
      'A template function call (Array<...>) is not supported',
      line: 1,
    );
    _rejects(
      'a function that returns a reference',
      'int g = 0;\nint& ref() { return g; }\nvoid setup() { ref() = 5; }$_loop',
      'A function that returns a reference is not supported',
      line: 2,
    );
    _rejects(
      'a static member of a library class',
      '#include <Wire.h>\nvoid setup() { int v = TwoWire::x; }$_loop',
      'TwoWire::x is not supported',
      line: 2,
    );
    _rejects(
      'a member of an unknown class',
      'void setup() { int v = Nope::y; }$_loop',
      'There is no class, struct or enum called Nope.',
      line: 1,
    );
    _rejects(
      'a static member the struct does not have',
      'struct P { int x; };\nvoid setup() { int v = P::y; }$_loop',
      'P has no member called y.',
      line: 2,
    );
    _rejects(
      'a HardwareSerial made in the sketch',
      'void setup() { HardwareSerial s; }$_loop',
      'A HardwareSerial cannot be made in a sketch; use Serial.',
      line: 1,
    );
    _rejects(
      'the ESP object made in the sketch',
      'void setup() { EspClass e; }$_loop',
      'Use the ESP object.',
      line: 1,
      board: Board.esp8266,
    );
    _rejects(
      'printing a struct',
      'struct P { int x; };\nvoid setup() { P p; Serial.println(p); }$_loop',
      'print cannot show a P.',
      line: 2,
    );
    _rejects(
      'F() with a number',
      'void setup() { Serial.println(F(5)); }$_loop',
      'F() takes text in double quotes.',
      line: 1,
    );
  });

  group('expressions', () {
    test('a String is read and written by index, and past its end reads 0', () {
      expect(
        _out(
          _sk(
            '  String s = "hello";\n  Serial.println(s[1]);\n'
            "  s[0] = 'J';\n  Serial.println(s);\n  char c = s[10];\n"
            '  Serial.println((int)c);',
          ),
        ),
        'e\nJello\n0\n',
      );
    });

    test('floats, null pointers, arrays and function pointers as '
        'conditions', () {
      expect(
        _out(
          _sk(
            '  float f = 0.5;\n  int* p = NULL;\n  int a[2];\n'
            '  void (*fp)() = NULL;\n'
            '  if (f) Serial.println("float");\n'
            '  if (!p) Serial.println("null");\n'
            '  if (a) Serial.println("array");\n'
            '  if (fp) Serial.println("fp"); else Serial.println("no fp");\n'
            '  while (0.0) {}\n'
            '  Serial.println(f && p ? 1 : 0);\n  Serial.println(!f);',
          ),
        ),
        'float\nnull\narray\nno fp\n0\n0\n',
      );
    });

    test('?: picks a String, a pointer or NULL', () {
      expect(
        _out(
          _sk(
            '  String s = "a";\n  bool c = true;\n'
            '  String r = c ? s : "lit";\n  Serial.println(r);\n'
            '  int x[2] = {4, 5};\n  int* p = c ? x : NULL;\n'
            '  Serial.println(*p);\n  int* q = c ? NULL : x;\n'
            '  Serial.println(q == NULL);\n  int* r2 = c ? x + 1 : x;\n'
            '  Serial.println(*r2);',
          ),
        ),
        'a\n4\n1\n5\n',
      );
    });

    test('float comparisons and +f', () {
      expect(
        _out(
          _sk(
            '  float a = 1.5, b = 2.5;\n  Serial.println(a <= b);\n'
            '  Serial.println(a >= b);\n  Serial.println(a != b);\n'
            '  Serial.println(b - a);\n  double d = 2.0;\n'
            '  Serial.println(d != 2.0);\n  Serial.println(+a);',
          ),
        ),
        '1\n0\n1\n1.00\n0\n1.50\n',
      );
    });

    test('unsigned long and unsigned long long compare as unsigned', () {
      expect(
        _out(
          _sk(
            '  unsigned long a = 4000000000UL, b = 5;\n'
            '  Serial.println(a < b);\n  Serial.println(a <= b);\n'
            '  Serial.println(a >= b);\n  Serial.println(b <= a);\n'
            '  unsigned long long x = 0xFFFFFFFFFFFFFFFFULL, y = 1;\n'
            '  Serial.println(x < y);\n  Serial.println(x <= y);\n'
            '  Serial.println(x >= y);\n  Serial.println(y <= x);',
          ),
        ),
        '0\n0\n1\n1\n0\n0\n1\n1\n',
      );
    });

    test('pointer arithmetic: difference, n + p, += and -=', () {
      expect(
        _out(
          _sk(
            '  int a[5];\n  int* p = &a[4];\n  int* q = a;\n'
            '  Serial.println(p - q);\n  Serial.println(p > q);\n'
            '  int* r = 2 + q;\n  Serial.println(r - q);\n  r += 2;\n'
            '  Serial.println(r - q);\n  r -= 3;\n  Serial.println(r - q);',
          ),
        ),
        '4\n1\n2\n4\n1\n',
      );
    });

    test('String += appends a number, a char and a float', () {
      expect(
        _out(
          _sk(
            '  String s = "n";\n  s += 5;\n'
            "  s += 'c';\n  s += 2.5;\n  Serial.println(s);",
          ),
        ),
        'n5c2.50\n',
      );
    });

    test('bool++ sets it to true', () {
      expect(
        _out(
          _sk(
            '  bool b = false;\n  b++;\n  Serial.println(b);\n  b++;\n'
            '  Serial.println(b);',
          ),
        ),
        '1\n1\n',
      );
    });

    test('(void)x and return of a void call', () {
      expect(
        _out(
          _sk(
            '  int a = 3;\n  (void)a;\n  f();\n  Serial.println("after");',
            before:
                'void g() { Serial.println("g"); }\nvoid f() { return g(); }',
          ),
        ),
        'g\nafter\n',
      );
    });

    test('sizeof an array parameter is the size of a pointer', () {
      expect(
        _out(
          _sk(
            '  int x[4];\n  f(x);',
            before: 'void f(int a[]) { Serial.println(sizeof(a)); }',
          ),
        ),
        '2\n',
      );
      expect(
        _out(
          _sk(
            '  int x[4];\n  f(x);',
            before: 'void f(int a[]) { Serial.println(sizeof(a)); }',
          ),
          board: Board.esp32,
        ),
        '4\n',
      );
    });

    test('a negative shift amount stops the run on its line', () {
      final hal = FakeHal();
      final r = Sketch.compile(
        'void setup() {\n  Serial.begin(9600);\n  int n = -1;\n'
        '  Serial.println("go");\n  int x = 1 << n;\n}\nvoid loop() {}\n',
      ).start(hal);
      r.runFor(const Duration(milliseconds: 10));
      expect(hal.serialText, 'go\n');
      expect(r.error!.message, 'A shift by a negative amount (-1).');
      expect(r.error!.loc.line, 5);
      expect(r.error!.isRuntime, isTrue);
      expect(
        _out(_sk('  int n = -2;\n  int x = 8 >> n;')),
        '!A shift by a negative amount (-2).',
      );
    });

    test('calling a NULL function pointer stops the run', () {
      expect(
        _out(
          _sk(
            '  Serial.println("before");\n  cb();',
            before: 'void (*cb)() = NULL;',
          ),
        ),
        'before\n!This calls a function pointer that is NULL.',
      );
    });
  });

  group('mistakes in expressions stop with a message', () {
    _rejects(
      'this outside a method',
      'void setup() { int* p = this; }$_loop',
      '"this" can only be used inside a class method.',
      line: 1,
    );
    _rejects(
      'a function used as a number',
      'int g() { return 1; }\nvoid setup() { int x = g; }$_loop',
      'The function g cannot be used as a int.',
      line: 2,
    );
    _rejects(
      'a struct as a condition',
      'struct P { int x; };\nvoid setup() { P p; if (p) {} }$_loop',
      'A P cannot be used as a true or false condition.',
      line: 2,
    );
    _rejects(
      '?: with a struct and a number',
      'struct P { int x; };\nvoid setup() { P p; int v = true ? p : 3; }$_loop',
      'The two choices of ?: have different types (P and int).',
      line: 2,
    );
    _rejects(
      'the address of a number',
      'void setup() { int* p = &5; }$_loop',
      '& needs a variable to take the address of.',
      line: 1,
    );
    _rejects(
      '* on a number',
      'void setup() { int a = 3; int b = *a; }$_loop',
      '* needs a pointer, but this is a int.',
      line: 1,
    );
    _rejects(
      '* on a void pointer',
      'void setup() { int a = 3; void* p = &a; int b = *p; }$_loop',
      'A void pointer must be cast to a type before reading it.',
      line: 1,
    );
    _rejects(
      'an index on a void pointer',
      'void setup() { int a[3]; void* p = a; int x = p[0]; }$_loop',
      'A void pointer must be cast before indexing it.',
      line: 1,
    );
    _rejects(
      'an index on a number',
      'void setup() { int a = 3; int x = a[0]; }$_loop',
      '[ ] needs an array, a pointer or a String, but this is a int.',
      line: 1,
    );
    _rejects(
      'a float index',
      'void setup() { int a[3]; a[1.5] = 2; }$_loop',
      'An array index must be a whole number.',
      line: 1,
    );
    _rejects(
      '~ on a float',
      'void setup() { float f = 1.5; float g = ~f; }$_loop',
      '~ works only on whole numbers, not on a float.',
      line: 1,
    );
    _rejects(
      '- on a String',
      'void setup() { String s; int v = -s; }$_loop',
      '- needs a number, but this is a String.',
      line: 1,
    );
    _rejects(
      '++ on a number',
      'void setup() { 5++; }$_loop',
      '++ needs a variable.',
      line: 1,
    );
    _rejects(
      '-- on a bool',
      'void setup() { bool b = true; b--; }$_loop',
      '-- cannot be used on a bool.',
      line: 1,
    );
    _rejects(
      '++ on a String',
      'void setup() { String s; s++; }$_loop',
      '++ needs a number or a pointer, but this is a String.',
      line: 1,
    );
    _rejects(
      'a String compared with a number',
      'void setup() { String s = "a"; if (s == 5) {} }$_loop',
      'A String can only be compared with text.',
      line: 1,
    );
    _rejects(
      '< on structs',
      'struct P { int x; };\nvoid setup() { P a, b; if (a < b) {} }$_loop',
      '< cannot be used with a P.',
      line: 2,
    );
    _rejects(
      'a shift by a float',
      'void setup() { int a = 1 << 1.5; }$_loop',
      'A shift amount must be a whole number.',
      line: 1,
    );
    _rejects(
      '% on floats',
      'void setup() { float a = 5.5; float b = a % 2; }$_loop',
      'Use fmod() for the remainder of a float.',
      line: 1,
    );
    _rejects(
      'two pointers added',
      'void setup() { int a[2]; int* p = a; int* q = p + p; }$_loop',
      '+ cannot be used on two pointers.',
      line: 1,
    );
    _rejects(
      'a pointer multiplied',
      'void setup() { int a[2]; int* p = a; int* q = p * 2; }$_loop',
      '* cannot be used on a pointer.',
      line: 1,
    );
    _rejects(
      'a pointer *=',
      'void setup() { int a[2]; int* p = a; p *= 2; }$_loop',
      '*= cannot be used on a pointer.',
      line: 1,
    );
    _rejects(
      'assigning to a number',
      'void setup() { 5 = 3; }$_loop',
      'The left side of = must be a variable.',
      line: 1,
    );
    _rejects(
      '+= on a struct',
      'struct P { int x; };\nvoid setup() { P a; a += 1; }$_loop',
      '+= needs numbers on both sides.',
      line: 2,
    );
    _rejects(
      'a number cast to a pointer',
      'void setup() { int* p = (int*)1234; }$_loop',
      'Turning a number into a memory address (a cast from int to int*)',
      line: 1,
    );
    _rejects(
      'an array cast to a number',
      'void setup() { int a[2]; long v = (long)a; }$_loop',
      'Using a memory address as a number (a cast from int[2] to long)',
      line: 1,
    );
  });

  group('mistakes in statements stop with a message', () {
    _rejects(
      'break outside a loop',
      'void setup() { break; }$_loop',
      'break can only be used inside a loop or a switch.',
      line: 1,
    );
    _rejects(
      'continue outside a loop',
      'void setup() { continue; }$_loop',
      'continue can only be used inside a loop.',
      line: 1,
    );
    _rejects(
      'a range for over a number',
      'void setup() { int n = 3; for (int x : n) {} }$_loop',
      'A range for loop over a int is not supported',
      line: 1,
    );
    _rejects(
      'a switch on a float',
      'void setup() { float f = 1; switch (f) { case 1: break; } }$_loop',
      'switch needs a whole number or a char, not a float.',
      line: 1,
    );
    _rejects(
      'case outside a switch',
      'void setup() { case 1: ; }$_loop',
      'case can only be used inside a switch.',
      line: 1,
    );
    _rejects(
      'two default labels',
      'void setup() { switch (1) { default: break; default: break; } }$_loop',
      'This switch has two default labels.',
      line: 1,
    );
    _rejects(
      'a case that is not a constant',
      'void setup() { int k = 2; switch (1) { case k: break; } }$_loop',
      'A case value must be a constant whole number or char.',
      line: 1,
    );
    _rejects(
      'the same case twice',
      'void setup() { switch (1) { case 1: break; case 1: break; } }$_loop',
      'The case 1 appears twice in this switch.',
      line: 1,
    );
    _rejects(
      'return with no value from an int function',
      'int f() { return; }\nvoid setup() {}$_loop',
      'This function must return a int.',
      line: 1,
    );
    _rejects(
      'return with a value from a void function',
      'void f() { return 5; }\nvoid setup() {}$_loop',
      'A void function cannot return a value.',
      line: 1,
    );
    _rejects(
      'a local auto with no value',
      'void setup() { auto x; }$_loop',
      'auto needs a value to take its type from.',
      line: 1,
    );
    _rejects(
      'a global auto with no value',
      'auto g;\nvoid setup() {}$_loop',
      'auto needs a value to take its type from.',
      line: 1,
    );
    _rejects(
      'a name declared twice in one block',
      'void setup() { int a = 1; int a = 2; }$_loop',
      'a is declared twice in the same block.',
      line: 1,
    );
    _rejects(
      'a static auto',
      'void setup() { static auto x = 3; }$_loop',
      'A static auto or reference variable is not supported',
      line: 1,
    );
    _rejects(
      'a reference with nothing to refer to',
      'void setup() { int& r; }$_loop',
      'A reference must be set to a variable when it is declared.',
      line: 1,
    );
    _rejects(
      'do without while',
      'void setup() { do { } until (1); }$_loop',
      'Expected "while" after the body of do.',
      line: 1,
    );
  });

  group('the lexer', () {
    test('a backslash continues a macro and a // comment', () {
      expect(
        _out(
          '#define SUM(a, b) \\\n  ((a) + \\\n   (b))\n'
          '/* a block\n   comment */\n'
          'void setup() { Serial.begin(9600); Serial.println(SUM(2, 3)); // tail \\\n'
          '  this line is still the comment\n'
          '  Serial.println("after");\n}\nvoid loop() {}\n',
        ),
        '5\nafter\n',
      );
    });

    test('a backslash at a line end joins text over two lines', () {
      expect(
        _out(
          'void setup() { Serial.begin(9600); Serial.println("ab\\\ncd"); }$_loop',
        ),
        'abcd\n',
      );
    });

    test('digit separators, float suffixes and a leading point', () {
      expect(
        _out(
          _sk(
            "  long a = 1'000'000;\n  Serial.println(a);\n"
            '  float f = 1.5e2f;\n  Serial.println(f);\n'
            '  double d = 2E-1;\n  Serial.println(d, 3);\n'
            '  float g = .5;\n  Serial.println(g);\n'
            '  float h = 5.;\n  Serial.println(h);',
          ),
        ),
        '1000000\n150.00\n0.200\n0.50\n5.00\n',
      );
    });

    test('octal, hex and the escapes \\? \\e \\a \\v \\f', () {
      expect(
        _out(
          _sk(
            r"  Serial.println((int)'\101');"
            '\n'
            r"  Serial.println((int)'\x41');"
            '\n'
            r"  Serial.println((int)'\?');"
            '\n'
            r"  Serial.println((int)'\e');"
            '\n'
            r"  Serial.println((int)'\a');"
            '\n'
            r"  Serial.println((int)'\v');"
            '\n'
            r"  Serial.println((int)'\f');"
            '\n'
            r"  Serial.println((int)'\xff');"
            '\n'
            r'  char s[] = "A\x42\103|";'
            '\n'
            '  Serial.println(s);',
          ),
        ),
        '65\n65\n63\n27\n7\n11\n12\n-1\nABC|\n',
      );
    });

    test('UTF-8 text is its bytes', () {
      expect(
        _out(_sk('  const char* s = "°C é";\n  Serial.println(strlen(s));')),
        '6\n',
      );
    });

    test('a two-character constant and a raw string', () {
      expect(
        _out(
          _sk(
            "  int c = 'ab';\n  Serial.println(c);\n"
            r'  Serial.println(R"(a\nb)");',
          ),
        ),
        '24930\na\\nb\n',
      );
    });

    test('each literal takes the smallest type that holds it', () {
      expect(
        _out(
          _sk(
            '  Serial.println(sizeof(1L));\n  Serial.println(sizeof(1LL));\n'
            '  Serial.println(sizeof(1u));\n'
            '  Serial.println(sizeof(40000));\n'
            '  Serial.println(sizeof(0xFFFF));\n'
            '  Serial.println(sizeof(0x10000));\n'
            '  Serial.println(0b1010);\n  Serial.println(017);',
          ),
        ),
        '4\n8\n2\n4\n2\n4\n10\n15\n',
      );
      expect(
        _out(
          _sk(
            '  Serial.println(sizeof(4000000000));\n'
            '  Serial.println(sizeof(0xFFFFFFFF));\n'
            '  Serial.println(sizeof(0x100000000));\n'
            '  Serial.println(0xFFFFFFFFFFFFFFFFULL);',
          ),
          board: Board.esp32,
        ),
        '8\n4\n8\n18446744073709551615\n',
      );
    });

    _rejects(
      'a block comment never closed',
      'void setup() {}\n/* never closed\nvoid loop() {}\n',
      'This comment is never closed with */.',
      line: 2,
    );
    _rejects(
      'a stray character',
      'void setup() { int a = 3 @ 4; }$_loop',
      'The character "@" does not belong in a sketch.',
      line: 1,
    );
    _rejects(
      'letters inside a number',
      'void setup() { int a = 12abc; }$_loop',
      'The number "12abc" is not written correctly.',
      line: 1,
    );
    _rejects(
      'an 9 in an octal number',
      'void setup() { int a = 09; }$_loop',
      'The number "09" is not written correctly.',
      line: 1,
    );
    _rejects(
      'a number too large for 64 bits',
      'void setup() { unsigned long long a = 99999999999999999999; }$_loop',
      'The number 99999999999999999999 is too large for any integer type.',
      line: 1,
    );
    _rejects(
      r'\x with no hex digits',
      "void setup() { char c = '\\xg'; }$_loop",
      r'"\x" needs hex digits after it.',
      line: 1,
    );
    _rejects(
      'an unknown escape',
      "void setup() { char c = '\\q'; }$_loop",
      r'Unknown escape "\q".',
      line: 1,
    );
    _rejects(
      'text with no closing quote',
      'void setup() { Serial.println("abc); }$_loop',
      'This text is missing its closing quote (").',
      line: 1,
    );
    _rejects(
      'an empty character constant',
      "void setup() { char c = ''; }$_loop",
      "Empty character constant ''.",
      line: 1,
    );
    _rejects(
      'a character with no closing quote',
      "void setup() { char c = 'a; }$_loop",
      "This character is missing its closing quote (').",
      line: 1,
    );
    _rejects(
      'a raw string never closed',
      'void setup() { Serial.println(R"(abc); }$_loop',
      'This raw string is never closed.',
      line: 1,
    );
  });

  group('the preprocessor', () {
    test('#if arithmetic, defined, true and unknown names', () {
      expect(
        _out(
          '#if (1 << 4) + (32 >> 1) - 2 * 3 == 26 && (7 / 2) == 3 && '
          '(7 % 4) == 3 && ~0 == -1 && (5 > 3 ? 1 : 0)\n'
          '#define A 1\n#else\n#define A 0\n#endif\n'
          '#if defined(A) && defined A && !defined(NOPE)\n#define B 1\n#endif\n'
          '#if true\n#define C 1\n#endif\n'
          '#if NOT_DEFINED_NAME == 0\n#define D 1\n#endif\n'
          '#if __has_include(<Nope.h>)\n#define E 1\n#else\n#define E 0\n#endif\n'
          '#if -1 < 0u\n#define F 1\n#else\n#define F 0\n#endif\n'
          '#if 0xFFFFFFFFFFFFFFFFu / 2 == 0x7FFFFFFFFFFFFFFF && '
          '0xFFFFFFFFFFFFFFFFu % 10 == 5 && (-7 / 2) == -3 && (-7 % 2) == -1 '
          '&& +3 == 3\n#define G 1\n#else\n#define G 0\n#endif\n'
          'void setup() { Serial.begin(9600); Serial.print(A); Serial.print(B); '
          'Serial.print(C); Serial.print(D); Serial.print(E); Serial.print(F); '
          'Serial.println(G); }$_loop',
        ),
        '1111001\n',
      );
    });

    test('a function-like macro in #if, #elif, #undef and #ifndef', () {
      expect(
        _out(
          '#define VER(a, b) ((a) * 100 + (b))\n'
          '#if VER(1, 5) >= 105\n#define NEW 1\n#else\n#define NEW 0\n#endif\n'
          '#define A 2\n#if A == 1\n#define R 10\n#elif A == 2\n#define R 20\n'
          '#else\n#define R 30\n#endif\n#undef A\n'
          '#ifndef A\n#define S 1\n#endif\n#ifdef A\n#define S 2\n#endif\n'
          'void setup() { Serial.begin(9600); Serial.println(NEW); '
          'Serial.println(R); Serial.println(S); }$_loop',
        ),
        '1\n20\n1\n',
      );
    });

    test('variadic macros pass all their arguments', () {
      expect(
        _out(
          '#define LOG(...) Serial.println(__VA_ARGS__)\n'
          '#define SHOW(fmt, ...) Serial.printf(fmt, __VA_ARGS__)\n'
          'void setup() { Serial.begin(9600); LOG("hi"); LOG(42, HEX); '
          r'SHOW("%d-%d\n", 1, 2); }'
          '$_loop',
          board: Board.esp32,
        ),
        'hi\n2A\n1-2\n',
      );
    });

    test('# makes text and ## joins tokens', () {
      expect(
        _out(
          '#define STR(x) #x\n#define XSTR(x) STR(x)\n#define CAT(a, b) a##b\n'
          '#define CAT3(a, b) a ## b ## 1\n#define PIN 13\n'
          'void setup() { Serial.begin(9600); int CAT(my, Var) = 5; '
          'Serial.println(myVar); Serial.println(STR(hello world)); '
          'Serial.println(XSTR(PIN)); Serial.println(CAT(1, 2) + 1); '
          'int CAT3(x, y) = 3; Serial.println(xy1); }$_loop',
        ),
        '5\nhello world\n13\n13\n3\n',
      );
    });

    test('#warning, #pragma and #line are accepted', () {
      expect(
        _out(
          '#warning careful\n#pragma once\n#line 50\n'
          'void setup() { Serial.begin(9600); Serial.println("ran"); }$_loop',
        ),
        'ran\n',
      );
    });

    test('__FILE__, __DATE__, __TIME__ and __LINE__', () {
      final lines = _out(
        'void setup() {\n  Serial.begin(9600);\n  Serial.println(__FILE__);\n'
        '  Serial.println(__DATE__);\n  Serial.println(__TIME__);\n'
        '  Serial.println(__LINE__);\n}\nvoid loop() {}\n',
      ).split('\n');
      expect(lines[0], endsWith('.ino'));
      expect(lines[1], matches(RegExp(r'^[A-Z][a-z]{2} [ \d]\d \d{4}$')));
      expect(lines[2], matches(RegExp(r'^\d\d:\d\d:\d\d$')));
      expect(lines[3], '6');
    });

    _rejects(
      'division by zero in #if',
      '#if 1 / 0\n#endif\nvoid setup() {}$_loop',
      'Division by zero in #if.',
      line: 1,
    );
    _rejects(
      'remainder by zero in #if',
      '#if 1 % 0\n#endif\nvoid setup() {}$_loop',
      'Division by zero in #if.',
      line: 1,
    );
    _rejects(
      'an #if that ends early',
      '#if 1 +\n#endif\nvoid setup() {}$_loop',
      'This #if condition is not a whole-number expression',
      line: 1,
    );
    _rejects(
      'an #if ?: with no :',
      '#if 1 ? 2\n#endif\nvoid setup() {}$_loop',
      'This #if condition is not a whole-number expression',
      line: 1,
    );
    _rejects(
      'an #if with no #endif',
      '#if 1\nvoid setup() {}$_loop',
      'An #if has no matching #endif.',
      line: 4,
    );
    _rejects(
      '#define with no name',
      '#define\nvoid setup() {}$_loop',
      '#define needs a name.',
      line: 1,
    );
    _rejects(
      'a macro parameter that is a number',
      '#define F(a, 3) a\nvoid setup() {}$_loop',
      'The macro F has a bad parameter list.',
      line: 1,
    );
    _rejects(
      'a macro parameter list with no )',
      '#define F(a, b\nvoid setup() {}$_loop',
      'The macro F is missing a closing ).',
      line: 1,
    );
    _rejects(
      'an unknown directive',
      '#frobnicate\nvoid setup() {}$_loop',
      'Unknown directive #frobnicate.',
      line: 1,
    );
    _rejects(
      '#include with no file name',
      '#include LIBNAME\nvoid setup() {}$_loop',
      '#include needs a file name in <> or "".',
      line: 1,
    );
    _rejects(
      '## that does not make one token',
      '#define CAT(a, b) a##b\nvoid setup() { int x = CAT(+, /); }$_loop',
      'Pasting "+" and "/" with ## does not give one token.',
      line: 2,
    );
    _rejects(
      'a macro call with no )',
      '#define F(a) a\nvoid setup() { int x = F(1; }$_loop',
      'The call to macro F is missing its closing ).',
      line: 2,
    );
    _rejects(
      'a macro given too few arguments',
      '#define F(a, b) a\nvoid setup() { int x = F(1); }$_loop',
      'The macro F takes 2 arguments, but 1 was given.',
      line: 2,
    );
    _rejects(
      'a macro given too many arguments',
      '#define F(a) a\nvoid setup() { int x = F(1, 2); }$_loop',
      'The macro F takes 1 argument, but 2 were given.',
      line: 2,
    );
    _rejects(
      'defined with no name',
      '#if defined\n#endif\nvoid setup() {}$_loop',
      'defined needs a name.',
      line: 1,
    );
    _rejects(
      '#else with no #if',
      '#else\nvoid setup() {}$_loop',
      '#else without #if',
      line: 1,
    );
    _rejects(
      '#endif with no #if',
      '#endif\nvoid setup() {}$_loop',
      '#endif without #if',
      line: 1,
    );
  });

  group('String methods', () {
    test('trim, compare, convert and change case', () {
      expect(
        _out(
          _sk(
            '  String s = "  Hello World  ";\n'
            '  Serial.println(s.isEmpty());\n  String e;\n'
            '  Serial.println(e.isEmpty());\n  s.trim();\n'
            '  Serial.println(s);\n'
            '  Serial.println(s.equals("Hello World"));\n'
            '  Serial.println(s.equalsIgnoreCase("hello world"));\n'
            '  Serial.println(s.compareTo("Hello"));\n'
            '  Serial.println(String("abc").compareTo("abd"));\n'
            '  Serial.println(String("ab").compareTo("abc"));\n'
            '  Serial.println(String("3.75").toDouble());\n'
            '  Serial.println(String("2.5").toFloat());\n'
            '  Serial.println(String("42abc").toInt());\n'
            '  s.toLowerCase();\n  Serial.println(s);\n'
            '  s.toUpperCase();\n  Serial.println(s);',
          ),
        ),
        '0\n1\nHello World\n1\n1\n32\n-1\n-99\n3.75\n2.50\n42\n'
        'hello world\nHELLO WORLD\n',
      );
    });

    test('concat, search, slice, replace and remove', () {
      expect(
        _out(
          _sk(
            '  String t = "ab";\n  t.concat("cd");\n  t.concat(12);\n'
            "  t.concat('x');\n  Serial.println(t);\n"
            '  String s = "HELLO WORLD";\n'
            "  Serial.println(s.indexOf('O'));\n"
            "  Serial.println(s.lastIndexOf('O'));\n"
            '  Serial.println(s.indexOf("WOR"));\n'
            "  Serial.println(s.indexOf('O', 5));\n"
            '  Serial.println(s.startsWith("HEL"));\n'
            '  Serial.println(s.endsWith("LD"));\n'
            '  Serial.println(s.substring(6));\n'
            '  Serial.println(s.substring(0, 5));\n'
            '  s.replace("L", "1");\n  Serial.println(s);\n'
            '  s.remove(5);\n  Serial.println(s);\n'
            '  s.remove(0, 2);\n  Serial.println(s);\n'
            '  Serial.println(s.charAt(1));\n'
            "  s.setCharAt(0, 'Z');\n  Serial.println(s);",
          ),
        ),
        'abcd12x\n4\n7\n6\n7\n1\n1\nWORLD\nHELLO\nHE11O WOR1D\nHE11O\n11O\n'
        '1\nZ1O\n',
      );
    });

    test('toCharArray and getBytes copy at most the buffer', () {
      expect(
        _out(
          _sk(
            '  String s = "hello";\n  char buf[4];\n'
            '  s.toCharArray(buf, sizeof(buf));\n  Serial.println(buf);\n'
            '  byte bb[8];\n  s.getBytes(bb, 8);\n  Serial.println(bb[1]);\n'
            '  Serial.println(strlen(s.c_str()));',
          ),
        ),
        'hel\n101\n5\n',
      );
      expect(
        _out(
          _sk(
            '  String s = "hello";\n  char* p = NULL;\n'
            '  s.toCharArray(p, 3);',
          ),
        ),
        '!toCharArray got a NULL buffer.',
      );
    });

    test('String from numbers in a base and with decimals', () {
      expect(
        _out(
          _sk(
            '  Serial.println(String(255, HEX));\n'
            '  Serial.println(String(5, BIN));\n'
            '  Serial.println(String(-1L));\n'
            '  Serial.println(String(40000u));\n'
            '  Serial.println(String(3.14159, 3));\n'
            "  Serial.println(String('c'));\n"
            '  Serial.println(String(70000UL));\n'
            '  Serial.println(String(-5, HEX));',
          ),
        ),
        'ff\n101\n-1\n40000\n3.142\nc\n70000\nfffb\n',
      );
    });

    _rejects(
      'String(text, base)',
      'void setup() { String s = String("ab", HEX); }$_loop',
      'String(value, base) needs a number.',
      line: 1,
    );
    _rejects(
      'a changing method on a temporary String',
      'void setup() { String("ab").toUpperCase(); }$_loop',
      'String.toUpperCase changes the String, so it needs a String variable.',
      line: 1,
    );
  });

  group('C text and memory functions', () {
    test('compare, copy, move and fill', () {
      expect(
        _out(
          _sk(
            '  char a[16] = "Hello";\n  char b[16];\n'
            '  Serial.println(strcasecmp("HeLLo", "hello"));\n'
            '  Serial.println(strcasecmp("abc", "ABD") < 0);\n'
            '  Serial.println(strncmp("abcdef", "abcxyz", 3));\n'
            '  memcpy(b, a, 6);\n  Serial.println(b);\n'
            '  memmove(b + 1, b, 5);\n  Serial.println(b);\n'
            '  Serial.println(memcmp("abc", "abd", 3) < 0);\n'
            '  Serial.println(memcmp("abc", "abc", 3));\n'
            '  int x[3] = {1, 2, 3};\n  int y[3];\n'
            '  memcpy(y, x, sizeof(x));\n  Serial.println(y[2]);\n'
            '  Serial.println(memcmp(x, y, sizeof(x)));\n'
            '  memset(y, 0, sizeof(y));\n  Serial.println(y[1]);\n'
            "  memset(b, 'z', 3);\n  b[3] = 0;\n  Serial.println(b);\n"
            '  float f[2] = {1.5, 2.5};\n  memset(f, 0, sizeof(f));\n'
            '  Serial.println(f[1]);\n'
            '  Serial.println(strcmp_P("abc", PSTR("abc")));',
          ),
        ),
        '0\n1\n0\nHello\nHHello\n1\n0\n3\n0\n0\nzzz\n0.00\n0\n',
      );
    });

    test('number parsing and number to text', () {
      expect(
        _out(
          _sk(
            '  Serial.println(atof("2.5"));\n'
            '  Serial.println(strtod("1.25xyz", NULL));\n'
            '  Serial.println(strtol("0x1F", NULL, 0));\n'
            '  Serial.println(strtol("017", NULL, 0));\n'
            '  Serial.println(strtol("17", NULL, 0));\n'
            '  Serial.println(strtoul("ff", NULL, 16));\n'
            '  char t[20];\n  ltoa(-123456L, t, 10);\n  Serial.println(t);\n'
            '  utoa(65535u, t, 16);\n  Serial.println(t);\n'
            '  ultoa(4000000000UL, t, 10);\n  Serial.println(t);\n'
            '  itoa(-5, t, 2);\n  Serial.println(t);',
          ),
        ),
        '2.50\n1.25\n31\n15\n17\n255\n-123456\nffff\n4000000000\n'
        '1111111111111011\n',
      );
    });

    test('memset of floats to non-zero or of structs is refused', () {
      expect(
        _out(_sk('  float f[2];\n  memset(f, 1, sizeof(f));')),
        startsWith(
          '!memset of a float array to a value other than 0 is not supported',
        ),
      );
      expect(
        _out(
          _sk(
            '  P p[2];\n  memset(p, 1, sizeof(p));',
            before: 'struct P { int a; };',
          ),
        ),
        startsWith('!memset of a P is not supported'),
      );
    });

    test('strlen of NULL stops the run', () {
      expect(
        _out(_sk('  char* p = NULL;\n  Serial.println(strlen(p));')),
        '!A text pointer is NULL.',
      );
    });
  });

  group('printf', () {
    test('* widths, length modifiers, # and precision on whole numbers', () {
      expect(
        _out(
          _sk(
            '  char b[64];\n'
            r'  sprintf(b, "[%*d|%-*d|%.*f]", 5, 42, -4, 7, 2, 3.14159);'
            '\n  Serial.println(b);\n'
            r'  sprintf(b, "[%hhd|%hd|%lld|%jd|%zu]", 300, 70000, 1LL << 40, '
            '(long long)-5, (size_t)9);\n  Serial.println(b);\n'
            r'  sprintf(b, "[%#x|%#X|%#o|%#x|%.5d|%.3u]", 255, 255, 8, 0, 42, '
            '7u);\n  Serial.println(b);\n'
            r'''  sprintf(b, "[% d|%+d|%.2s|%c%c]", 5, 5, "hello", 'o', 'k');'''
            '\n  Serial.println(b);',
          ),
          board: Board.esp32,
        ),
        '[   42|7   |3.14]\n[44|4464|1099511627776|-5|9]\n'
        '[0xff|0XFF|010|0|00042|007]\n[ 5|+5|he|ok]\n',
      );
    });

    test('%g, %G, %e and %E', () {
      expect(
        _out(
          _sk(
            '  char b[80];\n'
            r'  sprintf(b, "[%g|%g|%g|%g|%G]", 0.0001, 0.00001, 123456789.0, '
            '100.0, 0.000012345);\n  Serial.println(b);\n'
            r'  sprintf(b, "[%.3g|%g|%e|%E]", 3.14159, 0.0, 12345.678, -0.5);'
            '\n  Serial.println(b);\n'
            r'  sprintf(b, "[%08.3f|%+.1f|% .1f|%-8.2f|]", -3.14159, 2.0, 2.0, '
            '1.5);\n  Serial.println(b);',
          ),
          board: Board.esp32,
        ),
        '[0.0001|1e-05|1.23457e+08|100|1.2345E-05]\n'
        '[3.14|0|1.234568e+04|-5.000000E-01]\n'
        '[-003.142|+2.0| 2.0|1.50    |]\n',
      );
    });

    test('the AVR printf prints ? for every float conversion', () {
      expect(
        _out(
          _sk(
            '  char b[32];\n'
            r'  sprintf(b, "%f|%e|%g|%d", 1.5, 3.0, 4.0, 7);'
            '\n  Serial.println(b);',
          ),
        ),
        '?|?|?|7\n',
      );
    });

    test('snprintf cuts the text and returns the full length', () {
      expect(
        _out(
          _sk(
            '  char b[6];\n'
            r'  int n = snprintf(b, sizeof(b), "%s-%d", "abcdef", 12);'
            '\n  Serial.println(b);\n  Serial.println(n);',
          ),
        ),
        'abcde\n9\n',
      );
    });

    test('a missing value or an unknown conversion stops the run', () {
      expect(
        _out(
          _sk(r'  char b[32];  sprintf(b, "%d and %d", 1);'),
          board: Board.esp32,
        ),
        '!The format "%d and %d" needs more values than were given.',
      );
      expect(
        _out(_sk(r'  char b[32];  sprintf(b, "%k", 1);'), board: Board.esp32),
        startsWith('!The printf conversion %k is not supported'),
      );
    });
  });

  group('core functions', () {
    test('the character class tests agree with ctype', () {
      expect(
        _out(
          _sk(
            r'  const char* s = "a Z9!\t~";'
            '\n'
            '  for (int i = 0; s[i]; i++) {\n    char c = s[i];\n'
            '    Serial.print(isDigit(c)); Serial.print(isAlpha(c));\n'
            '    Serial.print(isSpace(c)); Serial.print(isPunct(c));\n'
            '    Serial.print(isHexadecimalDigit(c)); Serial.print(isPrintable(c));\n'
            '    Serial.print(isGraph(c)); Serial.print(isAlphaNumeric(c));\n'
            '    Serial.print(isUpperCase(c)); Serial.print(isLowerCase(c));\n'
            '    Serial.print(isControl(c)); Serial.print(isWhitespace(c));\n'
            "    Serial.print(' ');\n"
            '    Serial.print(isdigit(c) != 0); Serial.print(isalpha(c) != 0);\n'
            '    Serial.print(isalnum(c) != 0); Serial.print(isspace(c) != 0);\n'
            '    Serial.print(isupper(c) != 0); Serial.print(islower(c) != 0);\n'
            '    Serial.print(isxdigit(c) != 0); Serial.print(isprint(c) != 0);\n'
            '    Serial.println(ispunct(c) != 0);\n  }\n'
            "  Serial.println((char)tolower('Q'));\n"
            "  Serial.println((char)toupper('q'));\n"
            "  Serial.println((char)tolower('3'));\n"
            '  Serial.println(isAscii(200));',
          ),
        ),
        '010011110100 011001110\n'
        '001001000001 000100010\n'
        '010001111000 011010010\n'
        '100011110000 101000110\n'
        '000101100000 000000011\n'
        '001000000011 000100000\n'
        '000101100000 000000011\n'
        'q\nQ\n3\n0\n',
      );
    });

    test('cbrt, round, isinf, lround, labs, word, makeWord and the other '
        'math functions', () {
      expect(
        _out(
          _sk(
            '  Serial.println(cbrt(27.0));\n  Serial.println(cbrt(-8.0));\n'
            '  Serial.println(round(2.5));\n  Serial.println(round(-2.5));\n'
            '  Serial.println(isinf(1.0 / 0.0));\n'
            '  Serial.println(isinf(1.0));\n  Serial.println(lround(2.6));\n'
            '  Serial.println(labs(-70000L));\n'
            '  Serial.println(word(0x1234));\n'
            '  Serial.println(word(0x12, 0x34));\n'
            '  Serial.println(makeWord(1, 2));\n'
            '  Serial.println(fmod(7.5, 2.0));\n'
            '  Serial.println(hypot(3.0, 4.0));\n'
            '  Serial.println(fmin(2.0, 3.0));\n'
            '  Serial.println(fmax(2.0, 3.0));\n'
            '  Serial.println(trunc(-2.7));\n  Serial.println(log2(8.0));\n'
            '  Serial.println(log10(1000.0));',
          ),
        ),
        '3.00\n-2.00\n3\n-3\n1\n0\n3\n70000\n4660\n4660\n258\n1.50\n5.00\n'
        '2.00\n3.00\n-2.00\n3.00\n3.00\n',
      );
    });

    test('shiftOut clocks each bit out in order, and shiftIn reads them', () {
      final hal = FakeHal();
      final out = _out(
        _sk(
          '  pinMode(4, OUTPUT);\n  pinMode(5, OUTPUT);\n'
          '  shiftOut(4, 5, MSBFIRST, 0xA5);\n'
          '  shiftOut(4, 5, LSBFIRST, 0x01);\n'
          '  pinMode(6, INPUT_PULLUP);\n'
          '  Serial.println(shiftIn(6, 5, MSBFIRST));',
        ),
        hal: hal,
      );
      expect(out, '255\n');
      // The data pin's level at each rising clock edge.
      final bits = <int>[];
      var data = false;
      for (final (_, pin, high) in hal.writes) {
        if (pin == 4) data = high;
        if (pin == 5 && high) bits.add(data ? 1 : 0);
      }
      expect(bits.sublist(0, 16), [
        1, 0, 1, 0, 0, 1, 0, 1, //
        1, 0, 0, 0, 0, 0, 0, 0,
      ]);
    });

    test('pgm_read_float and pgm_read_ptr read PROGMEM tables', () {
      expect(
        _out(
          _sk(
            '  Serial.println(pgm_read_float(&table[1]));\n'
            '  Serial.println((const char*)pgm_read_ptr(&names[0]));\n'
            '  Serial.println((char)pgm_read_byte(msg + 1));',
            before:
                'const float table[] PROGMEM = {1.5, 2.25};\n'
                'const char msg[] PROGMEM = "hi";\n'
                'const char* const names[] PROGMEM = {msg};',
          ),
        ),
        '2.25\nhi\ni\n',
      );
    });

    test('pgm_read_byte of NULL and pgm_read_word of a float stop the run', () {
      expect(
        _out(
          _sk('  const byte* p = NULL;\n  Serial.println(pgm_read_byte(p));'),
        ),
        '!This reads through a NULL pointer.',
      );
      expect(
        _out(
          _sk(
            '  Serial.println(pgm_read_word(&t[0]));',
            before: 'const float t[] PROGMEM = {1.5};',
          ),
        ),
        '!pgm_read_* read something that is not a whole number.',
      );
    });

    test('a bad pin mode or interrupt mode stops the run', () {
      expect(
        _out(_sk('  pinMode(3, 9);')),
        '!pinMode got 9, which is not a pin mode on Uno.',
      );
      expect(
        _out(_sk('  attachInterrupt(0, isr, 9);', before: 'void isr() {}')),
        '!attachInterrupt got mode 9, which is not RISING, FALLING or CHANGE.',
      );
    });

    test('an edge while interrupts are off runs its handler once they are '
        'back on', () {
      final hal = FakeHal();
      hal.setInputAt(20000, 2, true);
      final out = _out(
        _sk(
          '  pinMode(2, INPUT);\n'
          '  attachInterrupt(digitalPinToInterrupt(2), isr, RISING);\n'
          // delay() needs the timer interrupt on the Uno, so wait with
          // delayMicroseconds while interrupts are off.
          '  noInterrupts();\n'
          '  for (int i = 0; i < 5; i++) delayMicroseconds(10000);\n'
          '  Serial.println(hits);\n'
          '  interrupts();\n  delay(1);\n  Serial.println(hits);',
          before: 'volatile int hits = 0;\nvoid isr() { hits++; }',
        ),
        hal: hal,
      );
      expect(out, '0\n1\n');
    });

    test('analogReadResolution scales the reading on the ESP32', () {
      final hal = FakeHal();
      hal.analogValues[34] = 4095;
      expect(
        _out(
          _sk(
            '  Serial.println(analogRead(34));\n  analogReadResolution(10);\n'
            '  Serial.println(analogRead(34));',
          ),
          board: Board.esp32,
          hal: hal,
        ),
        '4095\n1023\n',
      );
    });

    test('analogWriteResolution and analogWriteRange set the PWM range', () {
      final hal = FakeHal();
      _out(
        _sk('  analogWriteResolution(10);\n  analogWrite(5, 512);'),
        board: Board.esp32,
        hal: hal,
      );
      // The ESP32 core's analogWrite is LEDC at 1 kHz.
      expect(hal.ledc[5], (1000, 10, 512));
      final h2 = FakeHal();
      _out(
        _sk('  analogWriteRange(100);\n  analogWrite(5, 50);'),
        board: Board.esp8266,
        hal: h2,
      );
      expect(h2.pwm[5], (50, 100));
    });

    test('Serial.print returns the bytes it sent and Serial is true', () {
      expect(
        _out(
          _sk(
            '  while (!Serial) {}\n  size_t n = Serial.print("abc");\n'
            '  Serial.println(n);\n  n = Serial.println(12);\n'
            '  Serial.println(n);\n  n = Serial.print(F("xy"));\n'
            '  Serial.println(n);\n  n = Serial.write("hey");\n'
            '  Serial.println();\n  Serial.println(n);',
          ),
        ),
        'abc3\n12\n4\nxy2\nhey\n3\n',
      );
    });

    test('readString waits for the timeout and returns what came', () {
      final hal = FakeHal();
      hal.at(5000, () => hal.sendSerial('ab'));
      hal.at(200000, () => hal.sendSerial('cd'));
      final out = _out(
        _sk(
          '  Serial.setTimeout(50);\n  String s = Serial.readString();\n'
          '  Serial.println(s);\n  Serial.println(millis() >= 50);',
        ),
        hal: hal,
        ms: 150,
      );
      expect(out, 'ab\n1\n');
    });

    test('parseFloat reads a number and stops at the first other byte', () {
      final hal = FakeHal();
      hal.sendSerial('x-12.5;7');
      expect(
        _out(
          _sk(
            '  float f = Serial.parseFloat();\n  Serial.println(f);\n'
            '  Serial.println((char)Serial.read());',
          ),
          hal: hal,
        ),
        '-12.50\n;\n',
      );
    });

    test('parseInt gives 0 when nothing comes before the timeout', () {
      final hal = FakeHal();
      expect(
        _out(
          _sk(
            '  Serial.setTimeout(20);\n  long v = Serial.parseInt();\n'
            '  Serial.println(v);',
          ),
          hal: hal,
        ),
        '0\n',
      );
    });

    test('a SoftwareSerial object is true', () {
      expect(
        _out(
          _sk(
            '  ss.begin(9600);\n  if (ss) Serial.println("soft");',
            before: '#include <SoftwareSerial.h>\nSoftwareSerial ss(2, 3);',
          ),
        ),
        'soft\n',
      );
    });
  });

  group('the SPI library', () {
    test('transfer sends a byte and returns the reply', () {
      final hal = FakeHal()..spi = (b) => b ^ 0xFF;
      expect(
        _out(
          _sk(
            '  SPI.begin();\n'
            '  SPI.beginTransaction(SPISettings(1000000, MSBFIRST, SPI_MODE0));\n'
            '  Serial.println(SPI.transfer(0x0F), HEX);\n'
            '  Serial.println(SPI.transfer16(0x1234), HEX);\n'
            '  byte buf[3] = {1, 2, 3};\n  SPI.transfer(buf, 3);\n'
            '  Serial.println(buf[0]);\n  Serial.println(buf[2]);\n'
            '  SPI.endTransaction();\n  SPI.end();',
            before: '#include <SPI.h>',
          ),
          hal: hal,
        ),
        'F0\nEDCB\n254\n252\n',
      );
    });

    _rejects(
      'an SPIClass made in the sketch',
      '#include <SPI.h>\nSPIClass bus;\nvoid setup() {}$_loop',
      'Use the SPI object.',
      line: 2,
    );
  });

  group('the DHT library', () {
    test('a DHT11 frame has whole degrees and a tenth', () {
      final hal = FakeHal();
      hal.dht[4] = [55, 0, 24, 3, (55 + 24 + 3) & 0xFF];
      expect(
        _out(
          _sk(
            '  dht.begin();\n  Serial.println(dht.read());\n'
            '  Serial.println(dht.readTemperature(), 1);\n'
            '  Serial.println(dht.readHumidity(), 1);',
            before: '#include <DHT.h>\nDHT dht(4, DHT11);',
          ),
          hal: hal,
        ),
        '1\n24.3\n55.0\n',
      );
    });

    test('a DHT11 below zero sets the top bit of the tenths byte', () {
      final hal = FakeHal();
      hal.dht[4] = [40, 0, 4, 0x85, (40 + 4 + 0x85) & 0xFF];
      expect(
        _out(
          _sk(
            '  dht.begin();\n  Serial.println(dht.readTemperature(), 1);',
            before: '#include <DHT.h>\nDHT dht(4, DHT11);',
          ),
          hal: hal,
        ),
        '-4.5\n',
      );
    });

    test('a DHT12 frame is read the same way', () {
      final hal = FakeHal();
      hal.dht[4] = [60, 5, 21, 7, (60 + 5 + 21 + 7) & 0xFF];
      expect(
        _out(
          _sk(
            '  dht.begin();\n  Serial.println(dht.readTemperature(false, true), 1);\n'
            '  Serial.println(dht.readHumidity(true), 1);',
            before: '#include <DHT.h>\nDHT dht(4, DHT12);',
          ),
          hal: hal,
        ),
        '21.7\n60.5\n',
      );
    });

    test('converting units and the heat index', () {
      expect(
        _out(
          _sk(
            '  Serial.println(dht.convertCtoF(25), 2);\n'
            '  Serial.println(dht.convertFtoC(77), 2);\n'
            '  Serial.println(dht.computeHeatIndex(70, 40), 1);\n'
            '  Serial.println(dht.computeHeatIndex(90, 50), 1);\n'
            '  Serial.println(dht.computeHeatIndex(100, 10), 1);\n'
            '  Serial.println(dht.computeHeatIndex(85, 90), 1);\n'
            '  Serial.println(dht.computeHeatIndex(30, 50, false), 1);',
            before: '#include <DHT.h>\nDHT dht(4, DHT22);',
          ),
        ),
        '77.00\n25.00\n68.6\n94.6\n94.1\n101.8\n31.0\n',
      );
    });
  });

  group('the Keypad library', () {
    const keypad =
        '#include <Keypad.h>\n'
        "char keys[2][2] = {{'1', '2'}, {'3', '4'}};\n"
        'byte rowPins[2] = {9, 8};\nbyte colPins[2] = {5, 4};\n'
        'Keypad kp = Keypad(makeKeymap(keys), rowPins, colPins, 2, 2);';

    test('waitForKey blocks until a key is pressed', () {
      final hal = FakeHal();
      hal.at(30000, () => hal.closeSwitch(8, 4));
      expect(
        _out(
          _sk(
            '  char k = kp.waitForKey();\n  Serial.println(k);\n'
            '  Serial.println(millis() >= 30);\n'
            "  Serial.println(kp.isPressed('4'));\n"
            "  Serial.println(kp.isPressed('1'));\n"
            '  Serial.println(kp.getState() == PRESSED);\n'
            '  Serial.println(kp.keyStateChanged());',
            before: keypad,
          ),
          hal: hal,
        ),
        '4\n1\n1\n0\n1\n1\n',
      );
    });

    test('a key held past the hold time goes to HOLD, then RELEASED', () {
      final hal = FakeHal();
      hal.at(1000, () => hal.closeSwitch(9, 5));
      hal.at(400000, () => hal.openSwitch(9, 5));
      expect(
        _out(
          '$keypad\nint last = -1;\n'
          'void setup() { Serial.begin(9600); kp.setDebounceTime(5); '
          'kp.setHoldTime(200); }\n'
          'void loop() { kp.getKey(); int s = kp.getState(); '
          'if (s != last) { Serial.println(s); last = s; } }\n',
          hal: hal,
          ms: 500,
        ),
        '0\n1\n2\n3\n0\n',
      );
    });

    _rejects(
      'addEventListener',
      '$keypad\nvoid ev(char k) {}\n'
          'void setup() { kp.addEventListener(ev); }$_loop',
      'Keypad.addEventListener is not supported',
      line: 7,
    );
  });

  group('the Wire library', () {
    test('write of a buffer and of text, and peek', () {
      final dev = _Recorder();
      final hal = FakeHal()..i2c[0x20] = dev;
      expect(
        _out(
          _sk(
            '  Wire.begin();\n  byte data[3] = {7, 8, 9};\n'
            '  Wire.beginTransmission(0x20);\n'
            '  Serial.println(Wire.write(data, 3));\n'
            '  Serial.println(Wire.write("hi"));\n'
            '  Serial.println(Wire.endTransmission());\n'
            '  Wire.requestFrom(0x20, 2);\n'
            '  Serial.println(Wire.peek());\n  Serial.println(Wire.peek());\n'
            '  Wire.read();\n  Wire.read();\n  Serial.println(Wire.peek());',
            before: '#include <Wire.h>',
          ),
          hal: hal,
        ),
        '3\n2\n0\n42\n42\n-1\n',
      );
      expect(dev.last, [7, 8, 9, 0x68, 0x69]);
    });

    test('the AVR Wire buffer holds 32 bytes, and a byte past them is not '
        'written', () {
      final dev = _Recorder();
      final hal = FakeHal()..i2c[0x20] = dev;
      expect(
        _out(
          _sk(
            '  Wire.begin();\n  byte data[40];\n'
            '  Wire.beginTransmission(0x20);\n  Wire.write(data, 40);\n'
            '  Serial.println(Wire.write((byte)5));\n'
            '  Wire.endTransmission();',
            before: '#include <Wire.h>',
          ),
          hal: hal,
        ),
        '0\n',
      );
      expect(dev.last.length, 32);
    });

    test('on the Uno, Wire.write of a buffer returns the count it was '
        'given even past the 32 bytes', () {
      final hal = FakeHal()..i2c[0x20] = _Recorder();
      expect(
        _out(
          _sk(
            '  Wire.begin();\n  byte data[40];\n'
            '  Wire.beginTransmission(0x20);\n'
            '  Serial.println(Wire.write(data, 40));\n'
            '  Serial.println(Wire.write("more"));',
            before: '#include <Wire.h>',
          ),
          hal: hal,
        ),
        '40\n4\n',
      );
    });

    _rejects(
      'a TwoWire made in the sketch',
      '#include <Wire.h>\nTwoWire bus;\nvoid setup() {}$_loop',
      'Use the Wire object',
      line: 2,
    );
    _rejects(
      'Wire.begin with an address',
      '#include <Wire.h>\nvoid setup() { Wire.begin(8); }$_loop',
      'Wire.begin(address) makes the board an I2C device',
      line: 2,
    );
  });

  group('the LiquidCrystal_I2C library', () {
    test('display, cursor, blink, scroll and entry mode send their '
        'commands', () {
      final lcd = _LcdBytes();
      final hal = FakeHal()..i2c[0x27] = lcd;
      _out(
        _sk(
          '  lcd.begin();\n  lcd.noBacklight();\n'
          '  lcd.noDisplay();\n  lcd.display();\n  lcd.cursor();\n'
          '  lcd.blink();\n  lcd.noBlink();\n  lcd.noCursor();\n'
          '  lcd.scrollDisplayLeft();\n  lcd.scrollDisplayRight();\n'
          '  lcd.rightToLeft();\n  lcd.leftToRight();\n  lcd.autoscroll();\n'
          '  lcd.noAutoscroll();',
          before:
              '#include <LiquidCrystal_I2C.h>\n'
              'LiquidCrystal_I2C lcd(0x27, 16, 2);',
        ),
        hal: hal,
        ms: 3000,
      );
      final after = lcd.commands.sublist(lcd.commands.lastIndexOf(0x02) + 1);
      expect(after, [
        0x08, 0x0C, 0x0E, 0x0F, 0x0E, 0x0C, //
        0x18, 0x1C, 0x04, 0x06, 0x07, 0x06,
      ]);
    });

    test('createChar writes eight rows to CGRAM, and printstr shows text', () {
      final lcd = _LcdBytes();
      final hal = FakeHal()..i2c[0x27] = lcd;
      _out(
        _sk(
          '  lcd.init();\n  lcd.createChar(1, heart);\n'
          '  lcd.setCursor(0, 0);\n  lcd.printstr("ok");',
          before:
              '#include <LiquidCrystal_I2C.h>\n'
              'LiquidCrystal_I2C lcd(0x27, 16, 2);\n'
              'byte heart[8] = {0, 10, 31, 31, 14, 4, 0, 0};',
        ),
        hal: hal,
        ms: 3000,
      );
      final at = lcd.sent.indexOf((false, 0x48));
      expect(at, greaterThan(0));
      expect(lcd.sent.sublist(at + 1, at + 9), [
        for (final v in [0, 10, 31, 31, 14, 4, 0, 0]) (true, v),
      ]);
      expect(lcd.sent.sublist(at + 9), [
        (false, 0x80),
        (true, 0x6F),
        (true, 0x6B),
      ]);
    });
  });

  group('the network libraries', () {
    test('IPAddress from four bytes, from text and empty', () {
      expect(
        _out(
          _sk(
            '  IPAddress a(192, 168, 4, 1);\n  Serial.println(a);\n'
            '  IPAddress b("10.0.7.9");\n  Serial.println(b.toString());\n'
            '  IPAddress c;\n  Serial.println(c);',
            before: '#include <WiFi.h>',
          ),
          board: Board.esp32,
        ),
        '192.168.4.1\n10.0.7.9\n0.0.0.0\n',
      );
    });

    test('isConnected, RSSI and disconnect', () {
      expect(
        _out(
          _sk(
            '  WiFi.begin("home", "pw");\n'
            '  Serial.println(WiFi.isConnected());\n  delay(2000);\n'
            '  Serial.println(WiFi.isConnected());\n'
            '  Serial.println(WiFi.RSSI());\n  WiFi.disconnect();\n'
            '  Serial.println(WiFi.status() == WL_CONNECTED);',
            before: '#include <WiFi.h>',
          ),
          board: Board.esp32,
          ms: 3000,
        ),
        '0\n1\n-58\n0\n',
      );
    });

    test('HTTP POST with a header, the reply size and error names', () {
      final net = FakeNetwork();
      net.http['POST http://x.test/a'] = const SimHttpResponse(201, 'made');
      expect(
        _out(
          _sk(
            '  HTTPClient http;\n  http.begin("http://x.test/a");\n'
            '  http.addHeader("Content-Type", "text/plain");\n'
            '  Serial.println(http.POST("v=1"));\n'
            '  Serial.println(http.getSize());\n'
            '  Serial.println(http.errorToString(-1));\n'
            '  Serial.println(http.errorToString(-11));\n'
            '  Serial.println(http.errorToString(-99));\n'
            '  if (!net) Serial.println("no socket");',
            before:
                '#include <WiFi.h>\n#include <HTTPClient.h>\nWiFiClient net;',
          ),
          board: Board.esp32,
          hal: FakeHal(network: net),
        ),
        '201\n4\nconnection refused\nread Timeout\n\nno socket\n',
      );
      expect(net.requests.single, ('POST', 'http://x.test/a', 'v=1'));
    });

    test('MQTT publish of bytes, unsubscribe and disconnect', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      expect(
        _out(
          _sk(
            '  mqtt.setServer("b.test", 1883);\n  mqtt.connect("id");\n'
            "  byte p[3] = {'o', 'n', '!'};\n"
            '  Serial.println(mqtt.publish("t/a", p, 2));\n'
            '  Serial.println(mqtt.publish("t/b", p, 3, true));\n'
            '  mqtt.subscribe("t/in");\n'
            '  Serial.println(mqtt.unsubscribe("t/in"));\n'
            '  mqtt.disconnect();\n  Serial.println(mqtt.connected());',
            before:
                '#include <WiFi.h>\n#include <PubSubClient.h>\n'
                'WiFiClient net;\nPubSubClient mqtt(net);',
          ),
          board: Board.esp32,
          hal: hal,
        ),
        '1\n1\n1\n0\n',
      );
      expect(net.published, [('t/a', 'on', false), ('t/b', 'on!', true)]);
      expect(net.subscriptions, isEmpty);
    });

    _rejects(
      'an IPAddress from two values',
      '#include <WiFi.h>\nvoid setup() { IPAddress a(1, 2); }$_loop',
      'IPAddress takes four numbers',
      line: 2,
      board: Board.esp32,
    );
    _rejects(
      'a WiFiClass made in the sketch',
      '#include <WiFi.h>\nWiFiClass w;\nvoid setup() {}$_loop',
      'Use the WiFi object.',
      line: 2,
      board: Board.esp32,
    );
  });

  group('how an error reads', () {
    test('describe puts the line and column first', () {
      final e = _compileError('void setup() {\n  nope();\n}$_loop');
      expect(e.describe, startsWith('Line 2, column 3: '));
      expect(e.toString(), e.describe);
      expect(e.loc.toString(), 'line 2, column 3');
      expect(e.isRuntime, isFalse);
    });

    test('an error with no place is just its message', () {
      final e = SketchError(SketchErrorKind.runtime, 'stopped');
      expect(e.describe, 'stopped');
      expect(e.isRuntime, isTrue);
    });
  });

  group('known differences from a real board', () {
    test('a static member function is called through its class', () {
      expect(
        _out(
          _sk(
            '  Serial.println(Util::square(9));',
            // Not sq, which the core defines as a macro on every board.
            before:
                'struct Util { static int square(int x) { return x * x; } };',
          ),
        ),
        '81\n',
      );
    });

    test('a destructor runs when its object goes out of scope', () {
      expect(
        _out(
          _sk(
            '  { R r; Serial.println("in"); }\n  Serial.println("out");',
            before: 'class R { public: ~R() { Serial.println("gone"); } };',
          ),
        ),
        'in\ngone\nout\n',
      );
    }, skip: 'bug: destructor bodies are skipped and never run');

    test('a member set with braces in the initializer list', () {
      expect(
        _out(
          _sk(
            '  A a;\n  Serial.println(a.x);',
            before: 'struct A { int x; A() : x{4} {} };',
          ),
        ),
        '4\n',
      );
      expect(
        _out(
          _sk(
            '  B b;\n  Serial.println(b.a[1]);',
            before: 'struct B { int a[2]; B() : a{1, 2} {} };',
          ),
        ),
        '2\n',
      );
    });

    test('a hex float literal', () {
      expect(_out(_sk('  Serial.println(0x1p4);')), '16.00\n');
    });

    test('#if treats a hex literal past INT64_MAX as unsigned', () {
      expect(
        _out(
          '#if 0xFFFFFFFFFFFFFFFF % 10 == 5\n#define A 1\n#else\n#define A 0\n'
          '#endif\nvoid setup() { Serial.begin(9600); Serial.println(A); }'
          '$_loop',
        ),
        '1\n',
      );
    });

    test('printf pads %E, %G and %F with zeros when the 0 flag is given', () {
      expect(
        _out(
          _sk(
            '  char b[64];\n'
            r'  sprintf(b, "[%010.2E|%010.2G|%010.2F]", 1234.5, 1234.5, 1234.5);'
            '\n  Serial.println(b);',
          ),
          board: Board.esp32,
        ),
        '[001.23E+03|0001.2E+03|0001234.50]\n',
      );
    });

    test('printf rounds an exact tie to even', () {
      expect(
        _out(
          _sk(
            '  char b[32];\n'
            r'  sprintf(b, "%.0f %.2f %.0g", 2.5, 0.125, 2.5);'
            '\n  Serial.println(b);',
          ),
          board: Board.esp32,
        ),
        '2 0.12 2\n',
      );
    });
  });
}

/// An I2C device that keeps the last bytes written and answers 42s.
class _Recorder implements FakeI2cDevice {
  List<int> last = [];

  @override
  bool write(List<int> bytes) {
    last = List.of(bytes);
    return true;
  }

  @override
  List<int> read(int count) => List.filled(count, 42);
}
