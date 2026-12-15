part of 'compiler.dart';

extension _Stmts on Compiler {
  void _stmt(Stmt st) {
    switch (st) {
      case Block(:final stmts):
        b.scopes.add({});
        for (final s in stmts) {
          _stmt(s);
        }
        b.scopes.removeLast();
      case ExprStmt(:final expr):
        final v = _expr(expr);
        if (!v.isTemp && v.constValue == null) _emitEval(v.get, st.loc);
      case DeclStmt(:final vars):
        for (final d in vars) {
          _local(d);
        }
      case EmptyStmt():
        return;
      case IfStmt():
        _if(st);
      case WhileStmt():
        _while(st);
      case DoWhileStmt():
        _doWhile(st);
      case ForStmt():
        _for(st);
      case RangeForStmt():
        _rangeFor(st);
      case SwitchStmt():
        _switch(st);
      case CaseStmt():
        _case(st);
      case BreakStmt():
        if (b.loops.isEmpty) {
          _typeErr('break can only be used inside a loop or a switch.', st.loc);
        }
        final j = b.loops.last.brk;
        b.emit((s) => j.target, st.loc);
      case ContinueStmt():
        final ctx = b.loops.lastWhere(
          (l) => l.cont != null,
          orElse: () => _LoopCtx(_Jump(), null),
        );
        if (ctx.cont == null) {
          _typeErr('continue can only be used inside a loop.', st.loc);
        }
        final j = ctx.cont!;
        b.emit((s) => j.target, st.loc);
      case ReturnStmt():
        _return(st);
    }
  }

  _Test _cond(Expr e) => _test(_expr(e));

  void _if(IfStmt st) {
    final cval = _expr(st.cond);
    final cv = cval.isTemp
        ? null
        : (cval.constValue is int ? cval.constValue as int : null);
    final c = _test(cval);
    final elseJ = _Jump();
    final next = b.pc + 1;
    if (cv == null) b.emit((s) => c(s) ? next : elseJ.target, st.loc);
    if (cv == 0) {
      // A constant false condition still compiles its branch, but skips it.
      b.emit((s) => elseJ.target, st.loc);
    }
    _stmt(st.then);
    if (st.otherwise != null) {
      final endJ = _Jump();
      b.emit((s) => endJ.target, st.loc);
      elseJ.target = b.pc;
      _stmt(st.otherwise!);
      endJ.target = b.pc;
    } else {
      elseJ.target = b.pc;
    }
  }

  void _while(WhileStmt st) {
    final head = b.pc;
    final end = _Jump();
    final cval = _expr(st.cond);
    final c = _test(cval);
    final always =
        !cval.isTemp && cval.constValue is int && cval.constValue != 0;
    if (!always) {
      final next = b.pc + 1;
      b.emit((s) => c(s) ? next : end.target, st.loc);
    }
    b.loops.add(_LoopCtx(end, _Jump()..target = head));
    _stmt(st.body);
    b.loops.removeLast();
    b.emit((s) => head, st.loc);
    end.target = b.pc;
  }

  void _doWhile(DoWhileStmt st) {
    final start = b.pc;
    final end = _Jump();
    final cont = _Jump();
    b.loops.add(_LoopCtx(end, cont));
    _stmt(st.body);
    b.loops.removeLast();
    cont.target = b.pc;
    final c = _cond(st.cond);
    final next = b.pc + 1;
    b.emit((s) => c(s) ? start : next, st.loc);
    end.target = b.pc;
  }

