import 'dart:math' as math;

import 'ast.dart';
import 'errors.dart';
import 'lexer.dart';
import 'types.dart';

const _typeKeywords = {
  'void', 'bool', 'char', 'short', 'int', 'long', 'signed', 'unsigned', //
  'float', 'double', 'auto', 'wchar_t', 'char16_t', 'char32_t',
};

const _qualifiers = {
  'const', 'volatile', 'static', 'extern', 'inline', 'constexpr', 'register', //
  'mutable',
  'typedef',
  'struct',
  'class',
  'enum',
  'union',
  'typename',
  'virtual', //
  'explicit', 'friend', 'thread_local', 'consteval', 'constinit',
  // RTC_DATA_ATTR on the ESP32 family: kept across a deep sleep.
  '__omni_rtc',
};

class _Spec {
  _Spec(this.type);
  CType type;
  bool isConst = false;
  bool isStatic = false;
  bool isExtern = false;
  bool isTypedef = false;
  bool isVirtual = false;
  bool isFriend = false;
  bool isRtc = false;
  SourceLoc loc = SourceLoc.none;
}

class _Declarator {
  _Declarator(
    this.name,
    this.loc,
    this.wrap,
    this.params, {
    this.owner,
    this.variadic = false,
  });
  final String? name;
  final SourceLoc loc;
  final CType Function(CType) wrap;

  /// The parameters when the outermost suffix is a function.
  final List<Param>? params;

  /// `Owner` in `Owner::name`.
  final String? owner;
  final bool variadic;
}

/// Parses preprocessed tokens into a [Program], resolving types as it goes.
class Parser {
  Parser(this.toks, this.types, this.nativeTypes);

  final List<Token> toks;
  final Types types;

  /// Library classes in scope, from the included headers.
  final Map<String, CType> nativeTypes;

  final Map<String, CType> _typedefs = {};
  final Map<String, StructType> _structs = {};
  final Map<String, EnumType> _enums = {};

  /// Integer constants known while parsing, for array sizes and enums.
  final Map<String, int> _consts = {};

  /// The types of global variables, for `sizeof(name)` in array sizes.
  final Map<String, CType> _globalTypes = {};
  final List<Node> _items = [];
  int _i = 0;

  /// The enum constants found, by name, for the compiler.
  final Map<String, (EnumType, int)> enumConstants = {};

  Map<String, StructType> get structs => _structs;

  Token get _t => toks[_i];
  Token _peek([int n = 1]) => toks[(_i + n).clamp(0, toks.length - 1)];

  Never _err(String msg, [SourceLoc? loc]) =>
      throw SketchError(SketchErrorKind.syntax, msg, loc ?? _t.loc);

  bool _is(String p) => _t.kind == TokKind.punct && _t.text == p;
  bool _isWord(String w) => _t.kind == TokKind.ident && _t.text == w;

  bool _eat(String p) {
    if (_is(p)) {
      _i++;
      return true;
    }
    return false;
  }

  bool _eatWord(String w) {
    if (_isWord(w)) {
      _i++;
      return true;
    }
    return false;
  }

  Token _expect(String p, [String? what]) {
    if (!_is(p)) {
      final found = _t.kind == TokKind.eof
          ? 'the end of the sketch'
          : '"${_t.text}"';
      _err('Expected "$p"${what == null ? '' : ' $what'} but found $found.');
    }
    return toks[_i++];
  }

  String _ident([String what = 'a name']) {
    if (_t.kind != TokKind.ident) {
      final found = _t.kind == TokKind.eof
          ? 'the end of the sketch'
          : '"${_t.text}"';
      _err('Expected $what but found $found.');
    }
    return toks[_i++].text;
  }

  // ---------------------------------------------------------------- program

  Program parse() {
    while (_t.kind != TokKind.eof) {
      _topLevel();
    }
    return Program(_items);
  }

  void _topLevel() {
    final loc = _t.loc;
    if (_eat(';')) return;
    if (_isWord('template')) throw unsupported('A template', loc);
    if (_isWord('namespace')) throw unsupported('A namespace', loc);
    if (_isWord('using')) {
      // `using namespace std;` changes nothing the interpreter needs.
      while (!_is(';')) {
        if (_t.kind == TokKind.eof) _err('Expected ";"');
        _i++;
      }
      _i++;
      return;
    }
    if (_isWord('extern') && _peek().kind == TokKind.stringLit) {
      // extern "C" { ... } or extern "C" decl
      _i += 2;
      if (_eat('{')) {
        while (!_eat('}')) {
          if (_t.kind == TokKind.eof) _err('Expected "}"');
          _topLevel();
        }
      }
      return;
    }
    // Out-of-class constructor or destructor: Name::Name(...) / Name::~Name()
    if (_t.kind == TokKind.ident &&
        _structs.containsKey(_t.text) &&
        _peek().isPunct('::')) {
      final owner = _structs[_t.text]!;
      if (_peek(2).isIdent(owner.name) && _peek(3).isPunct('(')) {
        _i += 3;
        _constructor(owner, loc);
        return;
      }
      if (_peek(2).isPunct('~')) {
        _i += 4;
        _parseParams();
        _skipFunctionBodyOrSemicolon();
        return;
      }
    }
    final spec = _declSpec();
    if (spec == null) {
      _err(
        'Expected a declaration, such as a variable or a function, but found "${_t.text}".',
      );
    }
    if (_eat(';')) return; // struct X {...};
    _declarators(spec, topLevel: true);
  }

  void _skipFunctionBodyOrSemicolon() {
    if (_eat(';')) return;
    if (_is('{')) {
      _block();
      return;
    }
    _err('Expected a function body.');
  }

