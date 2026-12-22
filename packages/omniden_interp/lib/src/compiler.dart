/// Turns a parsed sketch into closures and engine steps.
library;

import 'ast.dart';
import 'core_text.dart';
import 'errors.dart';
import 'natives.dart';
import 'parser.dart';
import 'print.dart';
import 'runtime.dart';
import 'types.dart';

part 'compile_expr.dart';
part 'compile_call.dart';
part 'compile_stmt.dart';

/// A place a value can be stored: a variable, an element or a member.
class LValue {
  LValue(this.get, this.set, this.addr, {this.simple = false});
  final Ev get;
  final void Function(Slots s, Object? v) set;
  final Ptr Function(Slots s) addr;

  /// True for a plain variable, where reading the place twice is safe.
  final bool simple;
}

/// A compiled expression with its type.
class Val {
  Val(
    this.type,
    this.get,
    this.loc, {
    this.lv,
    this.constValue,
    this.isTemp = false,
    this.funcs,
    this.isNull = false,
  });

  final CType type;
  final Ev get;
  final SourceLoc loc;
  final LValue? lv;

  /// The value when it is known while compiling.
  final Object? constValue;

  /// True when it only reads the result of a call that already ran.
  final bool isTemp;

  /// The overloads when the expression names a function.
  // ignore: library_private_types_in_public_api
  final List<_Fn>? funcs;
  final bool isNull;
}

class _Local {
  _Local(
    this.slot,
    this.type, {
    this.isRef = false,
    this.constValue,
    this.global = false,
  });
  final int slot;
  final CType type;
  final bool isRef;
  final Object? constValue;
  final bool global;
}

class _Fn {
  _Fn(this.decl, this.fn, this.params);
  FuncDecl decl;
  final CompiledFunction fn;
  List<Param> params;
  StructType? get owner => decl.owner;
  bool get hasThis => decl.owner != null && !decl.isStatic;
}

class _Jump {
  int target = -1;
}

class _LoopCtx {
  _LoopCtx(this.brk, this.cont);
  final _Jump brk;
  final _Jump? cont;
}

class _SwitchCtx {
  _SwitchCtx(this.type);
  final IntType type;
  final Map<int, int> table = {};
  final _Jump dflt = _Jump();
}

class _Builder {
  _Builder(this.fn, this.owner);

  final CompiledFunction fn;

  /// The class of a method or constructor, whose object is slot 0.
  final StructType? owner;
  final List<Map<String, _Local>> scopes = [{}];
  int next = 0;
  final List<_LoopCtx> loops = [];
  final List<_SwitchCtx> switches = [];

  int get pc => fn.code.length;

  int emit(Op op, SourceLoc loc) {
    fn.code.add(op);
    fn.locs.add(loc);
    return fn.code.length - 1;
  }

  void removeLast() {
    fn.code.removeLast();
    fn.locs.removeLast();
  }

  int temp() => next++;

  _Local? lookup(String name) {
    for (var i = scopes.length - 1; i >= 0; i--) {
      final l = scopes[i][name];
      if (l != null) return l;
    }
    return null;
  }
}

Never _typeErr(String msg, SourceLoc loc) =>
    throw SketchError(SketchErrorKind.type, msg, loc);

/// Compiles a whole sketch for one [Machine].
class Compiler {
  Compiler(this.program, this.parser, this.m, this.libraries) : t = m.types;

  final Program program;
  final Parser parser;
  final Machine m;
  final Types t;
  final List<Library> libraries;

  final Map<String, List<_Fn>> _functions = {};
  final Map<FuncDecl, _Fn> _methodFns = {};
  final Map<String, _Local> _globals = {};
  final Map<String, NativeFn> _natives = {};
  final Map<String, NativeClass> _classes = {};
  final Map<StructType, CompiledFunction?> _memberInit = {};
  // ignore: library_private_types_in_public_api
  late _Builder b;

  static const _empty = <Object?>[];

