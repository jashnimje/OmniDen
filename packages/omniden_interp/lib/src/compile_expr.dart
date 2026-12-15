part of 'compiler.dart';

typedef _Bin = Object? Function(Object? a, Object? b);
typedef _Test = bool Function(Slots s);

const _minInt = -0x8000000000000000;

extension _Exprs on Compiler {
  Val _expr(Expr e) {
    switch (e) {
      case IntLit(:final value, :final type):
        return Val(type, (_) => value, e.loc, constValue: value);
      case FloatLit(:final value, :final type):
        return Val(type, (_) => value, e.loc, constValue: value);
      case StrLit(:final bytes):
        final lit = List<Object?>.filled(bytes.length + 1, 0);
        for (var k = 0; k < bytes.length; k++) {
          lit[k] = t.char.wrap(bytes[k]);
        }
        return Val(ArrayType(t.char, lit.length), (_) => lit, e.loc);
      case NullLit():
        return Val(PointerType(t.void_), (_) => null, e.loc, isNull: true);
      case Ident(:final name):
        return _ident(name, e.loc);
      case Scoped(:final scope, :final name):
        return _scoped(scope, name, e.loc);
      case This():
        final owner = b.owner;
        if (owner == null) {
          _typeErr('"this" can only be used inside a class method.', e.loc);
        }
        return Val(PointerType(owner), (s) => Ptr([s[0]], 0), e.loc);
      case Unary():
        return _unary(e);
      case Postfix(:final op, :final operand):
        return _incDec(
          _expr(operand),
          op == '++' ? 1 : -1,
          prefix: false,
          loc: e.loc,
        );
      case Binary(:final op):
        if (op == '&&' || op == '||') return _logical(e);
        return _binop(op, _expr(e.left), _expr(e.right), e.loc);
      case Assign():
        return _assign(e);
      case Cond():
        return _ternary(e);
      case Comma(:final left, :final right):
        final l = _expr(left);
        if (!l.isTemp) _emitEval(l.get, e.loc);
        return _expr(right);
      case Call():
        return _call(e);
      case Index():
        return _index(e);
      case Member():
        return _member(e);
      case Cast(:final type, :final operand):
        return _cast(type, _expr(operand), e.loc);
      case Construct(:final type, :final args):
        return _construct(type, args, e.loc);
      case SizeofType(:final type):
        return _sizeVal(type, e.loc);
      case SizeofExpr(:final operand):
        final saved = b;
        b = _Builder(CompiledFunction('sizeof', t.void_, const []), saved.owner)
          ..scopes.addAll(saved.scopes)
          ..next = saved.next;
        final v = _expr(operand);
        b = saved;
        return _sizeVal(v.type, e.loc);
      case InitList():
        _typeErr(
          'A list in braces needs a type here, such as a variable it initializes.',
          e.loc,
        );
    }
  }

  Val _sizeVal(CType ty, SourceLoc loc) {
    if (ty is ArrayType && ty.length == null) {
      _typeErr('sizeof needs an array with a known length.', loc);
    }
    if (ty is VoidType) _typeErr('sizeof(void) has no size.', loc);
    final n = ty.size(t.board);
    return Val(t.sizeT, (_) => n, loc, constValue: n);
  }

  // ------------------------------------------------------------------ names

  Val _localVal(_Local l, SourceLoc loc) {
    final i = l.slot;
    if (l.global && l.isRef) {
      final g = m.globals;
      Ptr at(Slots s) => g[i] as Ptr;
      return Val(
        l.type,
        (s) => at(s).read(loc),
        loc,
        lv: LValue((s) => at(s).read(loc), (s, v) => at(s).write(v, loc), at),
      );
    }
    if (l.global) {
      final g = m.globals;
      return Val(
        l.type,
        (s) => g[i],
        loc,
        lv: LValue(
          (s) => g[i],
          (s, v) => g[i] = v,
          (s) => Ptr(g, i),
          simple: true,
        ),
        constValue: l.constValue,
      );
    }
    if (l.isRef) {
      return Val(
        l.type,
        (s) {
          final p = s[i] as Ptr;
          return p.base[p.index];
        },
        loc,
        lv: LValue(
          (s) {
            final p = s[i] as Ptr;
            return p.base[p.index];
          },
          (s, v) {
            final p = s[i] as Ptr;
            p.base[p.index] = v;
          },
          (s) => s[i] as Ptr,
        ),
      );
    }
    return Val(
      l.type,
      (s) => s[i],
      loc,
      lv: LValue(
        (s) => s[i],
        (s, v) => s[i] = v,
        (s) => Ptr(s, i),
        simple: true,
      ),
      constValue: l.constValue,
    );
  }