  void _for(ForStmt st) {
    b.scopes.add({});
    if (st.init != null) _stmt(st.init!);
    final head = b.pc;
    final end = _Jump();
    final cont = _Jump();
    if (st.cond != null) {
      final c = _cond(st.cond!);
      final next = b.pc + 1;
      b.emit((s) => c(s) ? next : end.target, st.loc);
    }
    b.loops.add(_LoopCtx(end, cont));
    _stmt(st.body);
    b.loops.removeLast();
    cont.target = b.pc;
    if (st.step != null) {
      final v = _expr(st.step!);
      if (!v.isTemp) {
        final g = v.get;
        b.emit((s) {
          g(s);
          return head;
        }, st.loc);
      } else {
        b.emit((s) => head, st.loc);
      }
    } else {
      b.emit((s) => head, st.loc);
    }
    end.target = b.pc;
    b.scopes.removeLast();
  }

  void _rangeFor(RangeForStmt st) {
    final range = _expr(st.range);
    final rt = range.type;
    if (rt is! ArrayType) {
      throw unsupported('A range for loop over a ${rt.name}', st.loc);
    }
    b.scopes.add({});
    final listSlot = b.temp();
    final idx = b.temp();
    final g = range.get;
    _emitEval((s) {
      s[listSlot] = g(s);
      s[idx] = 0;
    }, st.loc);
    final head = b.pc;
    final end = _Jump();
    final cont = _Jump();
    b.emit(
      (s) => (s[idx] as int) < (s[listSlot] as List).length
          ? head + 1
          : end.target,
      st.loc,
    );
    final d = st.variable;
    var vt = d.type;
    final isRef = vt is RefType;
    if (vt is RefType) vt = vt.target;
    if (vt is AutoType) vt = rt.elem;
    final slot = b.next++;
    b.scopes.last[d.name] = _Local(slot, vt, isRef: isRef);
    if (isRef) {
      _emitEval(
        (s) => s[slot] = Ptr(s[listSlot] as List<Object?>, s[idx] as int),
        st.loc,
      );
    } else {
      final elem = Val(
        rt.elem,
        (s) => (s[listSlot] as List<Object?>)[s[idx] as int],
        st.loc,
      );
      final conv = convert(elem, vt, st.loc);
      _emitEval((s) => s[slot] = conv(s), st.loc);
    }
    b.loops.add(_LoopCtx(end, cont));
    _stmt(st.body);
    b.loops.removeLast();
    cont.target = b.pc;
    b.emit((s) {
      s[idx] = (s[idx] as int) + 1;
      return head;
    }, st.loc);
    end.target = b.pc;
    b.scopes.removeLast();
  }

  void _switch(SwitchStmt st) {
    final v = _expr(st.value);
    final vt = _valueType(v);
    if (vt is! IntType) {
      _typeErr(
        'switch needs a whole number or a char, not a ${vt.name}.',
        st.loc,
      );
    }
    final pt = t.promote(vt);
    final conv = convert(v, pt, st.loc);
    final ctx = _SwitchCtx(pt);
    final table = ctx.table;
    final dflt = ctx.dflt;
    b.emit((s) => table[conv(s) as int] ?? dflt.target, st.loc);
    final end = _Jump();
    b.switches.add(ctx);
    b.loops.add(_LoopCtx(end, null));
    _stmt(st.body);
    b.loops.removeLast();
    b.switches.removeLast();
    end.target = b.pc;
    if (dflt.target < 0) dflt.target = b.pc;
  }

  void _case(CaseStmt st) {
    if (b.switches.isEmpty) {
      _typeErr('case can only be used inside a switch.', st.loc);
    }
    final ctx = b.switches.last;
    if (st.value == null) {
      if (ctx.dflt.target >= 0) {
        _typeErr('This switch has two default labels.', st.loc);
      }
      ctx.dflt.target = b.pc;
    } else {
      final v = _expr(st.value!);
      final c = v.constValue;
      if (c is! int) {
        _typeErr(
          'A case value must be a constant whole number or char.',
          st.loc,
        );
      }
      final key = ctx.type.wrap(c);
      if (ctx.table.containsKey(key)) {
        _typeErr('The case $key appears twice in this switch.', st.loc);
      }
      ctx.table[key] = b.pc;
    }
    _stmt(st.body);
  }

