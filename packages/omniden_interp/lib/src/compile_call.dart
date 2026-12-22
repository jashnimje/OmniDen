part of 'compiler.dart';

extension _Calls on Compiler {
  // ------------------------------------------------------------------ calls

  Val _call(Call e) {
    final callee = e.callee;
    final loc = e.loc;
    if (callee is Ident && callee.name == '__omni_new') {
      final v = _expr(e.args.single);
      final get = rvalue(v);
      return Val(PointerType(v.type), (s) => Ptr([get(s)], 0), loc);
    }
    if (callee is Ident) {
      final name = callee.name;
      final local = b.lookup(name);
      if (local != null) {
        return _callIndirect(_localVal(local, loc), e.args, loc);
      }
      final owner = b.owner;
      if (owner != null) {
        final ms = owner.methods[name];
        if (ms != null) {
          final fns = [for (final d in ms) _methodFns[d]!];
          return _callUser(fns, e.args, (s) => s[0], name, loc);
        }
        final f = owner.field(name);
        if (f != null) {
          return _callIndirect(_fieldVal((s) => s[0], f, loc), e.args, loc);
        }
      }
      final fns = _functions[name];
      if (fns != null) return _callUser(fns, e.args, null, name, loc);
      final g = _globals[name];
      if (g != null) return _callIndirect(_localVal(g, loc), e.args, loc);
      final nf = _natives[name];
      if (nf != null) return _callNative(nf, name, e.args, loc);
      if (_classes.containsKey(name)) {
        return _construct(_classes[name]!.type, e.args, loc);
      }
      throw SketchError(
        SketchErrorKind.unknownName,
        _unknownMessage(name, 'function'),
        callee.loc,
      );
    }
    if (callee is Member) {
      var obj = _expr(callee.base);
      if (callee.arrow) obj = _derefVal(obj, callee.loc);
      final ty = obj.type;
      final name = callee.name;
      switch (ty) {
        case StructType():
          final ms = ty.methods[name];
          if (ms != null) {
            final fns = [for (final d in ms) _methodFns[d]!];
            final self = obj.get;
            return _callUser(
              fns,
              e.args,
              fns.first.hasThis ? self : null,
              name,
              loc,
            );
          }
          final f = ty.field(name);
          if (f != null) {
            return _callIndirect(_fieldVal(obj.get, f, loc), e.args, loc);
          }
          throw SketchError(
            SketchErrorKind.unknownName,
            '${ty.name} has no method called $name.',
            callee.loc,
          );
        case StringType():
          final nf = stringMethodsOf(this)[name];
          if (nf == null) {
            throw SketchError(
              SketchErrorKind.unknownName,
              'String has no method called $name.',
              callee.loc,
            );
          }
          return _callNative(nf, 'String.$name', e.args, loc, self: obj);
        case NativeType():
          final cls = ty.cls as NativeClass;
          final nf = cls.methods[name];
          if (nf == null) {
            throw SketchError(
              SketchErrorKind.unknownName,
              '${cls.name} has no method called $name in the offline interpreter\'s model of its library. '
              '$runsExactlyElsewhere',
              callee.loc,
            );
          }
          return _callNative(nf, name, e.args, loc, self: obj);
        default:
          _typeErr(
            '.$name() needs an object, but this is a ${ty.name}.',
            callee.loc,
          );
      }
    }
    if (callee is Scoped) {
      final st = parser.structs[callee.scope];
      if (st != null) {
        final ms = st.methods[callee.name];
        if (ms == null) {
          throw SketchError(
            SketchErrorKind.unknownName,
            '${st.name} has no method called ${callee.name}.',
            loc,
          );
        }
        final fns = [for (final d in ms) _methodFns[d]!];
        final own = b.owner;
        return _callUser(
          fns,
          e.args,
          fns.first.hasThis && own == st ? (s) => s[0] : null,
          callee.name,
          loc,
        );
      }
      final cls = _classes[callee.scope];
      if (cls != null) {
        final nf = cls.statics[callee.name];
        if (nf == null) {
          throw unsupported('${callee.scope}::${callee.name}', loc);
        }
        return _callNative(nf, '${callee.scope}::${callee.name}', e.args, loc);
      }
    }
    return _callIndirect(_expr(callee), e.args, loc);
  }