  /// Declarators after a spec, at the top level, in a class, or as a local.
  List<VarDecl> _declarators(
    _Spec spec, {
    bool topLevel = false,
    StructType? inClass,
  }) {
    final vars = <VarDecl>[];
    while (true) {
      final d = _declarator(allowAbstract: false);
      final type = d.wrap(spec.type);
      if (spec.isTypedef) {
        _typedefs[d.name!] = type;
      } else if (type is FuncType && d.params != null) {
        final fn = _functionRest(
          d,
          type,
          spec,
          inClass: inClass,
          topLevel: topLevel,
        );
        if (fn) return vars;
      } else {
        if (type is VoidType) _err('A variable cannot have type void.', d.loc);
        final v = _varRest(d, type, spec);
        vars.add(v);
        if (topLevel && d.owner != null) {
          _items.add(v);
        } else if (topLevel) {
          _items.add(v);
          _globalTypes[v.name] = v.type;
        }
      }
      if (_eat(',')) continue;
      _expect(';', 'after the declaration');
      return vars;
    }
  }

  /// Parses what follows a function declarator. Returns true when it ended
  /// with a body, so no ';' follows.
  bool _functionRest(
    _Declarator d,
    FuncType type,
    _Spec spec, {
    StructType? inClass,
    bool topLevel = false,
  }) {
    // Trailing qualifiers: const, override, noexcept.
    while (_isWord('const') ||
        _isWord('override') ||
        _isWord('noexcept') ||
        _isWord('final')) {
      _i++;
    }
    if (_is('=') && (_peek().isIdent('default') || _peek().isIdent('delete'))) {
      _i += 2;
      _expect(';');
      return true;
    }
    if (_is('=') && _peek().kind == TokKind.intLit) {
      throw unsupported('A pure virtual method (= 0)', _t.loc);
    }
    if (spec.isVirtual && !_callbackClasses.contains(inClass)) {
      throw unsupported('A virtual method', d.loc);
    }
    if (spec.isFriend) throw unsupported('A friend declaration', d.loc);
    StructType? owner = inClass;
    if (d.owner != null) {
      owner = _structs[d.owner];
      if (owner == null) {
        throw SketchError(
          SketchErrorKind.unknownName,
          'There is no class called "${d.owner}".',
          d.loc,
        );
      }
    }
    final fn = FuncDecl(
      d.loc,
      d.name!,
      type.ret,
      d.params!,
      owner: owner,
      isStatic: spec.isStatic && owner != null,
      variadic: d.variadic,
    );
    if (_is('{')) {
      fn.body = _block();
      _register(fn, owner, topLevel || d.owner != null);
      return true;
    }
    _register(fn, owner, topLevel || d.owner != null);
    return false;
  }

  void _register(FuncDecl fn, StructType? owner, bool topLevel) {
    if (owner != null) {
      final list = owner.methods.putIfAbsent(fn.name, () => []);
      // A definition replaces its prototype.
      final idx = list.indexWhere((o) => _sameSignature(o as FuncDecl, fn));
      if (idx >= 0) {
        final old = list[idx] as FuncDecl;
        if (fn.body != null) {
          if (old.body != null) {
            throw SketchError(
              SketchErrorKind.type,
              'The method ${fn.displayName} is defined twice.',
              fn.loc,
            );
          }
          old.body = fn.body;
          old.params = mergeParams(old.params, fn.params);
        }
      } else {
        list.add(fn);
      }
      return;
    }
    _items.add(fn);
  }

  bool _sameSignature(FuncDecl a, FuncDecl b) {
    if (a.params.length != b.params.length) return false;
    for (var k = 0; k < a.params.length; k++) {
      if (a.params[k].type.name != b.params[k].type.name) return false;
    }
    return true;
  }

  VarDecl _varRest(_Declarator d, CType type, _Spec spec) {
    if (d.name == null) _err('Expected a variable name.', d.loc);
    var t = type;
    var kind = InitKind.none;
    Expr? init;
    var args = const <Expr>[];
    if (_eat('=')) {
      if (_is('{')) {
        kind = InitKind.list;
        init = _initList();
      } else {
        kind = InitKind.expr;
        init = _assignment();
      }
    } else if (_is('(')) {
      _i++;
      kind = InitKind.ctor;
      args = _args(')');
    } else if (_is('{')) {
      kind = InitKind.list;
      init = _initList();
    }
    if (t is ArrayType && t.length == null && init != null) {
      t = _withInferredLength(t, init);
    }
    final v = VarDecl(
      d.loc,
      d.owner != null ? '${d.owner}::${d.name}' : d.name!,
      t,
      initKind: kind,
      init: init,
      args: args,
      isStatic: spec.isStatic,
      isConst: spec.isConst || _isConstType(t),
      isExtern: spec.isExtern,
      isRtc: spec.isRtc,
    );
    if (v.isConst && t is IntType && init != null && d.owner == null) {
      final c = constInt(init);
      if (c != null) _consts[v.name] = t.wrap(c);
    }
    return v;
  }

  bool _isConstType(CType t) => false;

  ArrayType _withInferredLength(ArrayType t, Expr init) {
    if (init is InitList) return ArrayType(t.elem, init.items.length);
    if (init is StrLit) return ArrayType(t.elem, init.bytes.length + 1);
    return t;
  }

  // ------------------------------------------------------------- type specs

  bool _startsType(int at) {
    final t = toks[at.clamp(0, toks.length - 1)];
    if (t.kind != TokKind.ident) return false;
    final w = t.text;
    return _typeKeywords.contains(w) ||
        _qualifiers.contains(w) ||
        _typedefs.containsKey(w) ||
        _structs.containsKey(w) ||
        _enums.containsKey(w) ||
        nativeTypes.containsKey(w) ||
        types.named(w) != null;
  }

  bool _isTypeName(String w) =>
      _typeKeywords.contains(w) && w != 'auto' ||
      _typedefs.containsKey(w) ||
      _structs.containsKey(w) ||
      _enums.containsKey(w) ||
      nativeTypes.containsKey(w) ||
      types.named(w) != null;