  /// Reads the global [name] at run time, for a library call whose
  /// behaviour a sketch sets through a variable, or null when there is none.
  Ev? globalReader(String name) {
    final g = _globals[name];
    if (g == null) return null;
    final list = m.globals;
    final slot = g.slot;
    return (_) => list[slot];
  }

  // ---------------------------------------------------------------- program

  void compile() {
    for (final lib in libraries) {
      _natives.addAll(lib.functions);
      for (final c in lib.classes) {
        _classes[c.name] = c;
      }
    }
    for (final lib in libraries) {
      for (final e in lib.objects.entries) {
        final cls = _classes[e.value.$1];
        if (cls == null) {
          throw StateError('No class ${e.value.$1} for ${e.key}');
        }
        m.globals.add(e.value.$2(m));
        _globals[e.key] = _Local(m.globals.length - 1, cls.type, global: true);
      }
      for (final e in lib.variables.entries) {
        m.globals.add(e.value.$2());
        _globals[e.key] = _Local(
          m.globals.length - 1,
          e.value.$1(t),
          global: true,
        );
      }
    }
    // Every function first: sketches call functions defined later.
    for (final item in program.items) {
      if (item is FuncDecl) _registerFunction(item);
    }
    for (final st in parser.structs.values) {
      for (final list in st.methods.values) {
        for (final d in list) {
          final decl = d as FuncDecl;
          _methodFns[decl] = _Fn(
            decl,
            CompiledFunction(
              decl.displayName,
              decl.ret,
              _paramTypes(decl.params),
            ),
            decl.params,
          );
        }
      }
      for (final d in st.constructors) {
        final decl = d as FuncDecl;
        _methodFns[decl] = _Fn(
          decl,
          CompiledFunction(decl.displayName, t.void_, _paramTypes(decl.params)),
          decl.params,
        );
      }
    }
    final init = CompiledFunction('global setup', t.void_, const []);
    b = _Builder(init, null);
    for (final item in program.items) {
      if (item is VarDecl) _global(item);
    }
    _finish(init, b);
    m.initFn = init;
    for (final list in _functions.values) {
      for (final f in list) {
        _compileFunction(f);
      }
    }
    for (final f in _methodFns.values) {
      _compileFunction(f);
    }
    m.setupFn = _entry('setup');
    m.loopFn = _entry('loop');
  }

  CompiledFunction _entry(String name) {
    final list = _functions[name];
    final f = list
        ?.where((f) => f.params.isEmpty && f.decl.body != null)
        .firstOrNull;
    if (f == null) {
      throw SketchError(
        SketchErrorKind.unknownName,
        'The sketch has no $name() function. Every sketch needs both setup() and loop().',
        SourceLoc.none,
      );
    }
    return f.fn;
  }

  List<CType> _paramTypes(List<Param> ps) => [for (final p in ps) p.type];

  void _registerFunction(FuncDecl d) {
    if (d.owner != null) return;
    if (d.ret is ArrayType) {
      _typeErr('A function cannot return an array.', d.loc);
    }
    final list = _functions.putIfAbsent(d.name, () => []);
    for (final f in list) {
      if (_sameParams(f.params, d.params)) {
        if (d.body != null) {
          if (f.decl.body != null) {
            _typeErr('The function ${d.name} is defined twice.', d.loc);
          }
          f.params = mergeParams(f.params, d.params);
          f.decl = d;
        }
        return;
      }
    }
    list.add(
      _Fn(d, CompiledFunction(d.name, d.ret, _paramTypes(d.params)), d.params),
    );
  }

  bool _sameParams(List<Param> a, List<Param> b) {
    if (a.length != b.length) return false;
    for (var k = 0; k < a.length; k++) {
      if (a[k].type.name != b[k].type.name) return false;
    }
    return true;
  }