  Val _fieldVal(Ev obj, Field f, SourceLoc loc) {
    final k = f.index;
    return Val(
      f.type,
      (s) => (obj(s) as List<Object?>)[k],
      loc,
      lv: LValue(
        (s) => (obj(s) as List<Object?>)[k],
        (s, v) => (obj(s) as List<Object?>)[k] = v,
        (s) => Ptr(obj(s) as List<Object?>, k),
      ),
    );
  }

  Val _ident(String name, SourceLoc loc) {
    final l = b.lookup(name);
    if (l != null) return _localVal(l, loc);
    final owner = b.owner;
    if (owner != null) {
      final f = owner.field(name);
      if (f != null) return _fieldVal((s) => s[0], f, loc);
      final st = _globals['${owner.name}::$name'];
      if (st != null) return _localVal(st, loc);
      final ms = owner.methods[name];
      if (ms != null) {
        return Val(
          FuncType(t.void_, const []),
          (_) => null,
          loc,
          funcs: [for (final d in ms) _methodFns[d]!],
        );
      }
    }
    final g = _globals[name];
    if (g != null) return _localVal(g, loc);
    final fns = _functions[name];
    if (fns != null) {
      final f = fns.first;
      return Val(FuncType(f.fn.ret, f.fn.params), (_) => null, loc, funcs: fns);
    }
    final ec = parser.enumConstants[name];
    if (ec != null) return Val(ec.$1, (_) => ec.$2, loc, constValue: ec.$2);
    if (_natives.containsKey(name)) {
      _typeErr(
        '$name is a function, so it needs ( ) to be called, such as $name().',
        loc,
      );
    }
    throw SketchError(
      SketchErrorKind.unknownName,
      _unknownMessage(name, 'variable'),
      loc,
    );
  }

  Val _scoped(String scope, String name, SourceLoc loc) {
    final ec = parser.enumConstants['$scope::$name'];
    if (ec != null) return Val(ec.$1, (_) => ec.$2, loc, constValue: ec.$2);
    final g = _globals['$scope::$name'];
    if (g != null) return _localVal(g, loc);
    final st = parser.structs[scope];
    if (st != null) {
      final ms = st.methods[name];
      if (ms != null) {
        return Val(
          FuncType(t.void_, const []),
          (_) => null,
          loc,
          funcs: [for (final d in ms) _methodFns[d]!],
        );
      }
      throw SketchError(
        SketchErrorKind.unknownName,
        '${st.name} has no member called $name.',
        loc,
      );
    }
    if (_classes.containsKey(scope)) {
      throw unsupported('$scope::$name', loc);
    }
    throw SketchError(
      SketchErrorKind.unknownName,
      'There is no class, struct or enum called $scope.',
      loc,
    );
  }

  String _unknownMessage(String name, String what) {
    final known = <String>{
      ..._functions.keys,
      ..._natives.keys,
      ..._globals.keys,
      for (final sc in b.scopes) ...sc.keys,
    };
    String? best;
    var bestD = 3;
    for (final k in known) {
      if (k.contains('::')) continue;
      final d = _distance(k.toLowerCase(), name.toLowerCase());
      if (d < bestD) {
        bestD = d;
        best = k;
      }
    }
    final hint = best == null ? '' : ' Did you mean $best?';
    if (what == 'function') {
      return 'There is no function called $name.$hint Check the spelling, the #include for its '
          'library, or that the function is defined in the sketch.';
    }
    return 'There is no variable or function called $name.$hint Check the spelling, and that it is '
        'declared before it is used.';
  }