  /// Parses declaration specifiers, or returns null when none start here.
  _Spec? _declSpec() {
    final start = _i;
    final loc = _t.loc;
    var isConst = false, isStatic = false, isExtern = false, isTypedef = false;
    var isVirtual = false, isFriend = false, isRtc = false;
    var unsignedSeen = false, signedSeen = false;
    var shortSeen = false, longs = 0;
    String? base;
    CType? named;
    while (_t.kind == TokKind.ident) {
      final w = _t.text;
      if (w == 'const' || w == 'constexpr') {
        isConst = true;
      } else if (w == 'static') {
        isStatic = true;
      } else if (w == 'extern') {
        isExtern = true;
      } else if (w == 'typedef') {
        isTypedef = true;
      } else if (w == 'virtual') {
        isVirtual = true;
      } else if (w == 'friend') {
        isFriend = true;
      } else if (w == '__omni_rtc') {
        isRtc = true;
      } else if (w == 'volatile' ||
          w == 'inline' ||
          w == 'register' ||
          w == 'mutable' ||
          w == 'explicit' ||
          w == 'typename' ||
          w == 'thread_local' ||
          w == 'consteval' ||
          w == 'constinit') {
        // No effect on how the interpreter runs the code.
      } else if (w == 'unsigned') {
        unsignedSeen = true;
      } else if (w == 'signed') {
        signedSeen = true;
      } else if (w == 'short') {
        shortSeen = true;
      } else if (w == 'long') {
        longs++;
      } else if (named == null && base == null && _typeKeywords.contains(w)) {
        base = w;
      } else if (named == null &&
          base == null &&
          (w == 'struct' || w == 'class')) {
        _i++;
        named = _structSpec(w == 'class', loc);
        continue;
      } else if (named == null && base == null && w == 'enum') {
        _i++;
        named = _enumSpec(loc);
        continue;
      } else if (w == 'union') {
        throw unsupported('A union', _t.loc);
      } else if (named == null &&
          base == null &&
          _peek().isPunct('::') &&
          _peek(2).kind == TokKind.ident &&
          nativeTypes.containsKey('$w::${_peek(2).text}')) {
        // A type a library class declares inside itself, such as
        // `MFRC522::MIFARE_Key`.
        named = nativeTypes['$w::${_peek(2).text}'];
        _i += 2;
      } else if (named == null &&
          base == null &&
          !unsignedSeen &&
          !signedSeen &&
          !shortSeen &&
          longs == 0 &&
          _isTypeName(w)) {
        // A name in a declaration like `Point p;` or `uint8_t x;`. A
        // constructor `Point(...)` inside its own class is handled by the
        // class parser before it gets here.
        if (_peek().isPunct('<')) {
          throw unsupported('A template type ($w<...>)', _t.loc);
        }
        named =
            _typedefs[w] ??
            _structs[w] ??
            _enums[w] ??
            nativeTypes[w] ??
            types.named(w);
      } else {
        break;
      }
      _i++;
    }
    if (_i == start) return null;
    CType type;
    if (named != null) {
      type = named;
    } else if (base == 'void') {
      type = types.void_;
    } else if (base == 'bool') {
      type = types.bool_;
    } else if (base == 'float') {
      type = types.float_;
    } else if (base == 'double') {
      type = longs > 0 ? types.double_ : types.double_;
    } else if (base == 'auto') {
      type = const AutoType();
    } else if (base == 'char') {
      type = unsignedSeen
          ? types.uchar
          : (signedSeen ? types.schar : types.char);
    } else if (base == 'wchar_t' || base == 'char16_t' || base == 'char32_t') {
      throw unsupported('Wide characters ($base)', loc);
    } else if (shortSeen) {
      type = unsignedSeen ? types.ushort : types.short;
    } else if (longs >= 2) {
      type = unsignedSeen ? types.ullong : types.llong;
    } else if (longs == 1) {
      type = unsignedSeen ? types.ulong : types.long;
    } else if (base == 'int' || unsignedSeen || signedSeen) {
      type = unsignedSeen ? types.uint : types.int_;
    } else if (isConst || isStatic || isExtern || isTypedef || isRtc) {
      // `const x = 5;` is not C++, but `static` alone before a type is.
      if (_t.kind == TokKind.ident && !_isTypeName(_t.text)) {
        _err('Expected a type before "${_t.text}".');
      }
      _i = start;
      return null;
    } else {
      _i = start;
      return null;
    }
    final s = _Spec(type)
      ..isConst = isConst
      ..isStatic = isStatic
      ..isExtern = isExtern
      ..isTypedef = isTypedef
      ..isVirtual = isVirtual
      ..isFriend = isFriend
      ..isRtc = isRtc
      ..loc = loc;
    return s;
  }

  CType _structSpec(bool isClass, SourceLoc loc) {
    String? name;
    if (_t.kind == TokKind.ident) name = _ident();
    if (!_is('{') && !_is(':')) {
      if (name == null) _err('Expected a struct name or "{".');
      return _structs.putIfAbsent(
        name,
        () => StructType(name!, isClass: isClass),
      );
    }
    String? base;
    if (_is(':')) {
      final at = _t.loc;
      _i++;
      while (_isWord('public') ||
          _isWord('private') ||
          _isWord('protected') ||
          _isWord('virtual')) {
        _i++;
      }
      base = _t.kind == TokKind.ident ? _ident() : null;
      if (base == null ||
          nativeTypes[base] is! NativeType ||
          !base.endsWith('Callbacks') ||
          _is(',')) {
        throw unsupported('Class inheritance', at);
      }
    }
    final st =
        (name != null ? _structs[name] : null) ??
        StructType(name ?? 'anonymous', isClass: isClass);
    if (base != null) _callbackClasses.add(st);
    if (st.complete) {
      _err('The ${isClass ? 'class' : 'struct'} $name is defined twice.', loc);
    }
    if (name != null) _structs[name] = st;
    _expect('{');
    while (!_eat('}')) {
      if (_t.kind == TokKind.eof) {
        _err(
          'This ${isClass ? 'class' : 'struct'} is missing its closing "}".',
          loc,
        );
      }
      _member(st);
    }
    st.complete = true;
    return st;
  }