  void _finish(CompiledFunction fn, _Builder bb) {
    final ret = fn.ret;
    final dflt = ret is VoidType ? null : _defaultMaker(ret, SourceLoc.none)();
    bb.emit((s) {
      m.pop(dflt is List ? _copier(ret)!(dflt) : dflt);
      return -1;
    }, SourceLoc.none);
    fn.frameSize = bb.next;
    fn.compiled = true;
  }

  void _compileFunction(_Fn f) {
    final d = f.decl;
    if (d.body == null || f.fn.compiled) return;
    if (d.ret is RefType) {
      throw unsupported('A function that returns a reference', d.loc);
    }
    final saved = b;
    b = _Builder(f.fn, f.hasThis ? d.owner : null);
    if (f.hasThis || d.isConstructor) b.next = 1;
    for (final p in f.params) {
      final slot = b.next++;
      if (p.name != null) {
        final isRef = p.type is RefType;
        b.scopes.last[p.name!] = _Local(
          slot,
          isRef ? (p.type as RefType).target : p.type,
          isRef: isRef,
        );
      }
    }
    if (d.isConstructor) _constructorPrologue(d);
    b.scopes.add({});
    for (final st in d.body!.stmts) {
      _stmt(st);
    }
    _finish(f.fn, b);
    b = saved;
  }

  // ---------------------------------------------------------------- globals

  void _global(VarDecl d) {
    if (d.name.contains('::') || _globals.containsKey(d.name)) {
      final existing = _globals[d.name];
      if (existing != null) {
        if (d.initKind == InitKind.none) return;
        _initInto(existing.type, _slotLv(m.globals, existing.slot), d);
        return;
      }
    }
    var type = d.type;
    if (type is AutoType) {
      if (d.init == null) {
        _typeErr('auto needs a value to take its type from.', d.loc);
      }
      final v = _expr(d.init!);
      type = v.type is ArrayType ? (v.type as ArrayType).decayed : v.type;
      m.globals.add(null);
      final slot = m.globals.length - 1;
      _globals[d.name] = _Local(
        slot,
        type,
        global: true,
        constValue: d.isConst ? v.constValue : null,
      );
      final conv = convert(v, type, d.loc);
      final g = m.globals;
      _emitEval((s) => g[slot] = conv(s), d.loc);
      return;
    }
    if (type is RefType) {
      if (d.init == null || d.init is InitList) {
        _typeErr(
          'A reference must be set to a variable when it is declared.',
          d.loc,
        );
      }
      final v = _expr(d.init!);
      m.globals.add(null);
      final slot = m.globals.length - 1;
      final ev = _argFor(v, type, d.loc);
      final g = m.globals;
      _emitEval((s) => g[slot] = ev(s), d.loc);
      _globals[d.name] = _Local(slot, type.target, global: true, isRef: true);
      return;
    }
    m.globals.add(type is NativeType ? null : _defaultMaker(type, d.loc)());
    final slot = m.globals.length - 1;
    Object? cv;
    if (d.isConst &&
        d.init != null &&
        d.initKind == InitKind.expr &&
        (type is IntType || type is FloatType)) {
      cv = _tryConst(d.init!, type);
    }
    _globals[d.name] = _Local(slot, type, global: true, constValue: cv);
    if (d.isRtc) m.rtcSlots[d.name] = slot;
    if (d.isExtern && d.initKind == InitKind.none) return;
    _initInto(type, _slotLv(m.globals, slot), d);
  }

  Object? _tryConst(Expr e, CType type) {
    final save = b.pc;
    final v = _expr(e);
    if (b.pc != save || v.constValue == null) return null;
    final c = v.constValue;
    if (type is IntType && c is int) return type.wrap(c);
    if (type is IntType && c is double) return type.wrap(c.truncate());
    if (type is FloatType && c is num) return type.round(c.toDouble());
    return null;
  }

  LValue _slotLv(List<Object?> list, int i) => LValue(
    (s) => list[i],
    (s, v) => list[i] = v,
    (s) => Ptr(list, i),
    simple: true,
  );