  // ---------------------------------------------------------------- testing

  /// [v] as a condition.
  _Test _test(Val v) {
    final ty = v.type;
    final g = v.get;
    if (v.funcs != null) return (_) => true;
    switch (ty) {
      case IntType():
        return (s) => (g(s) as int) != 0;
      case FloatType():
        return (s) => (g(s) as double) != 0;
      case PointerType() || FuncType():
        return (s) => g(s) != null;
      case ArrayType() || StringType():
        return (_) => true;
      case NativeType():
        final tr = (ty.cls as NativeClass).truthy;
        if (tr != null) return (s) => tr(g(s)!);
        return (_) => true;
      default:
        _typeErr(
          'A ${ty.name} cannot be used as a true or false condition.',
          v.loc,
        );
    }
  }

  Val _boolVal(_Test f, SourceLoc loc) =>
      Val(t.bool_, (s) => f(s) ? 1 : 0, loc);

  Val _logical(Binary e) {
    final and = e.op == '&&';
    final l = _test(_expr(e.left));
    final tmp = b.temp();
    final at = b.pc;
    final end = _Jump();
    b.emit((s) {
      final v = l(s);
      s[tmp] = v ? 1 : 0;
      return v == and ? at + 1 : end.target;
    }, e.loc);
    final r = _test(_expr(e.right));
    if (b.pc == at + 1) {
      b.removeLast();
      if (and) return _boolVal((s) => l(s) && r(s), e.loc);
      return _boolVal((s) => l(s) || r(s), e.loc);
    }
    final next = b.pc + 1;
    b.emit((s) {
      s[tmp] = r(s) ? 1 : 0;
      return next;
    }, e.loc);
    end.target = b.pc;
    return Val(t.bool_, (s) => s[tmp], e.loc, isTemp: true);
  }

  Val _ternary(Cond e) {
    final condVal = _expr(e.cond);
    final c = _test(condVal);
    final flag = b.temp();
    final at = b.pc;
    final elseJ = _Jump();
    final endJ = _Jump();
    b.emit((s) {
      final v = c(s);
      s[flag] = v;
      return v ? at + 1 : elseJ.target;
    }, e.loc);
    final a = _expr(e.then);
    final ta = b.temp();
    final at2 = b.pc;
    final ag = a.get;
    b.emit((s) {
      s[ta] = ag(s);
      return endJ.target;
    }, e.loc);
    elseJ.target = b.pc;
    final bv = _expr(e.otherwise);
    final ty = _resultType(a, bv, e.loc);
    if (at2 == at + 1 && b.pc == at2 + 1) {
      b.removeLast();
      b.removeLast();
      final ca = convert(a, ty, e.loc);
      final cb = convert(bv, ty, e.loc);
      return Val(
        ty,
        (s) => c(s) ? ca(s) : cb(s),
        e.loc,
        constValue: _foldTernary(condVal, a, bv, ty, e.loc),
      );
    }
    final tb = b.temp();
    final bg = bv.get;
    final next = b.pc + 1;
    b.emit((s) {
      s[tb] = bg(s);
      return next;
    }, e.loc);
    endJ.target = b.pc;
    final ca = convert(
      Val(a.type, (s) => s[ta], e.loc, funcs: a.funcs, isNull: a.isNull),
      ty,
      e.loc,
    );
    final cb = convert(
      Val(bv.type, (s) => s[tb], e.loc, funcs: bv.funcs, isNull: bv.isNull),
      ty,
      e.loc,
    );
    return Val(ty, (s) => s[flag] == true ? ca(s) : cb(s), e.loc, isTemp: true);
  }

  Object? _foldTernary(Val cond, Val a, Val bv, CType ty, SourceLoc loc) {
    final c = cond.constValue;
    if (c is! num || a.constValue == null || bv.constValue == null) return null;
    final v = c != 0 ? a : bv;
    try {
      return convert(v, ty, loc)(Compiler._empty);
    } on Object {
      return null;
    }
  }