  void _member(StructType st) {
    final loc = _t.loc;
    if (_eat(';')) return;
    if ((_isWord('public') || _isWord('private') || _isWord('protected')) &&
        _peek().isPunct(':')) {
      _i += 2;
      return;
    }
    if (_isWord('template')) throw unsupported('A template', loc);
    if (_isWord('operator') ||
        (_t.kind == TokKind.ident && _peek().isIdent('operator'))) {
      throw unsupported('Operator overloading', loc);
    }
    if (_is('~')) {
      // A destructor: the interpreter never frees objects, so it never runs.
      _i++;
      _ident();
      _expect('(');
      _args(')');
      _skipFunctionBodyOrSemicolon();
      return;
    }
    if (_isWord('explicit')) _i++;
    if (_isWord(st.name) && _peek().isPunct('(')) {
      _i++;
      _constructor(st, loc);
      return;
    }
    final spec = _declSpec();
    if (spec == null) {
      _err('Expected a member declaration but found "${_t.text}".');
    }
    if (_isWord('operator')) throw unsupported('Operator overloading', loc);
    if (_eat(';')) return;
    while (true) {
      final d = _declarator(allowAbstract: false);
      final type = d.wrap(spec.type);
      if (type is FuncType && d.params != null) {
        if (_functionRest(d, type, spec, inClass: st)) return;
      } else if (_is(':') && _peek().kind == TokKind.intLit) {
        throw unsupported('A bit-field', _t.loc);
      } else if (spec.isStatic) {
        // A static member is a global with a scoped name.
        final v = _varRest(d, type, spec);
        st.statics[v.name] = v;
        _items.add(
          VarDecl(
            v.loc,
            '${st.name}::${v.name}',
            v.type,
            initKind: v.initKind,
            init: v.init,
            args: v.args,
            isConst: v.isConst,
          ),
        );
      } else {
        Expr? init;
        if (_eat('=')) {
          init = _is('{') ? _initList() : _assignment();
        } else if (_is('{')) {
          init = _initList();
        }
        var ft = type;
        if (ft is ArrayType && ft.length == null && init != null) {
          ft = _withInferredLength(ft, init);
        }
        if (st.field(d.name!) != null) {
          _err('The member ${d.name} is declared twice in ${st.name}.', d.loc);
        }
        st.fields.add(Field(d.name!, ft, st.fields.length, init: init));
      }
      if (_eat(',')) continue;
      _expect(';', 'after the member');
      return;
    }
  }

  /// After `Name(` of a constructor, inside or outside its class.
  void _constructor(StructType st, SourceLoc loc) {
    _expect('(');
    final params = _parseParamsAfterParen();
    final inits = <MemberInit>[];
    if (_eat(':')) {
      while (true) {
        final iloc = _t.loc;
        final name = _ident('a member name');
        List<Expr> args;
        if (_eat('(')) {
          args = _args(')');
        } else if (_is('{')) {
          args = [_initList()];
        } else {
          _err('Expected "(" after $name in the initializer list.');
        }
        inits.add(MemberInit(iloc, name, args));
        if (!_eat(',')) break;
      }
    }
    final fn = FuncDecl(
      loc,
      st.name,
      types.void_,
      params,
      owner: st,
      isConstructor: true,
      inits: inits,
    );
    if (_is('{')) {
      fn.body = _block();
    } else {
      _expect(';');
    }
    final idx = st.constructors.indexWhere(
      (o) => _sameSignature(o as FuncDecl, fn),
    );
    if (idx >= 0) {
      final old = st.constructors[idx] as FuncDecl;
      if (fn.body != null) {
        old.body = fn.body;
        old.inits = fn.inits;
        old.params = mergeParams(old.params, fn.params);
      }
    } else {
      st.constructors.add(fn);
    }
  }

  CType _enumSpec(SourceLoc loc) {
    final scoped = _eatWord('class') || _eatWord('struct');
    String? name;
    if (_t.kind == TokKind.ident) name = _ident();
    var bits = types.int_.bits;
    if (_eat(':')) {
      final spec = _declSpec();
      if (spec == null || spec.type is! IntType) {
        _err('Expected an integer type for the enum.');
      }
      bits = (spec.type as IntType).bits;
    }
    if (!_is('{')) {
      if (name == null) _err('Expected an enum name.');
      final e = _enums[name];
      if (e == null) _err('There is no enum called $name.');
      return e;
    }
    final e = EnumType(name ?? 'enum', bits, scoped: scoped);
    if (name != null) _enums[name] = e;
    _expect('{');
    var next = 0;
    while (!_eat('}')) {
      final vloc = _t.loc;
      final vn = _ident('an enum value name');
      if (_eat('=')) {
        final ex = _conditional();
        final v = constInt(ex);
        if (v == null) {
          throw SketchError(
            SketchErrorKind.type,
            'The value of $vn must be a whole-number constant.',
            vloc,
          );
        }
        next = v;
      }
      e.values[vn] = next;
      if (!scoped) {
        enumConstants[vn] = (e, next);
        _consts[vn] = next;
      }
      if (name != null) {
        _consts['$name::$vn'] = next;
        enumConstants['$name::$vn'] = (e, next);
      }
      next++;
      if (!_eat(',')) {
        _expect('}');
        break;
      }
    }
    return e;
  }

  // ------------------------------------------------------------ declarators