  Val _derefVal(Val v, SourceLoc loc) {
    final ty = _valueType(v);
    if (ty is! PointerType) {
      _typeErr('-> needs a pointer, but this is a ${ty.name}.', loc);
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

  int _score(Val v, CType p) {
    if (p is RefType) p = p.target;
    final a = _valueType(v);
    if (v.funcs != null) {
      return (p is FuncType || p is PointerType && p.target is FuncType)
          ? 4
          : -100;
    }
    if (v.isNull) return p is PointerType ? 4 : (p is IntType ? 1 : -100);
    if (a.name == p.name) return 5;
    if (a is IntType && p is IntType) return (a.isChar == p.isChar) ? 3 : 2;
    if (a is FloatType && p is FloatType) return 3;
    if (a.isArith && p.isArith) return 1;
    if (a is PointerType && p is PointerType) {
      final x = a.target;
      final y = p.target;
      if (x == y) return 4;
      if (y is VoidType || x is IntType && y is IntType && x.bits == y.bits) {
        return 3;
      }
      return -100;
    }
    if (p is StringType && (isTextType(a) || a.isArith)) {
      return isTextType(a) ? 2 : 1;
    }
    if (a is StructType && p is StructType) return identical(a, p) ? 5 : -100;
    if (a is NativeType && p is NativeType) {
      return a == p ? 5 : (NativeClass.isA(a, p) ? 4 : -100);
    }
    if (a is IntType && p is PointerType && v.constValue == 0) return 1;
    return -100;
  }

  _Fn _pick(List<_Fn> cands, List<Val?> args, String name, SourceLoc loc) {
    final viable = cands.where((f) {
      final ps = f.params;
      if (args.length > ps.length) return false;
      for (var k = args.length; k < ps.length; k++) {
        if (ps[k].defaultValue == null) return false;
      }
      return true;
    }).toList();
    if (viable.isEmpty) {
      if (cands.length == 1) {
        final ps = cands.first.params;
        final req = ps.where((p) => p.defaultValue == null).length;
        final want = req == ps.length ? '${ps.length}' : '$req to ${ps.length}';
        _typeErr(
          '$name takes $want argument${ps.length == 1 ? '' : 's'}, but ${args.length} '
          '${args.length == 1 ? 'was' : 'were'} given.',
          loc,
        );
      }
      _typeErr(
        'No version of $name takes ${args.length} argument${args.length == 1 ? '' : 's'}.',
        loc,
      );
    }
    if (viable.length == 1) return viable.first;
    _Fn? best;
    var bestScore = -1 << 30;
    for (final f in viable) {
      var sc = 0;
      for (var k = 0; k < args.length; k++) {
        final a = args[k];
        sc += a == null ? 1 : _score(a, f.params[k].type);
      }
      if (sc > bestScore) {
        bestScore = sc;
        best = f;
      }
    }
    return best!;
  }

  /// The value passed for a parameter of type [p]: an address for a
  /// reference, a copy for a struct.
  Ev _argFor(Val v, CType p, SourceLoc loc) {
    if (p is RefType) {
      final target = p.target;
      final lv = v.lv;
      if (lv != null &&
          _valueType(v).name == target.name &&
          v.type is! ArrayType) {
        return lv.addr;
      }
      final conv = convert(v, target, loc);
      return (s) => Ptr([conv(s)], 0);
    }
    return convert(v, p, loc);
  }

  Val _callUser(
    List<_Fn> cands,
    List<Expr> argExprs,
    Ev? thisEv,
    String name,
    SourceLoc loc,
  ) {
    final args = [for (final x in argExprs) x is InitList ? null : _expr(x)];
    final f = _pick(cands, args, name, loc);
    if (f.decl.body == null) {
      throw SketchError(
        SketchErrorKind.unknownName,
        'The function ${f.decl.displayName} is declared but never given a body.',
        loc,
      );
    }
    if (f.hasThis && thisEv == null) {
      _typeErr('${f.decl.displayName} needs an object to call it on.', loc);
    }
    final evs = <Ev>[];
    for (var k = 0; k < f.params.length; k++) {
      final p = f.params[k];
      if (k < argExprs.length) {
        final a = args[k];
        evs.add(
          a == null
              ? _initValue(
                  p.type is RefType ? (p.type as RefType).target : p.type,
                  argExprs[k],
                  loc,
                )
              : _argFor(a, p.type, a.loc),
        );
      } else {
        evs.add(_argFor(_expr(p.defaultValue!), p.type, loc));
      }
    }
    return _emitCall(
      f.fn,
      evs,
      f.hasThis || f.decl.isConstructor ? thisEv : null,
      loc,
    );
  }

  Val _emitCall(CompiledFunction fn, List<Ev> evs, Ev? thisEv, SourceLoc loc) {
    final off = thisEv != null ? 1 : 0;
    final temp = fn.ret is VoidType ? -1 : b.temp();
    final next = b.pc + 1;
    final n = evs.length;
    b.emit((s) {
      final callee = Slots.filled(fn.frameSize, null);
      if (thisEv != null) callee[0] = thisEv(s);
      for (var k = 0; k < n; k++) {
        callee[off + k] = evs[k](s);
      }
      m.current!.pc = next;
      m.push(fn, callee, temp);
      return -1;
    }, loc);
    return Val(
      fn.ret,
      temp >= 0 ? (s) => s[temp] : (s) => null,
      loc,
      isTemp: true,
    );
  }

  Val _callIndirect(Val fv, List<Expr> argExprs, SourceLoc loc) {
    if (fv.funcs != null) {
      return _callUser(
        fv.funcs!,
        argExprs,
        null,
        fv.funcs!.first.decl.name,
        loc,
      );
    }
    var ty = _valueType(fv);
    if (ty is PointerType) ty = ty.target;
    if (ty is! FuncType) {
      _typeErr(
        'This is a ${fv.type.name}, not a function, so it cannot be called.',
        loc,
      );
    }
    if (argExprs.length != ty.params.length) {
      _typeErr(
        'This function takes ${ty.params.length} arguments, but ${argExprs.length} were given.',
        loc,
      );
    }
    final evs = [
      for (var k = 0; k < argExprs.length; k++)
        _argFor(_expr(argExprs[k]), ty.params[k], loc),
    ];
    final fe = fv.get;
    final ret = ty.ret;
    final temp = ret is VoidType ? -1 : b.temp();
    final next = b.pc + 1;
    b.emit((s) {
      final ref = fe(s);
      if (ref == null) {
        throw RuntimeFault('This calls a function pointer that is NULL.', loc);
      }
      final fn = (ref as FuncRef).fn;
      final callee = Slots.filled(fn.frameSize, null);
      for (var k = 0; k < evs.length; k++) {
        callee[k] = evs[k](s);
      }
      m.current!.pc = next;
      m.push(fn, callee, temp);
      return -1;
    }, loc);
    return Val(
      ret,
      temp >= 0 ? (s) => s[temp] : (s) => null,
      loc,
      isTemp: true,
    );
  }

  Val _callNative(
    NativeFn nf,
    String name,
    List<Expr> argExprs,
    SourceLoc loc, {
    Val? self,
  }) {
    final args = <Val>[];
    for (final x in argExprs) {
      if (x is InitList) {
        _typeErr('$name does not take a list in braces.', x.loc);
      }
      args.add(_expr(x));
    }
    return _bindNative(nf, name, args, loc, self: self);
  }

  Val _bindNative(
    NativeFn nf,
    String name,
    List<Val> args,
    SourceLoc loc, {
    Val? self,
  }) {
    final bound = nf.bind(CallCtx(this, name, args, loc, self: self));
    if (nf.pure && args.every((a) => a.constValue is num)) {
      final v = bound.ev(Compiler._empty);
      return Val(bound.type, (_) => v, loc, constValue: v);
    }
    if (!nf.waits) return Val(bound.type, bound.ev, loc);
    final temp = bound.type is VoidType ? -1 : b.temp();
    final next = b.pc + 1;
    final ev = bound.ev;
    b.emit((s) => m.afterCall(s, temp, ev(s), next), loc);
    return Val(
      bound.type,
      temp >= 0 ? (s) => s[temp] : (s) => null,
      loc,
      isTemp: true,
    );
  }

  // ------------------------------------------------------- index and member

  Val _index(Index e) {
    final loc = e.loc;
    final base = _expr(e.base);
    final bt = base.type;
    if (bt is NativeType && (bt.cls as NativeClass).indexer != null) {
      final cls = bt.cls as NativeClass;
      final lv = cls.indexer!(
        CallCtx(this, '${cls.name}[]', [_expr(e.index)], loc, self: base),
      );
      return Val(cls.indexType!, lv.get, loc, lv: lv);
    }
    final iv = _expr(e.index);
    if (_valueType(iv) is! IntType) {
      _typeErr('An array index must be a whole number.', e.index.loc);
    }
    final idx = convert(iv, t.long, loc);
    if (bt is StringType) {
      final g = base.get;
      final ch = t.char;
      Object? read(Slots s) {
        final str = g(s) as String;
        final i = idx(s) as int;
        return i >= 0 && i < str.length ? ch.wrap(str.codeUnitAt(i)) : 0;
      }

      final blv = base.lv;
      return Val(
        ch,
        read,
        loc,
        lv: blv == null
            ? null
            : LValue(
                read,
                (s, v) {
                  final str = blv.get(s) as String;
                  final i = idx(s) as int;
                  if (i >= 0 && i < str.length) {
                    blv.set(
                      s,
                      str.replaceRange(
                        i,
                        i + 1,
                        String.fromCharCode((v as int) & 0xFF),
                      ),
                    );
                  }
                },
                (s) => throw RuntimeFault(
                  'A pointer to a character inside a String is not supported.',
                  loc,
                ),
              ),
      );
    }
    final name = e.base is Ident ? '"${(e.base as Ident).name}"' : 'the array';
    if (bt is ArrayType) {
      final g = base.get;
      Never out(int i, int n) => throw RuntimeFault(
        'Array index $i is out of bounds: $name has $n element${n == 1 ? '' : 's'}, numbered 0 to ${n - 1}.',
        loc,
      );
      return Val(
        bt.elem,
        (s) {
          final a = g(s) as List<Object?>;
          final i = idx(s) as int;
          if (i < 0 || i >= a.length) out(i, a.length);
          return a[i];
        },
        loc,
        lv: LValue(
          (s) {
            final a = g(s) as List<Object?>;
            final i = idx(s) as int;
            if (i < 0 || i >= a.length) out(i, a.length);
            return a[i];
          },
          (s, v) {
            final a = g(s) as List<Object?>;
            final i = idx(s) as int;
            if (i < 0 || i >= a.length) out(i, a.length);
            a[i] = v;
          },
          (s) {
            final a = g(s) as List<Object?>;
            final i = idx(s) as int;
            if (i < 0 || i > a.length) out(i, a.length);
            return Ptr(a, i);
          },
        ),
      );
    }
    if (bt is PointerType) {
      if (bt.target is VoidType) {
        _typeErr('A void pointer must be cast before indexing it.', loc);
      }
      final p = base.get;
      Ptr at(Slots s) => _deref(p(s), loc).plus(idx(s) as int);
      return Val(
        bt.target,
        (s) => at(s).read(loc),
        loc,
        lv: LValue((s) => at(s).read(loc), (s, v) => at(s).write(v, loc), at),
      );
    }
    _typeErr(
      '[ ] needs an array, a pointer or a String, but this is a ${bt.name}.',
      loc,
    );
  }

  Val _member(Member e) {
    var obj = _expr(e.base);
    if (e.arrow) obj = _derefVal(obj, e.loc);
    final ty = obj.type;
    if (ty is StructType) {
      final f = ty.field(e.name);
      if (f != null) return _fieldVal(obj.get, f, e.loc);
      final g = _globals['${ty.name}::${e.name}'];
      if (g != null) return _localVal(g, e.loc);
      if (ty.methods.containsKey(e.name)) {
        _typeErr(
          '${e.name} is a method of ${ty.name}, so it needs ( ) to be called.',
          e.loc,
        );
      }
      throw SketchError(
        SketchErrorKind.unknownName,
        '${ty.name} has no member called ${e.name}.',
        e.loc,
      );
    }
    if (ty is NativeType) {
      final nf = (ty.cls as NativeClass).fields[e.name];
      if (nf != null) {
        final g = obj.get;
        return _fieldVal(
          (s) => (g(s) as NativeObject).slots,
          Field(e.name, nf.type(t), nf.slot),
          e.loc,
        );
      }
    }
    if (ty is NativeType || ty is StringType) {
      _typeErr(
        '${e.name} is a method, so it needs ( ) to be called, such as .${e.name}().',
        e.loc,
      );
    }
    _typeErr(
      '.${e.name} needs a struct or an object, but this is a ${ty.name}.',
      e.loc,
    );
  }

  // ----------------------------------------------------------- construction

  Val _construct(CType ty, List<Expr> args, SourceLoc loc) {
    if (ty is StructType) return _constructTemp(ty, args, loc);
    if (ty is StringType) {
      return _callNative(stringConstructorOf(this), 'String', args, loc);
    }
    if (ty is NativeType) {
      final cls = ty.cls as NativeClass;
      return _callNative(NativeFn(cls.construct), cls.name, args, loc);
    }
    _typeErr('${ty.name} cannot be built with ( ).', loc);
  }

  Val _constructTemp(StructType st, List<Expr> args, SourceLoc loc) {
    final temp = b.temp();
    final mk = _defaultMaker(st, loc);
    final next = b.pc + 1;
    b.emit((s) {
      s[temp] = mk();
      return next;
    }, loc);
    _runCtor(st, (s) => s[temp], args, loc);
    return Val(st, (s) => s[temp], loc, isTemp: true);
  }

  /// Emits the constructor call for an object already made with default
  /// values.
  void _runCtor(StructType st, Ev thisEv, List<Expr> args, SourceLoc loc) {
    final ctors = [for (final d in st.constructors) _methodFns[d]!];
    if (ctors.isEmpty) {
      if (args.isEmpty) {
        final mi = _memberInitFn(st);
        if (mi != null) _emitCall(mi, const [], thisEv, loc);
        return;
      }
      if (args.length == 1) {
        final v = _expr(args.first);
        if (_valueType(v) == st) {
          final cp = _copier(st)!;
          final g = v.get;
          _emitEval((s) {
            final src = cp(g(s)) as List<Object?>;
            final dst = thisEv(s) as List<Object?>;
            for (var k = 0; k < src.length; k++) {
              dst[k] = src[k];
            }
          }, loc);
          return;
        }
        _aggregateInto(st, thisEv, args, loc, first: v);
        return;
      }
      _aggregateInto(st, thisEv, args, loc);
      return;
    }
    _callUser(ctors, args, thisEv, st.name, loc);
  }

  void _aggregateInto(
    StructType st,
    Ev thisEv,
    List<Expr> items,
    SourceLoc loc, {
    Val? first,
  }) {
    if (items.length > st.fields.length) {
      _typeErr(
        '${st.name} has ${st.fields.length} members, but ${items.length} values were given.',
        loc,
      );
    }
    for (var k = 0; k < items.length; k++) {
      final f = st.fields[k];
      final v = k == 0 && first != null
          ? convert(first, f.type, loc)
          : _initValue(f.type, items[k], loc);
      final idx = f.index;
      _emitEval((s) => (thisEv(s) as List<Object?>)[idx] = v(s), loc);
    }
  }

  bool _needsCtor(CType ty) {
    if (ty is StructType) {
      return ty.constructors.isNotEmpty || _memberInitFn(ty) != null;
    }
    if (ty is ArrayType) return _needsCtor(ty.elem);
    return false;
  }

  CompiledFunction? _memberInitFn(StructType st) {
    if (_memberInit.containsKey(st)) return _memberInit[st];
    final needs = st.fields.any((f) => f.init != null || _needsCtor(f.type));
    if (!needs) {
      _memberInit[st] = null;
      return null;
    }
    final fn = CompiledFunction('${st.name} members', t.void_, const []);
    _memberInit[st] = fn;
    final saved = b;
    b = _Builder(fn, st)..next = 1;
    _emitMemberInits(st, const {});
    _finish(fn, b);
    b = saved;
    return fn;
  }

  void _emitMemberInits(StructType st, Map<String, MemberInit> explicit) {
    for (final f in st.fields) {
      final target = _fieldVal((s) => s[0], f, SourceLoc.none).lv!;
      final mi = explicit[f.name];
      if (mi?.args case [final InitList list]) {
        // `x{4}` or `arr{1, 2}`: the braces initialize the member as they
        // would a variable of its type.
        _initFromExpr(f.type, target, list, list.loc);
      } else if (mi != null) {
        _initFromArgs(f.type, target, mi.args, mi.loc);
      } else if (f.init != null) {
        final init = f.init as Expr;
        _initFromExpr(f.type, target, init, init.loc);
      } else if (_needsCtor(f.type)) {
        _initDefault(f.type, target, SourceLoc.none);
      }
    }
  }

  void _constructorPrologue(FuncDecl d) {
    final st = d.owner!;
    final explicit = <String, MemberInit>{};
    for (final mi in d.inits) {
      if (st.field(mi.name) == null) {
        throw SketchError(
          SketchErrorKind.unknownName,
          '${st.name} has no member called ${mi.name}.',
          mi.loc,
        );
      }
      explicit[mi.name] = mi;
    }
    _emitMemberInits(st, explicit);
  }

  // -------------------------------------------------------- initialization

  void _store(LValue target, Ev v, SourceLoc loc) {
    final set = target.set;
    _emitEval((s) => set(s, v(s)), loc);
  }

  void _initInto(CType ty, LValue target, VarDecl d) {
    switch (d.initKind) {
      case InitKind.none:
        _initDefault(ty, target, d.loc);
      case InitKind.ctor:
        _initFromArgs(ty, target, d.args, d.loc);
      case InitKind.list || InitKind.expr:
        _initFromExpr(ty, target, d.init!, d.loc);
    }
  }

  void _initDefault(CType ty, LValue target, SourceLoc loc) {
    if (ty is StructType) {
      _store(target, _ev0(_defaultMaker(ty, loc)), loc);
      if (ty.constructors.isNotEmpty || _memberInitFn(ty) != null) {
        _runCtor(ty, target.get, const [], loc);
      }
      return;
    }
    if (ty is ArrayType && _needsCtor(ty.elem)) {
      final elem = ty.elem;
      if (elem is! StructType) {
        throw unsupported(
          'A multi-dimensional array of objects with constructors',
          loc,
        );
      }
      _store(target, _ev0(_defaultMaker(ty, loc)), loc);
      final n = ty.length!;
      final idx = b.temp();
      _emitEval((s) => s[idx] = 0, loc);
      final head = b.pc;
      final end = _Jump();
      b.emit((s) => (s[idx] as int) < n ? head + 1 : end.target, loc);
      final g = target.get;
      _runCtor(
        elem,
        (s) => (g(s) as List<Object?>)[s[idx] as int],
        const [],
        loc,
      );
      b.emit((s) {
        s[idx] = (s[idx] as int) + 1;
        return head;
      }, loc);
      end.target = b.pc;
      return;
    }
    if (ty is NativeType) {
      _initFromArgs(ty, target, const [], loc);
      return;
    }
    _store(target, _ev0(_defaultMaker(ty, loc)), loc);
  }

  Ev _ev0(Object? Function() mk) =>
      (_) => mk();

  void _initFromArgs(CType ty, LValue target, List<Expr> args, SourceLoc loc) {
    switch (ty) {
      case StructType():
        _store(target, _ev0(_defaultMaker(ty, loc)), loc);
        _runCtor(ty, target.get, args, loc);
      case NativeType() || StringType():
        final v = _construct(ty, args, loc);
        _store(target, v.get, loc);
      case ArrayType():
        if (args.isNotEmpty) {
          _typeErr('An array is set with a list in braces, not ( ).', loc);
        }
        _initDefault(ty, target, loc);
      default:
        if (args.isEmpty) {
          _store(target, _ev0(_defaultMaker(ty, loc)), loc);
        } else if (args.length == 1) {
          _store(target, convert(_expr(args.first), ty, loc), loc);
        } else {
          _typeErr(
            'A ${ty.name} takes one value, but ${args.length} were given.',
            loc,
          );
        }
    }
  }

  void _initFromExpr(CType ty, LValue target, Expr init, SourceLoc loc) {
    if (init is InitList) {
      if (ty is StructType && ty.constructors.isNotEmpty) {
        _store(target, _ev0(_defaultMaker(ty, loc)), loc);
        _runCtor(ty, target.get, init.items, loc);
        return;
      }
      if (ty is NativeType || ty is StringType) {
        _initFromArgs(ty, target, init.items, loc);
        return;
      }
      _store(target, _initValue(ty, init, loc), loc);
      if (ty is StructType && _memberInitFn(ty) != null && init.items.isEmpty) {
        _runCtor(ty, target.get, const [], loc);
      }
      return;
    }
    if (ty is StructType) {
      if (init is Construct && init.type == ty) {
        _store(target, _expr(init).get, loc);
        return;
      }
      final v = _expr(init);
      if (_valueType(v) == ty) {
        _store(target, convert(v, ty, loc), loc);
        return;
      }
      if (ty.constructors.isNotEmpty) {
        _store(target, _ev0(_defaultMaker(ty, loc)), loc);
        _callUser(
          [for (final d in ty.constructors) _methodFns[d]!],
          [init],
          target.get,
          ty.name,
          loc,
        );
        return;
      }
      _typeErr('A ${v.type.name} cannot be used as a ${ty.name}.', loc);
    }
    if (ty is NativeType && init is Construct) {
      _store(target, _expr(init).get, loc);
      return;
    }
    if (ty is ArrayType) {
      if (init is StrLit) {
        _store(target, _initValue(ty, init, loc), loc);
        return;
      }
      _typeErr(
        'An array is set with a list of values in braces, such as {1, 2, 3}.',
        loc,
      );
    }
    _store(target, convert(_expr(init), ty, loc), loc);
  }

  /// A fresh value of [ty] from an initializer.
  Ev _initValue(CType ty, Expr init, SourceLoc loc) {
    if (ty is ArrayType && init is StrLit) {
      final elem = ty.elem;
      if (elem is! IntType || elem.bits != 8) {
        _typeErr('Only a char array can be set from text.', loc);
      }
      final n = ty.length ?? init.bytes.length + 1;
      if (init.bytes.length > n) {
        _typeErr(
          'The text has ${init.bytes.length} characters but the array has room for $n.',
          loc,
        );
      }
      final bytes = [for (final c in init.bytes) elem.wrap(c)];
      return (_) {
        final out = List<Object?>.filled(n, 0);
        for (var k = 0; k < bytes.length; k++) {
          out[k] = bytes[k];
        }
        return out;
      };
    }
    if (init is InitList) {
      final items = init.items;
      if (ty is ArrayType) {
        if (items.length == 1 && items.first is StrLit && ty.elem is IntType) {
          return _initValue(ty, items.first, loc);
        }
        final n = ty.length ?? items.length;
        if (items.length > n) {
          _typeErr(
            'The array has $n elements but ${items.length} values were given.',
            loc,
          );
        }
        final evs = [for (final it in items) _initValue(ty.elem, it, it.loc)];
        final mk = _defaultMaker(ty.elem, loc);
        return (s) {
          final out = List<Object?>.filled(n, null);
          for (var k = 0; k < n; k++) {
            out[k] = k < evs.length ? evs[k](s) : mk();
          }
          return out;
        };
      }
      if (ty is StructType) {
        if (ty.constructors.isNotEmpty) {
          return _constructTemp(ty, items, loc).get;
        }
        if (items.length > ty.fields.length) {
          _typeErr(
            '${ty.name} has ${ty.fields.length} members, but ${items.length} values were given.',
            loc,
          );
        }
        final evs = [
          for (var k = 0; k < items.length; k++)
            _initValue(ty.fields[k].type, items[k], items[k].loc),
        ];
        final mk = _defaultMaker(ty, loc);
        return (s) {
          final out = mk() as List<Object?>;
          for (var k = 0; k < evs.length; k++) {
            out[k] = evs[k](s);
          }
          return out;
        };
      }
      if (items.isEmpty) return _ev0(_defaultMaker(ty, loc));
      if (items.length > 1) {
        _typeErr('A ${ty.name} takes one value in braces.', loc);
      }
      return _initValue(ty, items.first, loc);
    }
    if (ty is StructType && init is Construct) return _expr(init).get;
    return convert(_expr(init), ty, loc);
  }
}