  CType _resultType(Val a, Val bv, SourceLoc loc) {
    final at = _valueType(a);
    final bt = _valueType(bv);
    if (at == bt && !a.isNull) return at;
    if (at.isArith && bt.isArith) return t.common(at, bt);
    if (at is StringType || bt is StringType) return t.string;
    if (a.isNull) return bt;
    if (bv.isNull) return at;
    if (at is PointerType && bt is PointerType) return at;
    if (at is PointerType && bt is IntType) return at;
    if (bt is PointerType && at is IntType) return bt;
    if (at == bt) return at;
    if (at is VoidType || bt is VoidType) return t.void_;
    _typeErr(
      'The two choices of ?: have different types (${at.name} and ${bt.name}).',
      loc,
    );
  }

  // -------------------------------------------------------------- operators

  Val _unary(Unary e) {
    final loc = e.loc;
    switch (e.op) {
      case '++' || '--':
        return _incDec(
          _expr(e.operand),
          e.op == '++' ? 1 : -1,
          prefix: true,
          loc: loc,
        );
      case '!':
        final v = _expr(e.operand);
        final f = _test(v);
        final c = v.constValue;
        return Val(
          t.bool_,
          (s) => f(s) ? 0 : 1,
          loc,
          constValue: c is num ? (c == 0 ? 1 : 0) : null,
        );
      case '&':
        final v = _expr(e.operand);
        if (v.funcs != null) return v;
        final lv = v.lv;
        if (lv == null) {
          _typeErr('& needs a variable to take the address of.', loc);
        }
        return Val(PointerType(v.type), lv.addr, loc);
      case '*':
        final v = _expr(e.operand);
        final ty = _valueType(v);
        if (ty is PointerType && ty.target is FuncType) {
          return Val(ty.target, v.get, loc);
        }
        if (ty is FuncType) return v;
        if (ty is! PointerType) {
          _typeErr('* needs a pointer, but this is a ${ty.name}.', loc);
        }
        if (ty.target is VoidType) {
          _typeErr(
            'A void pointer must be cast to a type before reading it.',
            loc,
          );
        }
        final p = rvalue(v);
        return Val(
          ty.target,
          (s) => _deref(p(s), loc).read(loc),
          loc,
          lv: LValue(
            (s) => _deref(p(s), loc).read(loc),
            (s, x) => _deref(p(s), loc).write(x, loc),
            (s) => _deref(p(s), loc),
          ),
        );
    }
    final v = _expr(e.operand);
    final ty = _valueType(v);
    if (ty is FloatType) {
      final g = convert(v, ty, loc);
      final c = v.constValue;
      if (e.op == '-') {
        return Val(
          ty,
          (s) => -(g(s) as double),
          loc,
          constValue: c is double ? -c : null,
        );
      }
      if (e.op == '+') return Val(ty, g, loc, constValue: c);
      _typeErr('~ works only on whole numbers, not on a ${ty.name}.', loc);
    }
    if (ty is! IntType) {
      _typeErr('${e.op} needs a number, but this is a ${ty.name}.', loc);
    }
    final pt = t.promote(ty);
    final g = convert(v, pt, loc);
    final w = _wrapper(pt);
    final Ev ev = switch (e.op) {
      '-' => (s) => w(-(g(s) as int)),
      '+' => g,
      _ => (s) => w(~(g(s) as int)),
    };
    return Val(
      pt,
      ev,
      loc,
      constValue: v.constValue is int ? ev(Compiler._empty) : null,
    );
  }

  Ptr _deref(Object? p, SourceLoc loc) {
    if (p == null) {
      throw RuntimeFault(
        'This reads or writes through a NULL pointer, which points at nothing.',
        loc,
      );
    }
    return p as Ptr;
  }

  int Function(int) _wrapper(IntType ty) {
    if (ty.isBool) return (v) => v != 0 ? 1 : 0;
    if (ty.bits == 64) return (v) => v;
    final bits = ty.bits;
    final mask = ty.mask;
    if (ty.signed) return (v) => v.toSigned(bits);
    return (v) => v & mask;
  }