  _Declarator _declarator({required bool allowAbstract}) {
    final loc = _t.loc;
    final ops = <String>[];
    while (_is('*') || _is('&') || _is('&&')) {
      ops.add(_t.text);
      _i++;
      while (_isWord('const') || _isWord('volatile')) {
        _i++;
      }
    }
    String? name;
    String? owner;
    _Declarator? inner;
    var nameLoc = _t.loc;
    if (_is('(') && (_peek().isPunct('*') || _peek().isPunct('&'))) {
      _i++;
      inner = _declarator(allowAbstract: allowAbstract);
      _expect(')');
      name = inner.name;
      nameLoc = inner.loc;
    } else if (_t.kind == TokKind.ident && !_isWord('const')) {
      nameLoc = _t.loc;
      name = _ident();
      if (_is('::') && _peek().kind == TokKind.ident) {
        _i++;
        owner = name;
        if (_isWord('operator')) {
          throw unsupported('Operator overloading', _t.loc);
        }
        name = _ident();
      }
    } else if (!allowAbstract) {
      final found = _t.kind == TokKind.eof
          ? 'the end of the sketch'
          : '"${_t.text}"';
      _err('Expected a name for the declaration but found $found.');
    }
    final suffixes = <Object>[]; // int? array length, or List<Param>
    List<Param>? params;
    var variadic = false;
    while (true) {
      if (_is('[')) {
        _i++;
        if (_eat(']')) {
          suffixes.add(_NoLen());
          continue;
        }
        final sizeExpr = _expression();
        _expect(']');
        final n = constInt(sizeExpr);
        if (n == null) {
          throw SketchError(
            SketchErrorKind.type,
            'An array size must be a whole-number constant, such as 10 or a const int.',
            sizeExpr.loc,
          );
        }
        if (n <= 0) {
          throw SketchError(
            SketchErrorKind.type,
            'An array must have at least one element.',
            sizeExpr.loc,
          );
        }
        suffixes.add(n);
      } else if (_is('(') &&
          (name != null || inner != null) &&
          (_peek().isPunct(')') ||
              _peek().isPunct('...') ||
              _startsType(_i + 1))) {
        _i++;
        final p = _parseParamsAfterParen();
        variadic = _lastVariadic;
        if (suffixes.isEmpty && inner == null) params = p;
        suffixes.add(p);
      } else {
        break;
      }
    }
    // A function pointer `void (*fp)(int)` keeps its params on the inner
    // declarator; a plain function has them here.
    CType wrap(CType t) {
      for (final op in ops) {
        t = op == '*' ? PointerType(t) : RefType(t);
      }
      for (final s in suffixes.reversed) {
        if (s is int) {
          t = ArrayType(t, s);
        } else if (s is _NoLen) {
          t = ArrayType(t, null);
        } else {
          t = FuncType(t, (s as List<Param>).map((p) => p.type).toList());
        }
      }
      if (inner != null) t = inner.wrap(t);
      return t;
    }

    return _Declarator(
      name,
      name == null ? loc : nameLoc,
      wrap,
      params,
      owner: owner,
      variadic: variadic,
    );
  }

  bool _lastVariadic = false;
  int _lambdas = 0;

  /// Sketch classes that derive from a library's callbacks class, such as
  /// `BLEServerCallbacks`: their methods are the library's virtual hooks.
  final Set<StructType> _callbackClasses = {};

  /// `new T(args)`: one object of a sketch class or a library class, never
  /// freed. An array `new T[n]` is not taken.
  Expr _new(SourceLoc loc) {
    _i++;
    final spec = _declSpec();
    if (spec == null || spec.type is! StructType && spec.type is! NativeType) {
      throw unsupported('new for anything but one object of a class', loc);
    }
    if (_is('[')) throw unsupported('An array made with new', loc);
    final args = _eat('(') ? _args(')') : <Expr>[];
    return Call(loc, Ident(loc, '__omni_new'), [
      Construct(loc, spec.type, args),
    ]);
  }

  /// A lambda that captures nothing, `[]() { ... }`, as library callbacks
  /// take them: it becomes a function of its own, and the expression names
  /// it. `[&]` and `[=]` are taken too, since the body can only reach
  /// globals either way; a lambda that names a local to capture is not.
  Expr _lambda(SourceLoc loc) {
    _expect('[');
    while (!_eat(']')) {
      if (!_is('&') && !_is('=')) {
        throw unsupported('A lambda that captures a local variable', loc);
      }
      _i++;
    }
    final params = _is('(') ? _parseParams() : <Param>[];
    if (_isWord('mutable')) _i++;
    CType ret = types.void_;
    if (_eat('->')) {
      final spec = _declSpec();
      if (spec == null) _err('Expected the lambda\'s return type after "->".');
      ret = spec.type;
      while (_eat('*')) {
        ret = PointerType(ret);
      }
    }
    if (!_is('{')) _err('Expected "{" to start the lambda\'s body.');
    final start = _i;
    final body = _block();
    if (ret is VoidType) {
      for (var k = start; k < _i - 1; k++) {
        if (toks[k].isIdent('return') && !toks[k + 1].isPunct(';')) {
          throw unsupported(
            'A lambda that returns a value without "-> type"',
            toks[k].loc,
          );
        }
      }
    }
    final name = 'lambda on line ${loc.line}#${_lambdas++}';
    _items.add(FuncDecl(loc, name, ret, params, body: body));
    return Ident(loc, name);
  }

  List<Param> _parseParams() {
    _expect('(');
    return _parseParamsAfterParen();
  }

  List<Param> _parseParamsAfterParen() {
    final params = <Param>[];
    _lastVariadic = false;
    if (_eat(')')) return params;
    if (_isWord('void') && _peek().isPunct(')')) {
      _i += 2;
      return params;
    }
    while (true) {
      final loc = _t.loc;
      if (_eat('...')) {
        _lastVariadic = true;
        _expect(')');
        return params;
      }
      final spec = _declSpec();
      if (spec == null) {
        _err('Expected a parameter type but found "${_t.text}".');
      }
      final d = _declarator(allowAbstract: true);
      var t = d.wrap(spec.type);
      // Array parameters are pointers.
      if (t is ArrayType) t = PointerType(t.elem);
      if (t is FuncType) t = PointerType(t);
      Expr? def;
      if (_eat('=')) def = _assignment();
      params.add(Param(d.name == null ? loc : d.loc, d.name, t, def));
      if (_eat(')')) return params;
      _expect(',', 'between parameters');
    }
  }

