import 'board.dart';
import 'compiler.dart';
import 'errors.dart';
import 'runtime.dart';
import 'types.dart';

/// What a library call compiles to: its result type and the closure that
/// runs it.
class Bound {
  Bound(this.type, this.ev);
  final CType type;
  final Ev ev;
}

typedef NativeBind = Bound Function(CallCtx c);

/// A function or method a library model provides. It is bound at compile
/// time, when the argument types are known, so each call site gets its
/// own closure.
class NativeFn {
  const NativeFn(this.bind, {this.waits = false, this.pure = false});

  final NativeBind bind;

  /// True when the call reads only its arguments, such as `std::max`, so
  /// with constant arguments it is a constant too: an array size or a case
  /// value, as it is in C++.
  final bool pure;

  /// True when the call may wait (such as `delay`) or run sketch code (such
  /// as an MQTT callback). Such calls get their own engine step.
  final bool waits;
}

/// A class a library model provides, such as `Servo`.
class NativeClass {
  NativeClass(
    this.name, {
    required this.construct,
    this.methods = const {},
    this.statics = const {},
    this.constants = const {},
    this.text,
    this.truthy,
    this.indexer,
    this.indexType,
    this.supers = const {},
    this.fields = const {},
  });

  /// Data members a sketch reads and writes with `.`, such as
  /// `reader.uid.uidByte[0]`, by name. Their values live in the
  /// instance's [NativeObject.slots].
  final Map<String, NativeField> fields;

  /// `obj[i]` as a place to read and write, such as `EEPROM[i]`. The
  /// index is the call's only argument.
  final LValue Function(CallCtx c)? indexer;
  final CType? indexType;

  /// The library base classes an instance also is, such as `Stream` for a
  /// serial port, so it passes where a function takes a `Stream &`.
  final Set<String> supers;

  /// Whether an instance of [from] can be used as a [to].
  static bool isA(NativeType from, NativeType to) =>
      from == to || (from.cls as NativeClass).supers.contains(to.name);

  final String name;

  /// Builds the closure that makes a new instance from constructor
  /// arguments.
  final NativeBind construct;
  final Map<String, NativeFn> methods;
  final Map<String, NativeFn> statics;

  /// Static constants such as `BLECharacteristic::PROPERTY_READ`.
  final Map<String, int> constants;

  /// How `Serial.print` and String concatenation show an instance, for
  /// printable types such as IPAddress.
  final String Function(Object self)? text;

  /// The value of `if (obj)`, for types such as WiFiClient.
  final bool Function(Object self)? truthy;

  late final NativeType type = NativeType(name, this);
}

/// A data member of a library class: its type, and its place in the
/// instance's slots.
class NativeField {
  const NativeField(this.slot, this.type);

  final int slot;
  final CType Function(Types t) type;
}

/// An instance of a library class with data members, as a C++ struct
/// keeps them: one slot each, in the order the class declares them.
abstract class NativeObject {
  List<Object?> get slots;
}

/// A byte array member's first value: [n] zero bytes.
List<Object?> zeroBytes(int n) => List<Object?>.filled(n, 0);

/// A library call's struct argument, passed as `&obj` or as `obj`.
T nativeArg<T>(Object? v) => (v is Ptr ? v.read(null) : v) as T;

/// A library the sketch can `#include`.
class Library {
  const Library({
    required this.name,
    required this.headers,
    this.macros = const {},
    this.classes = const [],
    this.functions = const {},
    this.objects = const {},
    this.types = const {},
    this.variables = const {},
    this.uses = const [],
  });

  /// The library's name as the library manager shows it.
  final String name;
  final List<String> headers;
  final Map<String, String> macros;
  final List<NativeClass> classes;
  final Map<String, NativeFn> functions;

  /// Global objects such as `Wire`, by name, with their class name and how
  /// to make one for a machine.
  final Map<String, (String, Object Function(Machine m))> objects;

  /// Type names the header declares, such as `TaskHandle_t`, by name.
  final Map<String, CType Function(Types t)> types;

  /// Plain global variables the header declares, such as a class's static
  /// member `ESP32Encoder::useInternalWeakPullResistors`, with their type
  /// and first value.
  final Map<String, (CType Function(Types t), Object? Function())> variables;

  /// Libraries the header includes itself, such as Wire for a display.
  final List<Library> uses;
}

/// The arguments of one library call site, with helpers to convert them.
class CallCtx {
  CallCtx(this.compiler, this.name, this.args, this.loc, {this.self});

  final Compiler compiler;
  final String name;
  final List<Val> args;
  final SourceLoc loc;

  /// The object of a method call.
  final Val? self;

  Machine get m => compiler.m;
  Types get t => compiler.t;
  Board get board => compiler.t.board;
  int get n => args.length;

  CType type(int i) => args[i].type;

  Never error(String msg) => throw SketchError(SketchErrorKind.type, msg, loc);

  /// Checks the argument count, with a plain message when it is wrong.
  void need(int min, [int? max]) {
    final hi = max ?? min;
    if (n >= min && n <= hi) return;
    final want = min == hi
        ? '$min'
        : (hi > 50 ? 'at least $min' : '$min to $hi');
    error(
      '$name takes $want argument${(min == hi && min == 1) ? '' : 's'}, but $n ${n == 1 ? 'was' : 'were'} given.',
    );
  }

  /// Argument [i] converted to [to].
  Ev arg(int i, CType to) => compiler.convert(args[i], to, args[i].loc);

  Ev long(int i) => arg(i, t.long);
  Ev ulong(int i) => arg(i, t.ulong);
  Ev int_(int i) => arg(i, t.int_);
  Ev uint(int i) => arg(i, t.uint);
  Ev u8(int i) => arg(i, t.uchar);
  Ev u16(int i) => arg(i, t.ushort);
  Ev boolean(int i) => arg(i, t.bool_);
  Ev dbl(int i) => arg(i, t.double_);
  Ev flt(int i) => arg(i, t.float_);

  /// Argument [i] as an int with the given default when it is missing.
  Ev intOr(int i, int dflt, [IntType? to]) {
    if (i < n) return arg(i, to ?? t.long);
    return (_) => dflt;
  }

  /// The raw value of argument [i], arrays seen as pointers.
  Ev raw(int i) => compiler.rvalue(args[i]);

  /// Argument [i] as text: a C string, a String or a single char.
  Ev text(int i) => compiler.textOf(args[i]);

  bool isText(int i) => compiler.isTextType(args[i].type);

  /// Argument [i] as a place to store into, such as `EEPROM.get(0, x)`.
  LValue lvalue(int i) {
    final lv = args[i].lv;
    if (lv == null) error('Argument ${i + 1} of $name must be a variable.');
    return lv;
  }

  /// The constant value of argument [i], or null when it is not constant.
  int? constant(int i) => compiler.constOf(args[i]);

  /// Argument [i] as a function, for callbacks.
  CompiledFunction function(int i) {
    final f = compiler.functionValue(args[i]);
    if (f == null) {
      error('Argument ${i + 1} of $name must be the name of a function.');
    }
    return f;
  }

  /// The instance of a method call.
  Ev get selfEv => compiler.rvalue(self!);
}

/// Shortcut for a call with no result.
Bound voidCall(CallCtx c, void Function(Slots s) body) => Bound(c.t.void_, (s) {
  body(s);
  return null;
});