  void _emitEval(void Function(Slots s) ev, SourceLoc loc) {
    final next = b.pc + 1;
    b.emit((s) {
      ev(s);
      return next;
    }, loc);
  }

  // ------------------------------------------------------------ conversions

  /// The value of [v] as [to], with the C conversion rules.
  Ev convert(Val v, CType target, SourceLoc loc) {
    final to = target is RefType ? target.target : target;
    final from = v.type;
    final g = v.get;
    if (to is AutoType) return rvalue(v);
    if (v.funcs != null) {
      if (to is FuncType || (to is PointerType && to.target is FuncType)) {
        final ft = to is FuncType ? to : (to as PointerType).target as FuncType;
        final f = v.funcs!.firstWhere(
          (f) => f.params.length == ft.params.length,
          orElse: () => v.funcs!.first,
        );
        final ref = FuncRef(f.fn);
        return (_) => ref;
      }
      if (to is IntType && to.isBool) return (_) => 1;
      _typeErr(
        'The function ${v.funcs!.first.decl.name} cannot be used as a ${to.name}.',
        loc,
      );
    }
    if (v.isNull) {
      if (to is PointerType || to is FuncType) return (_) => null;
      if (to is IntType) return (_) => 0;
      _typeErr('NULL cannot be a ${to.name}.', loc);
    }
    switch (to) {
      case IntType():
        if (from is IntType) {
          if (to.isBool) {
            if (from.isBool) return g;
            return (s) => (g(s) as int) != 0 ? 1 : 0;
          }
          if (to.bits == 64 || _fits(from, to)) return g;
          final bits = to.bits;
          if (to.signed) return (s) => (g(s) as int).toSigned(bits);
          final mask = to.mask;
          return (s) => (g(s) as int) & mask;
        }
        if (from is FloatType) {
          if (to.isBool) return (s) => (g(s) as double) != 0 ? 1 : 0;
          return (s) => to.wrap(floatToInt(g(s) as double, to));
        }
        if (to.isBool) {
          if (from is PointerType || from is FuncType) {
            return (s) => g(s) != null ? 1 : 0;
          }
          if (from is ArrayType || from is StringType) return (_) => 1;
          if (from is NativeType) {
            final cls = from.cls as NativeClass;
            final tr = cls.truthy;
            if (tr != null) return (s) => tr(g(s)!) ? 1 : 0;
            return (_) => 1;
          }
        }
        if (from is PointerType || from is ArrayType) {
          throw unsupported(
            'Using a memory address as a number (a cast from ${from.name} to ${to.name})',
            loc,
          );
        }
        _typeErr('A ${from.name} cannot be used as a ${to.name}.', loc);
      case FloatType():
        if (from is IntType) {
          if (from.isU64) return (s) => to.round(u64ToDouble(g(s) as int));
          if (to.bits == 64 && from.bits <= 32) {
            return (s) => (g(s) as int).toDouble();
          }
          return (s) => to.round((g(s) as int).toDouble());
        }
        if (from is FloatType) {
          if (from.bits <= to.bits) return g;
          return (s) => toF32(g(s) as double);
        }
        _typeErr('A ${from.name} cannot be used as a ${to.name}.', loc);
      case PointerType():
        if (from is ArrayType) {
          _checkPointer(from.elem, to.target, loc);
          return (s) => Ptr(g(s) as List<Object?>, 0);
        }
        if (from is PointerType) {
          _checkPointer(from.target, to.target, loc);
          return g;
        }
        if (from is FuncType && to.target is FuncType) return g;
        if (from is IntType && v.constValue == 0) return (_) => null;
        if (from is StringType) {
          _typeErr(
            'A String cannot be used as a ${to.name}. Use .c_str() to get its text.',
            loc,
          );
        }
        if (from is IntType) {
          throw unsupported(
            'Turning a number into a memory address (a cast from ${from.name} to ${to.name})',
            loc,
          );
        }
        _typeErr('A ${from.name} cannot be used as a ${to.name}.', loc);
      case FuncType():
        if (from is FuncType ||
            (from is PointerType && from.target is FuncType)) {
          return g;
        }
        _typeErr('A ${from.name} cannot be used as a function.', loc);
      case StringType():
        return stringFrom(v, loc);
      case StructType():
        if (from == to) {
          final cp = _copier(to)!;
          return (s) => cp(g(s));
        }
        _typeErr('A ${from.name} cannot be used as a ${to.name}.', loc);
      case ArrayType():
        if (from is ArrayType && from.elem == to.elem) {
          final cp = _copier(to)!;
          return (s) => cp(g(s));
        }
        _typeErr('A ${from.name} cannot be used as a ${to.name}.', loc);
      case NativeType():
        if (from is NativeType && NativeClass.isA(from, to)) return g;
        _typeErr('A ${from.name} cannot be used as a ${to.name}.', loc);
      case VoidType():
        return (s) {
          g(s);
          return null;
        };
      case AutoType() || RefType():
        return g;
    }
  }