  /// A type name in a cast or sizeof: specifiers plus an abstract
  /// declarator such as `*` or `[4]`.
  CType? _typeName() {
    final save = _i;
    final spec = _declSpec();
    if (spec == null) {
      _i = save;
      return null;
    }
    final d = _declarator(allowAbstract: true);
    if (d.name != null) {
      _i = save;
      return null;
    }
    return d.wrap(spec.type);
  }

  // -------------------------------------------------------------- statements

  Block _block() {
    final loc = _expect('{').loc;
    final stmts = <Stmt>[];
    while (!_eat('}')) {
      if (_t.kind == TokKind.eof) {
        _err('This block is missing its closing "}".', loc);
      }
      stmts.add(_statement());
    }
    return Block(loc, stmts);
  }

  bool _looksLikeDeclaration() {
    final t = _t;
    if (t.kind != TokKind.ident) return false;
    if (_qualifiers.contains(t.text) && t.text != 'typename') return true;
    if (!_isTypeName(t.text) && t.text != 'auto') return false;
    final n = _peek();
    // `T(x)` and `T{x}` are expressions: a cast or a temporary object,
    // except `T (*name)(...)`, a function pointer.
    if (n.isPunct('(')) return _peek(2).isPunct('*');
    if (n.isPunct('::') &&
        _peek(2).kind == TokKind.ident &&
        nativeTypes.containsKey('${t.text}::${_peek(2).text}')) {
      return true;
    }
    if (n.isPunct('{') || n.isPunct('::') || n.isPunct('.')) return false;
    return true;
  }

  Stmt _statement() {
    final loc = _t.loc;
    if (_is('{')) return _block();
    if (_eat(';')) return EmptyStmt(loc);
    if (_t.kind == TokKind.ident) {
      switch (_t.text) {
        case 'if':
          _i++;
          _expect('(');
          final c = _conditionExpr();
          _expect(')');
          final then = _statement();
          Stmt? other;
          if (_eatWord('else')) other = _statement();
          return IfStmt(loc, c, then, other);
        case 'while':
          _i++;
          _expect('(');
          final c = _conditionExpr();
          _expect(')');
          return WhileStmt(loc, c, _statement());
        case 'do':
          _i++;
          final body = _statement();
          if (!_eatWord('while')) {
            _err('Expected "while" after the body of do.');
          }
          _expect('(');
          final c = _expression();
          _expect(')');
          _expect(';');
          return DoWhileStmt(loc, body, c);
        case 'for':
          return _for(loc);
        case 'switch':
          _i++;
          _expect('(');
          final v = _expression();
          _expect(')');
          return SwitchStmt(loc, v, _statement());
        case 'case':
          _i++;
          final v = _conditional();
          _expect(':');
          return CaseStmt(loc, v, _caseBody());
        case 'default':
          if (_peek().isPunct(':')) {
            _i += 2;
            return CaseStmt(loc, null, _caseBody());
          }
        case 'break':
          _i++;
          _expect(';');
          return BreakStmt(loc);
        case 'continue':
          _i++;
          _expect(';');
          return ContinueStmt(loc);
        case 'return':
          _i++;
          if (_eat(';')) return ReturnStmt(loc, null);
          final v = _is('{') ? _initList() : _expression();
          _expect(';', 'after return');
          return ReturnStmt(loc, v);
        case 'goto':
          throw unsupported('goto', loc);
        case 'try' || 'throw':
          throw unsupported('Exceptions (try, catch and throw)', loc);
        case 'asm' || '__asm__':
          throw unsupported('Inline assembly', loc);
        case 'template':
          throw unsupported('A template', loc);
      }
      if (_peek().isPunct(':') && !_isTypeName(_t.text)) {
        throw unsupported('A label for goto', loc);
      }
    }
    if (_looksLikeDeclaration()) {
      final spec = _declSpec();
      if (spec != null) {
        if (_eat(';')) return EmptyStmt(loc);
        final vars = _declarators(spec);
        return DeclStmt(loc, vars);
      }
    }
    final e = _expression();
    _expect(';', 'at the end of the statement');
    return ExprStmt(loc, e);
  }

  /// A case body: the statement after the label. Following statements up
  /// to the next label stay in the enclosing block.
  Stmt _caseBody() {
    if (_is('}') ||
        _isWord('case') ||
        (_isWord('default') && _peek().isPunct(':'))) {
      return EmptyStmt(_t.loc);
    }
    return _statement();
  }

  Expr _conditionExpr() {
    if (_looksLikeDeclaration()) {
      throw unsupported(
        'A declaration inside an if or while condition',
        _t.loc,
      );
    }
    return _expression();
  }

  Stmt _for(SourceLoc loc) {
    _i++;
    _expect('(');
    Stmt? init;
    if (_eat(';')) {
      init = null;
    } else if (_looksLikeDeclaration()) {
      final spec = _declSpec()!;
      // Range for: for (T x : array)
      final save = _i;
      final d = _declarator(allowAbstract: false);
      if (_eat(':')) {
        final range = _expression();
        _expect(')');
        final body = _statement();
        return RangeForStmt(
          loc,
          VarDecl(d.loc, d.name!, d.wrap(spec.type)),
          range,
          body,
        );
      }
      _i = save;
      init = DeclStmt(loc, _declarators(spec));
    } else {
      final e = _expression();
      _expect(';');
      init = ExprStmt(loc, e);
    }
    final cond = _is(';') ? null : _expression();
    _expect(';');
    final step = _is(')') ? null : _expression();
    _expect(')');
    return ForStmt(loc, init, cond, step, _statement());
  }

  // -------------------------------------------------------------- expressions

  Expr _expression() {
    var e = _assignment();
    while (_is(',')) {
      final loc = _t.loc;
      _i++;
      e = Comma(loc, e, _assignment());
    }
    return e;
  }

  static const _assignOps = {
    '=',
    '+=',
    '-=',
    '*=',
    '/=',
    '%=',
    '<<=',
    '>>=',
    '&=',
    '|=',
    '^=',
  };