  /// A value-level conversion between arithmetic types.
  Object? Function(Object?) _cv(CType from, CType to, SourceLoc loc) {
    if (to is IntType) {
      if (from is IntType) {
        if (to.isBool) return (v) => (v as int) != 0 ? 1 : 0;
        if (to.bits == 64 || _fits(from, to)) return (v) => v;
        final w = _wrapper(to);
        return (v) => w(v as int);
      }
      if (from is FloatType) {
        if (to.isBool) return (v) => (v as double) != 0 ? 1 : 0;
        return (v) => to.wrap(floatToInt(v as double, to));
      }
    }
    if (to is FloatType) {
      if (from is IntType) {
        if (from.isU64) return (v) => to.round(u64ToDouble(v as int));
        return (v) => to.round((v as int).toDouble());
      }
      if (from is FloatType) {
        return from.bits <= to.bits ? (v) => v : (v) => toF32(v as double);
      }
    }
    _typeErr('A ${from.name} cannot be used as a ${to.name} here.', loc);
  }

  Val _incDec(
    Val v,
    int delta, {
    required bool prefix,
    required SourceLoc loc,
  }) {
    final lv = v.lv;
    if (lv == null) {
      _typeErr('${delta > 0 ? '++' : '--'} needs a variable.', loc);
    }
    final ty = v.type;
    Object? Function(Object?) step;
    if (ty is IntType) {
      if (ty.isBool) {
        if (delta < 0) _typeErr('-- cannot be used on a bool.', loc);
        step = (_) => 1;
      } else {
        final w = _wrapper(ty);
        step = (o) => w((o as int) + delta);
      }
    } else if (ty is FloatType) {
      step = (o) => ty.round((o as double) + delta);
    } else if (ty is PointerType) {
      step = (o) => _deref(o, loc).plus(delta);
    } else {
      _typeErr(
        '${delta > 0 ? '++' : '--'} needs a number or a pointer, but this is a ${ty.name}.',
        loc,
      );
    }
    if (lv.simple) {
      final get = lv.get;
      final set = lv.set;
      return Val(
        ty,
        prefix
            ? (s) {
                final n = step(get(s));
                set(s, n);
                return n;
              }
            : (s) {
                final o = get(s);
                set(s, step(o));
                return o;
              },
        loc,
      );
    }
    final addr = lv.addr;
    return Val(ty, (s) {
      final p = addr(s);
      final o = p.read(loc);
      final n = step(o);
      p.base[p.index] = n;
      return prefix ? n : o;
    }, loc);
  }

  static const _compare = {'==', '!=', '<', '>', '<=', '>='};

  Val _binop(String op, Val l, Val r, SourceLoc loc) {
    final lt = _valueType(l);
    final rt = _valueType(r);
    if (op == '+' && (lt is StringType || rt is StringType)) {
      final a = stringFrom(l, loc);
      final c = stringFrom(r, loc);
      return Val(t.string, (s) => (a(s) as String) + (c(s) as String), loc);
    }
    if (_compare.contains(op) && (lt is StringType || rt is StringType)) {
      if (!(isTextType(lt) && isTextType(rt))) {
        _typeErr('A String can only be compared with text.', loc);
      }
      final a = textOf(l);
      final c = textOf(r);
      final f = _cmpFn(op);
      return Val(
        t.bool_,
        (s) => f((a(s) as String).compareTo(c(s) as String)) ? 1 : 0,
        loc,
      );
    }
    if (lt is PointerType ||
        rt is PointerType ||
        l.isNull ||
        r.isNull ||
        lt is FuncType ||
        rt is FuncType) {
      return _pointerOp(op, l, r, lt, rt, loc);
    }
    if (!lt.isArith || !rt.isArith) {
      final what = !lt.isArith ? lt.name : rt.name;
      _typeErr('$op cannot be used with a $what.', loc);
    }
    final shift = op == '<<' || op == '>>';
    final ty = shift ? (lt is IntType ? t.promote(lt) : lt) : t.common(lt, rt);
    final cmp = _compare.contains(op);
    final a = convert(l, ty, loc);
    final c = shift
        ? (rt is IntType
              ? convert(r, t.promote(rt), loc)
              : convert(r, t.int_, loc))
        : convert(r, ty, loc);
    if (shift && rt is! IntType) {
      _typeErr('A shift amount must be a whole number.', loc);
    }
    final f = _arith(op, ty, loc);
    Object? ev(Slots s) => f(a(s), c(s));
    final rtype = cmp ? t.bool_ : ty;
    Object? cv;
    if (l.constValue != null && r.constValue != null) {
      try {
        cv = ev(Compiler._empty);
      } on RuntimeFault {
        cv = null;
      }
    }
    return Val(rtype, ev, loc, constValue: cv);
  }