  void _return(ReturnStmt st) {
    final ret = b.fn.ret;
    if (st.value == null) {
      if (ret is! VoidType) {
        _typeErr('This function must return a ${ret.name}.', st.loc);
      }
      b.emit((s) {
        m.pop(null);
        return -1;
      }, st.loc);
      return;
    }
    if (ret is VoidType) {
      final v = _expr(st.value!);
      if (v.type is! VoidType) {
        _typeErr('A void function cannot return a value.', st.loc);
      }
      if (!v.isTemp) _emitEval(v.get, st.loc);
      b.emit((s) {
        m.pop(null);
        return -1;
      }, st.loc);
      return;
    }
    final Ev conv;
    if (st.value is InitList) {
      conv = _initValue(ret, st.value!, st.loc);
    } else {
      conv = convert(_expr(st.value!), ret, st.loc);
    }
    b.emit((s) {
      m.pop(conv(s));
      return -1;
    }, st.loc);
  }

  // ------------------------------------------------------------ declarations

  void _local(VarDecl d) {
    var ty = d.type;
    if (d.isStatic) {
      _staticLocal(d);
      return;
    }
    if (ty is AutoType) {
      if (d.init == null || d.init is InitList) {
        _typeErr('auto needs a value to take its type from.', d.loc);
      }
      final v = _expr(d.init!);
      ty = _valueType(v);
      final slot = b.next++;
      final conv = convert(v, ty, d.loc);
      _emitEval((s) => s[slot] = conv(s), d.loc);
      b.scopes.last[d.name] = _Local(
        slot,
        ty,
        constValue: d.isConst ? v.constValue : null,
      );
      return;
    }
    if (ty is RefType) {
      final target = ty.target;
      if (d.init == null) {
        _typeErr(
          'A reference must be set to a variable when it is declared.',
          d.loc,
        );
      }
      final v = _expr(d.init!);
      final slot = b.next++;
      _emitEval((s) => s[slot] = null, d.loc);
      final ev = _argFor(v, ty, d.loc);
      _emitEval((s) => s[slot] = ev(s), d.loc);
      b.scopes.last[d.name] = _Local(slot, target, isRef: true);
      return;
    }
    if (b.scopes.last.containsKey(d.name)) {
      _typeErr('${d.name} is declared twice in the same block.', d.loc);
    }
    final slot = b.next++;
    Object? cv;
    if (d.isConst &&
        d.initKind == InitKind.expr &&
        (ty is IntType || ty is FloatType)) {
      final save = b.pc;
      final v = _expr(d.init!);
      if (b.pc == save && v.constValue != null) {
        cv = _cv(_valueType(v), ty, d.loc)(v.constValue);
      }
    }
    final lv = LValue(
      (s) => s[slot],
      (s, v) => s[slot] = v,
      (s) => Ptr(s, slot),
      simple: true,
    );
    // The variable is in scope in its own initializer in C++, but using it
    // there reads garbage, so declaring it after is the same in practice.
    _initInto(ty, lv, d);
    b.scopes.last[d.name] = _Local(slot, ty, constValue: cv);
  }

  void _staticLocal(VarDecl d) {
    final ty = d.type;
    if (ty is AutoType || ty is RefType) {
      throw unsupported('A static auto or reference variable', d.loc);
    }
    final g = m.globals;
    g.add(ty is NativeType ? null : _defaultMaker(ty, d.loc)());
    final slot = g.length - 1;
    g.add(false);
    final flag = g.length - 1;
    final skip = _Jump();
    final next = b.pc + 1;
    b.emit((s) {
      if (g[flag] == true) return skip.target;
      g[flag] = true;
      return next;
    }, d.loc);
    _initInto(ty, _slotLv(g, slot), d);
    skip.target = b.pc;
    b.scopes.last[d.name] = _Local(slot, ty, global: true);
  }
}