  Expr _assignment() {
    final left = _conditional();
    if (_t.kind == TokKind.punct && _assignOps.contains(_t.text)) {
      final op = _t.text;
      final loc = _t.loc;
      _i++;
      final right = _is('{') ? _initList() : _assignment();
      return Assign(loc, op, left, right);
    }
    return left;
  }

  Expr _conditional() {
    final c = _binary(0);
    if (_is('?')) {
      final loc = _t.loc;
      _i++;
      final a = _expression();
      _expect(':', 'in the ?: expression');
      final b = _assignment();
      return Cond(loc, c, a, b);
    }
    return c;
  }

  static const _levels = [
    ['||'],
    ['&&'],
    ['|'],
    ['^'],
    ['&'],
    ['==', '!='],
    ['<', '>', '<=', '>='],
    ['<<', '>>'],
    ['+', '-'],
    ['*', '/', '%'],
  ];

  Expr _binary(int level) {
    if (level >= _levels.length) return _unary();
    var e = _binary(level + 1);
    while (_t.kind == TokKind.punct && _levels[level].contains(_t.text)) {
      final op = _t.text;
      final loc = _t.loc;
      _i++;
      e = Binary(loc, op, e, _binary(level + 1));
    }
    return e;
  }

  Expr _unary() {
    final loc = _t.loc;
    if (_t.kind == TokKind.punct) {
      switch (_t.text) {
        case '-' || '+' || '!' || '~' || '*' || '&':
          final op = _t.text;
          _i++;
          return Unary(loc, op, _unary());
        case '++' || '--':
          final op = _t.text;
          _i++;
          return Unary(loc, op, _unary());
        case '(':
          if (_startsType(_i + 1)) {
            final save = _i;
            _i++;
            final t = _typeName();
            if (t != null && _eat(')')) {
              if (_is('{')) return Construct(loc, t, _initList().items);
              return Cast(loc, t, _unary());
            }
            _i = save;
          }
      }
    }
    if (_isWord('sizeof')) {
      _i++;
      if (_is('(') && _startsType(_i + 1)) {
        final save = _i;
        _i++;
        final t = _typeName();
        if (t != null && _eat(')')) return SizeofType(loc, t);
        _i = save;
      }
      return SizeofExpr(loc, _unary());
    }
    if (_isWord('new')) return _new(loc);
    if (_isWord('delete')) {
      // The interpreter never frees, so deleting only reads the pointer.
      _i++;
      if (_is('[') && _peek().isPunct(']')) _i += 2;
      return _unary();
    }
    if (_isWord('not')) {
      _i++;
      return Unary(loc, '!', _unary());
    }
    return _postfix(_primary());
  }

  Expr _postfix(Expr e) {
    while (true) {
      final loc = _t.loc;
      if (_eat('[')) {
        final idx = _expression();
        _expect(']');
        e = Index(loc, e, idx);
      } else if (_eat('(')) {
        e = Call(loc, e, _args(')'));
      } else if (_eat('.')) {
        e = Member(loc, e, _ident('a member name after "."'), arrow: false);
      } else if (_eat('->')) {
        e = Member(loc, e, _ident('a member name after "->"'), arrow: true);
      } else if (_is('++') || _is('--')) {
        final op = _t.text;
        _i++;
        e = Postfix(loc, op, e);
      } else {
        return e;
      }
    }
  }

  List<Expr> _args(String close) {
    final args = <Expr>[];
    if (_eat(close)) return args;
    while (true) {
      args.add(_is('{') ? _initList() : _assignment());
      if (_eat(close)) return args;
      _expect(',', 'between arguments');
    }
  }

  InitList _initList() {
    final loc = _expect('{').loc;
    final items = <Expr>[];
    while (!_eat('}')) {
      if (_is('.') && _peek().kind == TokKind.ident && _peek(2).isPunct('=')) {
        throw unsupported('A designated initializer (.name = value)', _t.loc);
      }
      items.add(_is('{') ? _initList() : _assignment());
      if (_eat('}')) break;
      _expect(',', 'between the values in braces');
    }
    return InitList(loc, items);
  }

  Expr _primary() {
    final t = _t;
    final loc = t.loc;
    switch (t.kind) {
      case TokKind.bad:
        throw t.problem!;
      case TokKind.intLit:
        _i++;
        return IntLit(
          loc,
          t.intValue,
          types.literal(
            t.intValue,
            unsignedSuffix: t.unsignedSuffix,
            longs: t.longCount,
            radix: t.radix,
          ),
        );
      case TokKind.floatLit:
        _i++;
        return FloatLit(
          loc,
          t.floatSuffix
              ? toF32(t.floatValue)
              : types.double_.round(t.floatValue),
          t.floatSuffix ? types.float_ : types.double_,
        );
      case TokKind.charLit:
        _i++;
        if (t.longCount > 1) {
          return IntLit(loc, types.int_.wrap(t.intValue), types.int_);
        }
        return IntLit(loc, types.char.wrap(t.intValue), types.char);
      case TokKind.stringLit:
        final bytes = <int>[];
        while (_t.kind == TokKind.stringLit) {
          bytes.addAll(_t.bytes);
          _i++;
        }
        return StrLit(loc, bytes);
      case TokKind.punct:
        if (_eat('(')) {
          final e = _expression();
          _expect(')');
          return e;
        }
        if (_is('[')) return _lambda(loc);
        if (_is('::')) {
          _i++;
          return _primary();
        }
        if (_is('{')) return _initList();
        _err('Expected a value but found "${t.text}".');
      case TokKind.eof:
        _err('The sketch ends in the middle of an expression.');
      case TokKind.ident:
        break;
    }
    final w = t.text;
    switch (w) {
      case 'true':
        _i++;
        return IntLit(loc, 1, types.bool_);
      case 'false':
        _i++;
        return IntLit(loc, 0, types.bool_);
      case 'nullptr' || 'NULL':
        _i++;
        return NullLit(loc);
      case 'this':
        _i++;
        return This(loc);
      case 'static_cast' ||
          'reinterpret_cast' ||
          'const_cast' ||
          'dynamic_cast':
        _i++;
        _expect('<');
        final ty = _typeName();
        if (ty == null) _err('Expected a type in $w<...>.');
        _expect('>');
        _expect('(');
        final e = _expression();
        _expect(')');
        return Cast(loc, ty, e);
      case 'operator':
        throw unsupported('Operator overloading', loc);
      case 'std':
        if (_peek().isPunct('::')) {
          throw unsupported('The C++ standard library (std::)', loc);
        }
    }
    if (_isTypeName(w) && !_peek().isPunct('::')) {
      // A functional cast or a temporary object: int(x), String(x), Point(1, 2)
      final ty = _typeName();
      if (ty != null) {
        if (_is('(')) {
          _i++;
          final args = _args(')');
          if (ty is StructType || ty is StringType || ty is NativeType) {
            return Construct(loc, ty, args);
          }
          // word(high, low) is a function as well as a type.
          if (w == 'word' && args.length == 2) {
            return Call(loc, Ident(loc, 'word'), args);
          }
          if (args.length != 1) {
            _err('A cast to ${ty.name} takes one value.', loc);
          }
          return Cast(loc, ty, args[0]);
        }
        if (_is('{')) {
          final list = _initList();
          if (ty is StructType || ty is StringType || ty is NativeType) {
            return Construct(loc, ty, list.items);
          }
          if (list.items.length != 1) {
            _err('A ${ty.name}{...} takes one value.', loc);
          }
          return Cast(loc, ty, list.items[0]);
        }
        _err('Expected "(" after the type ${ty.name}.', loc);
      }
    }
    _i++;
    if (_is('::') && _peek().kind == TokKind.ident) {
      _i++;
      final name = _ident();
      return Scoped(loc, w, name);
    }
    if (_is('<') &&
        _peek().kind == TokKind.ident &&
        _isTypeName(_peek().text) &&
        _peek(2).isPunct('>')) {
      throw unsupported('A template function call ($w<...>)', loc);
    }
    return Ident(loc, w);
  }