  bool _fits(IntType from, IntType to) {
    if (from.isBool) return true;
    if (from.bits == 64) return false;
    if (from.signed == to.signed) return from.bits <= to.bits;
    if (!from.signed) return from.bits < to.bits;
    return false;
  }

  void _checkPointer(CType from, CType to, SourceLoc loc) {
    if (from == to || to is VoidType || from is VoidType) return;
    if (from is IntType && to is IntType && from.bits == to.bits) return;
    if (from is StructType && to is StructType && identical(from, to)) return;
    if (from is ArrayType && to is ArrayType && from.elem == to.elem) return;
    if (from is FuncType && to is FuncType) return;
    throw unsupported(
      'Treating memory as a different type (a ${from.name} pointer used as a ${to.name} pointer)',
      loc,
    );
  }

  /// The value of [v] for reading: arrays become pointers to their first
  /// element and function names become function values.
  Ev rvalue(Val v) {
    if (v.funcs != null) {
      final ref = FuncRef(v.funcs!.first.fn);
      return (_) => ref;
    }
    if (v.type is ArrayType) {
      final g = v.get;
      return (s) => Ptr(g(s) as List<Object?>, 0);
    }
    return v.get;
  }

  CType _valueType(Val v) =>
      v.type is ArrayType ? (v.type as ArrayType).decayed : v.type;

  bool isTextType(CType t) {
    if (t is StringType) return true;
    final elem = t is PointerType ? t.target : (t is ArrayType ? t.elem : null);
    return elem is IntType && elem.bits == 8 && !elem.isBool;
  }

  /// [v] as a Dart string of bytes: a C string, a String or one char.
  Ev textOf(Val v) {
    final ty = v.type;
    final g = v.get;
    if (ty is StringType) return g;
    if (isTextType(ty)) {
      final r = rvalue(v);
      final loc = v.loc;
      return (s) => readCString(r(s), loc);
    }
    if (ty is IntType && ty.isChar) {
      return (s) => String.fromCharCode((g(s) as int) & 0xFF);
    }
    if (ty is NativeType && (ty.cls as NativeClass).text != null) {
      final f = (ty.cls as NativeClass).text!;
      return (s) => f(g(s)!);
    }
    _typeErr('Expected text here, but this is a ${ty.name}.', v.loc);
  }

  /// [v] converted to a String, the way `String(x)` does.
  Ev stringFrom(Val v, SourceLoc loc) {
    final ty = v.type;
    final g = v.get;
    if (ty is StringType || isTextType(ty)) return textOf(v);
    if (ty is IntType) {
      if (ty.isChar) return (s) => String.fromCharCode((g(s) as int) & 0xFF);
      if (ty.isU64) return (s) => u64ToString(g(s) as int);
      return (s) => '${g(s)}';
    }
    if (ty is FloatType) {
      final board = t.board;
      return (s) => dtostrf(g(s) as double, 4, 2, board);
    }
    if (ty is NativeType && (ty.cls as NativeClass).text != null) {
      return textOf(v);
    }
    _typeErr('A ${ty.name} cannot become a String.', loc);
  }