  bool Function(int) _cmpFn(String op) => switch (op) {
    '==' => (c) => c == 0,
    '!=' => (c) => c != 0,
    '<' => (c) => c < 0,
    '>' => (c) => c > 0,
    '<=' => (c) => c <= 0,
    _ => (c) => c >= 0,
  };

  /// The arithmetic of [op] on two values already converted to [ty].
  _Bin _arith(String op, CType ty, SourceLoc loc) {
    if (ty is FloatType) {
      final f32 = ty.bits == 32;
      switch (op) {
        case '+':
          return f32
              ? (a, b) => toF32((a as double) + (b as double))
              : (a, b) => (a as double) + (b as double);
        case '-':
          return f32
              ? (a, b) => toF32((a as double) - (b as double))
              : (a, b) => (a as double) - (b as double);
        case '*':
          return f32
              ? (a, b) => toF32((a as double) * (b as double))
              : (a, b) => (a as double) * (b as double);
        case '/':
          return f32
              ? (a, b) => toF32((a as double) / (b as double))
              : (a, b) => (a as double) / (b as double);
        case '==':
          return (a, b) => a == b ? 1 : 0;
        case '!=':
          return (a, b) => (a as double) != (b as double) ? 1 : 0;
        case '<':
          return (a, b) => (a as double) < (b as double) ? 1 : 0;
        case '>':
          return (a, b) => (a as double) > (b as double) ? 1 : 0;
        case '<=':
          return (a, b) => (a as double) <= (b as double) ? 1 : 0;
        case '>=':
          return (a, b) => (a as double) >= (b as double) ? 1 : 0;
      }
      _typeErr(
        '$op works only on whole numbers, not on a ${ty.name}. Use fmod() for the remainder of a float.',
        loc,
      );
    }
    final it = ty as IntType;
    final w = _wrapper(it);
    final u64 = it.isU64;
    switch (op) {
      case '+':
        return (a, b) => w((a as int) + (b as int));
      case '-':
        return (a, b) => w((a as int) - (b as int));
      case '*':
        return (a, b) => w((a as int) * (b as int));
      case '/':
        return (a, b) {
          final y = b as int;
          if (y == 0) {
            throw RuntimeFault(
              'Division by zero. A whole number cannot be divided by 0.',
              loc,
            );
          }
          if (u64) return _u64div(a as int, y, false);
          return w((a as int) ~/ y);
        };
      case '%':
        return (a, b) {
          final y = b as int;
          if (y == 0) {
            throw RuntimeFault(
              'Division by zero: the remainder (%) of dividing by 0.',
              loc,
            );
          }
          if (u64) return _u64div(a as int, y, true);
          return w((a as int).remainder(y));
        };
      case '&':
        return (a, b) => w((a as int) & (b as int));
      case '|':
        return (a, b) => w((a as int) | (b as int));
      case '^':
        return (a, b) => w((a as int) ^ (b as int));
      case '<<':
        return (a, b) {
          final n = b as int;
          if (n < 0) {
            throw RuntimeFault('A shift by a negative amount ($n).', loc);
          }
          return n >= 64 ? 0 : w((a as int) << n);
        };
      case '>>':
        return (a, b) {
          final n = b as int;
          if (n < 0) {
            throw RuntimeFault('A shift by a negative amount ($n).', loc);
          }
          final x = a as int;
          if (u64) return n >= 64 ? 0 : x >>> n;
          return n >= 64 ? (x < 0 ? -1 : 0) : w(x >> n);
        };
      case '==':
        return (a, b) => a == b ? 1 : 0;
      case '!=':
        return (a, b) => a != b ? 1 : 0;
    }
    if (u64) {
      return switch (op) {
        '<' => (
          a,
          b,
        ) => ((a as int) ^ _minInt) < ((b as int) ^ _minInt) ? 1 : 0,
        '>' => (
          a,
          b,
        ) => ((a as int) ^ _minInt) > ((b as int) ^ _minInt) ? 1 : 0,
        '<=' => (
          a,
          b,
        ) => ((a as int) ^ _minInt) <= ((b as int) ^ _minInt) ? 1 : 0,
        _ => (a, b) => ((a as int) ^ _minInt) >= ((b as int) ^ _minInt) ? 1 : 0,
      };
    }
    return switch (op) {
      '<' => (a, b) => (a as int) < (b as int) ? 1 : 0,
      '>' => (a, b) => (a as int) > (b as int) ? 1 : 0,
      '<=' => (a, b) => (a as int) <= (b as int) ? 1 : 0,
      '>=' => (a, b) => (a as int) >= (b as int) ? 1 : 0,
      _ => _typeErr('Unknown operator $op.', loc),
    };
  }