  // ------------------------------------------------------- constant values

  /// The value of an integer constant expression, or null.
  int? constInt(Expr e) {
    switch (e) {
      case IntLit(:final value):
        return value;
      case FloatLit():
        return null;
      case Ident(:final name):
        return _consts[name];
      case Scoped(:final scope, :final name):
        return _consts['$scope::$name'];
      case Unary(:final op, :final operand):
        final v = constInt(operand);
        if (v == null) return null;
        return switch (op) {
          '-' => -v,
          '+' => v,
          '~' => ~v,
          '!' => v == 0 ? 1 : 0,
          _ => null,
        };
      case Binary(:final op, :final left, :final right):
        final a = constInt(left);
        final b = constInt(right);
        if (a == null || b == null) return null;
        return switch (op) {
          '+' => a + b,
          '-' => a - b,
          '*' => a * b,
          '/' => b == 0 ? null : a ~/ b,
          '%' => b == 0 ? null : a.remainder(b),
          '<<' => a << b,
          '>>' => a >> b,
          '&' => a & b,
          '|' => a | b,
          '^' => a ^ b,
          '==' => a == b ? 1 : 0,
          '!=' => a != b ? 1 : 0,
          '<' => a < b ? 1 : 0,
          '>' => a > b ? 1 : 0,
          '<=' => a <= b ? 1 : 0,
          '>=' => a >= b ? 1 : 0,
          '&&' => (a != 0 && b != 0) ? 1 : 0,
          '||' => (a != 0 || b != 0) ? 1 : 0,
          _ => null,
        };
      case Cond(:final cond, :final then, :final otherwise):
        final c = constInt(cond);
        if (c == null) return null;
        return c != 0 ? constInt(then) : constInt(otherwise);
      case Cast(:final type, :final operand):
        final v = constInt(operand);
        if (v == null || type is! IntType) return null;
        return type.wrap(v);
      case SizeofType(:final type):
        return _sizeOf(type, e.loc);
      case SizeofExpr(:final operand):
        final t = _staticType(operand);
        return t == null ? null : _sizeOf(t, e.loc);
      // std::min, std::max and std::abs, which the cores other than the
      // AVR one use, are constexpr.
      case Call(callee: Ident(:final name), :final args)
          when name.startsWith('__omni_'):
        final v = [for (final a in args) constInt(a)];
        if (v.contains(null)) return null;
        return switch ((name, v.length)) {
          ('__omni_min', 2) => math.min(v[0]!, v[1]!),
          ('__omni_max', 2) => math.max(v[0]!, v[1]!),
          ('__omni_abs', 1) => v[0]!.abs(),
          _ => null,
        };
      default:
        return null;
    }
  }

  int _sizeOf(CType t, SourceLoc loc) {
    if (t is ArrayType && t.length == null) {
      throw SketchError(
        SketchErrorKind.type,
        'sizeof needs an array with a known length.',
        loc,
      );
    }
    return t.size(types.board);
  }

  /// The type of a simple expression in a constant, for sizeof.
  CType? _staticType(Expr e) {
    switch (e) {
      case Ident(:final name):
        return _globalTypes[name];
      case Index(:final base):
        final b = _staticType(base);
        if (b is ArrayType) return b.elem;
        if (b is PointerType) return b.target;
        return null;
      case StrLit(:final bytes):
        return ArrayType(types.char, bytes.length + 1);
      case Member(:final base, :final name, :final arrow):
        var b = _staticType(base);
        if (arrow && b is PointerType) b = b.target;
        if (b is StructType) return b.field(name)?.type;
        return null;
      default:
        return null;
    }
  }
}

class _NoLen {}

/// Parameters for a definition that had a prototype: names from the
/// definition, default values from whichever gave them.
List<Param> mergeParams(List<Param> proto, List<Param> def) => [
  for (var k = 0; k < def.length; k++)
    Param(
      def[k].loc,
      def[k].name ?? proto[k].name,
      def[k].type,
      def[k].defaultValue ?? proto[k].defaultValue,
    ),
];