  Object? Function(Object?)? copierFor(CType ty) => _copier(ty);

  int? constOf(Val v) {
    final c = v.constValue;
    return c is int ? c : null;
  }

  /// The compiled method [name] of [st] that takes [params] arguments,
  /// for a library that calls the sketch back on its own object.
  CompiledFunction? methodOf(StructType st, String name, int params) {
    for (final d in st.methods[name] ?? const <Object>[]) {
      final f = _methodFns[d];
      if (f != null && f.params.length == params) return f.fn;
    }
    return null;
  }

  CompiledFunction? functionValue(Val v) {
    if (v.funcs != null) return v.funcs!.first.fn;
    return null;
  }

  /// A closure that copies a value of [ty], or null when values of the
  /// type need no copy.
  Object? Function(Object?)? _copier(CType ty) {
    if (ty is StructType) {
      final fields = [for (final f in ty.fields) _copier(f.type)];
      return (v) {
        final src = v as List<Object?>;
        final out = List<Object?>.of(src);
        for (var k = 0; k < fields.length; k++) {
          final c = fields[k];
          if (c != null) out[k] = c(out[k]);
        }
        return out;
      };
    }
    if (ty is ArrayType) {
      final inner = _copier(ty.elem);
      if (inner == null) return (v) => List<Object?>.of(v as List<Object?>);
      return (v) => [for (final e in v as List<Object?>) inner(e)];
    }
    return null;
  }

  /// A closure that makes a fresh default value of [ty]: zero, an empty
  /// String, or arrays and structs of those.
  Object? Function() _defaultMaker(CType ty, SourceLoc loc) {
    switch (ty) {
      case IntType():
        return () => 0;
      case FloatType():
        return () => 0.0;
      case PointerType() || FuncType():
        return () => null;
      case StringType():
        return () => '';
      case ArrayType():
        final n = ty.length;
        if (n == null) {
          _typeErr('This array needs a size or a list of values.', loc);
        }
        final inner = _defaultMaker(ty.elem, loc);
        return () => List<Object?>.generate(n, (_) => inner(), growable: false);
      case StructType():
        if (!ty.complete) {
          _typeErr(
            'The struct ${ty.name} is used before its members are declared.',
            loc,
          );
        }
        final makers = [for (final f in ty.fields) _defaultMaker(f.type, loc)];
        return () => List<Object?>.generate(
          makers.length,
          (k) => makers[k](),
          growable: false,
        );
      case NativeType():
        final cls = ty.cls as NativeClass;
        try {
          final bound = cls.construct(CallCtx(this, cls.name, const [], loc));
          return () => bound.ev(_empty);
        } on SketchError {
          // The class needs constructor arguments, which an initializer
          // list or declaration gives later.
          return () => null;
        }
      case RefType():
        return () => null;
      case VoidType() || AutoType():
        return () => null;
    }
  }
}

/// C's conversion of a floating value to an integer: the fraction is
/// dropped. Values outside the type, which C leaves undefined, wrap.
int floatToInt(double d, IntType to) {
  if (d.isNaN) return 0;
  if (d.isInfinite) return d > 0 ? to.maxValue : to.minValue;
  if (d >= 9.2e18) {
    return to.isU64
        ? BigInt.from(d).toUnsigned(64).toSigned(64).toInt()
        : to.maxValue;
  }
  if (d <= -9.2e18) return to.minValue;
  return d.truncate();
}

double u64ToDouble(int v) =>
    v >= 0 ? v.toDouble() : (BigInt.from(v).toUnsigned(64)).toDouble();

String u64ToString(int v) =>
    v >= 0 ? '$v' : BigInt.from(v).toUnsigned(64).toString();