  int _u64div(int a, int b, bool rem) {
    final x = BigInt.from(a).toUnsigned(64);
    final y = BigInt.from(b).toUnsigned(64);
    return (rem ? x.remainder(y) : x ~/ y).toSigned(64).toInt();
  }

  Val _pointerOp(String op, Val l, Val r, CType lt, CType rt, SourceLoc loc) {
    final lp = lt is PointerType || lt is FuncType || l.isNull;
    final rp = rt is PointerType || rt is FuncType || r.isNull;
    if (lp && rp || (_compare.contains(op) && (lp || rp))) {
      if (!_compare.contains(op) && op != '-') {
        _typeErr('$op cannot be used on two pointers.', loc);
      }
      final a = l.isNull || (lt is IntType && l.constValue == 0)
          ? (Slots s) => null
          : rvalue(l);
      final c = r.isNull || (rt is IntType && r.constValue == 0)
          ? (Slots s) => null
          : rvalue(r);
      if ((lt is IntType && l.constValue != 0) ||
          (rt is IntType && r.constValue != 0)) {
        throw unsupported(
          'Comparing a pointer with a number other than 0',
          loc,
        );
      }
      if (op == '-') {
        return Val(t.board.intBits == 16 ? t.int_ : t.long, (s) {
          final x = _deref(a(s), loc);
          final y = _deref(c(s), loc);
          if (!identical(x.base, y.base)) {
            throw RuntimeFault(
              'Subtracting pointers into two different arrays.',
              loc,
            );
          }
          return x.index - y.index;
        }, loc);
      }
      if (op == '==' || op == '!=') {
        final eq = op == '==';
        return Val(t.bool_, (s) => (a(s) == c(s)) == eq ? 1 : 0, loc);
      }
      final f = _cmpFn(op);
      return Val(t.bool_, (s) {
        final x = _deref(a(s), loc);
        final y = _deref(c(s), loc);
        return f(x.index - y.index) ? 1 : 0;
      }, loc);
    }
    if (op != '+' && op != '-') {
      _typeErr('$op cannot be used on a pointer.', loc);
    }
    if (lp && rt is IntType) {
      final p = rvalue(l);
      final n = convert(r, t.long, loc);
      final sign = op == '+' ? 1 : -1;
      return Val(lt, (s) => _deref(p(s), loc).plus(sign * (n(s) as int)), loc);
    }
    if (rp && lt is IntType && op == '+') {
      final p = rvalue(r);
      final n = convert(l, t.long, loc);
      return Val(rt, (s) => _deref(p(s), loc).plus(n(s) as int), loc);
    }
    _typeErr('$op cannot be used with a ${lt.name} and a ${rt.name}.', loc);
  }

  // ------------------------------------------------------------- assignment

  Val _assign(Assign e) {
    final loc = e.loc;
    final target = _expr(e.target);
    final lv = target.lv;
    if (lv == null) {
      _typeErr('The left side of ${e.op} must be a variable.', loc);
    }
    final ty = target.type;
    if (ty is ArrayType) {
      _typeErr(
        'An array cannot be assigned as a whole. Copy its elements one by one.',
        loc,
      );
    }
    if (e.op == '=') {
      final Ev conv;
      if (e.value is InitList) {
        conv = _initValue(ty, e.value, loc);
      } else {
        conv = convert(_expr(e.value), ty, loc);
      }
      final set = lv.set;
      return Val(ty, (s) {
        final v = conv(s);
        set(s, v);
        return v;
      }, loc);
    }
    final op = e.op.substring(0, e.op.length - 1);
    final v = _expr(e.value);
    if (ty is StringType) {
      if (op != '+') _typeErr('Only += works on a String.', loc);
      final add = stringFrom(v, loc);
      final get = lv.get;
      final set = lv.set;
      return Val(ty, (s) {
        final n = (get(s) as String) + (add(s) as String);
        set(s, n);
        return n;
      }, loc);
    }
    if (ty is PointerType) {
      if (op != '+' && op != '-') {
        _typeErr('$op= cannot be used on a pointer.', loc);
      }
      final n = convert(v, t.long, loc);
      final sign = op == '+' ? 1 : -1;
      final get = lv.get;
      final set = lv.set;
      return Val(ty, (s) {
        final p = _deref(get(s), loc).plus(sign * (n(s) as int));
        set(s, p);
        return p;
      }, loc);
    }
    final vt = _valueType(v);
    if (!ty.isArith || !vt.isArith) {
      _typeErr('${e.op} needs numbers on both sides.', loc);
    }
    final shift = op == '<<' || op == '>>';
    final ct = shift ? t.promote(ty as IntType) : t.common(ty, vt);
    final toC = _cv(ty, ct, loc);
    final back = _cv(ct, ty, loc);
    final rv = shift
        ? convert(v, vt is IntType ? t.promote(vt) : t.int_, loc)
        : convert(v, ct, loc);
    final f = _arith(op, ct, loc);
    if (lv.simple) {
      final get = lv.get;
      final set = lv.set;
      return Val(ty, (s) {
        final n = back(f(toC(get(s)), rv(s)));
        set(s, n);
        return n;
      }, loc);
    }
    final addr = lv.addr;
    return Val(ty, (s) {
      final p = addr(s);
      final n = back(f(toC(p.read(loc)), rv(s)));
      p.base[p.index] = n;
      return n;
    }, loc);
  }

  // ------------------------------------------------------------------ casts

  Val _cast(CType to, Val v, SourceLoc loc) {
    if (to is VoidType) {
      return Val(t.void_, convert(v, to, loc), loc, isTemp: v.isTemp);
    }
    final from = _valueType(v);
    if (to is PointerType &&
        from is IntType &&
        v.constValue != 0 &&
        !v.isNull) {
      throw unsupported(
        'Turning a number into a memory address (a cast from ${from.name} to ${to.name})',
        loc,
      );
    }
    final ev = convert(v, to, loc);
    Object? cv;
    if (v.constValue != null && to.isArith) {
      try {
        cv = ev(Compiler._empty);
      } on Object {
        cv = null;
      }
    }
    return Val(to, ev, loc, constValue: cv);
  }
}

int _distance(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 99;
  final d = List.generate(
    a.length + 1,
    (i) => List<int>.filled(b.length + 1, 0),
  );
  for (var i = 0; i <= a.length; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= b.length; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      d[i][j] = [
        d[i - 1][j] + 1,
        d[i][j - 1] + 1,
        d[i - 1][j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
    }
  }
  return d[a.length][b.length];
}
