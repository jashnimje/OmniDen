import 'errors.dart';
import 'types.dart';

/// Parsed sketch syntax. Types are already resolved by the parser.
sealed class Node {
  Node(this.loc);
  final SourceLoc loc;
}

// ---------------------------------------------------------------- expressions

sealed class Expr extends Node {
  Expr(super.loc);
}

class IntLit extends Expr {
  IntLit(super.loc, this.value, this.type);
  final int value;
  final IntType type;
}

class FloatLit extends Expr {
  FloatLit(super.loc, this.value, this.type);
  final double value;
  final FloatType type;
}

class StrLit extends Expr {
  StrLit(super.loc, this.bytes);
  final List<int> bytes;
}

class NullLit extends Expr {
  NullLit(super.loc);
}

class Ident extends Expr {
  Ident(super.loc, this.name);
  final String name;
}

/// `Scope::name`, such as an enum class value or a static member.
class Scoped extends Expr {
  Scoped(super.loc, this.scope, this.name);
  final String scope;
  final String name;
}

class This extends Expr {
  This(super.loc);
}

class Unary extends Expr {
  Unary(super.loc, this.op, this.operand);

  /// One of `-`, `+`, `!`, `~`, `*`, `&`, `++`, `--` (prefix forms).
  final String op;
  final Expr operand;
}

class Postfix extends Expr {
  Postfix(super.loc, this.op, this.operand);
  final String op;
  final Expr operand;
}

class Binary extends Expr {
  Binary(super.loc, this.op, this.left, this.right);
  final String op;
  final Expr left;
  final Expr right;
}

class Assign extends Expr {
  Assign(super.loc, this.op, this.target, this.value);

  /// `=` or a compound operator such as `+=`.
  final String op;
  final Expr target;
  final Expr value;
}

class Cond extends Expr {
  Cond(super.loc, this.cond, this.then, this.otherwise);
  final Expr cond;
  final Expr then;
  final Expr otherwise;
}

class Comma extends Expr {
  Comma(super.loc, this.left, this.right);
  final Expr left;
  final Expr right;
}

class Call extends Expr {
  Call(super.loc, this.callee, this.args);
  final Expr callee;
  final List<Expr> args;
}

class Index extends Expr {
  Index(super.loc, this.base, this.index);
  final Expr base;
  final Expr index;
}

class Member extends Expr {
  Member(super.loc, this.base, this.name, {required this.arrow});
  final Expr base;
  final String name;
  final bool arrow;
}

class Cast extends Expr {
  Cast(super.loc, this.type, this.operand);
  final CType type;
  final Expr operand;
}

/// `T(args)` or `T{args}` for a class, String or library type.
class Construct extends Expr {
  Construct(super.loc, this.type, this.args);
  final CType type;
  final List<Expr> args;
}

class SizeofType extends Expr {
  SizeofType(super.loc, this.type);
  final CType type;
}

class SizeofExpr extends Expr {
  SizeofExpr(super.loc, this.operand);
  final Expr operand;
}

/// A braced list, such as an initializer or `return {1, 2};`.
class InitList extends Expr {
  InitList(super.loc, this.items);
  final List<Expr> items;
}

// ----------------------------------------------------------------- statements

sealed class Stmt extends Node {
  Stmt(super.loc);
}

class Block extends Stmt {
  Block(super.loc, this.stmts);
  final List<Stmt> stmts;
}

class ExprStmt extends Stmt {
  ExprStmt(super.loc, this.expr);
  final Expr expr;
}

class DeclStmt extends Stmt {
  DeclStmt(super.loc, this.vars);
  final List<VarDecl> vars;
}

class EmptyStmt extends Stmt {
  EmptyStmt(super.loc);
}

class IfStmt extends Stmt {
  IfStmt(super.loc, this.cond, this.then, this.otherwise);
  final Expr cond;
  final Stmt then;
  final Stmt? otherwise;
}

class WhileStmt extends Stmt {
  WhileStmt(super.loc, this.cond, this.body);
  final Expr cond;
  final Stmt body;
}

class DoWhileStmt extends Stmt {
  DoWhileStmt(super.loc, this.body, this.cond);
  final Stmt body;
  final Expr cond;
}

class ForStmt extends Stmt {
  ForStmt(super.loc, this.init, this.cond, this.step, this.body);
  final Stmt? init;
  final Expr? cond;
  final Expr? step;
  final Stmt body;
}

class RangeForStmt extends Stmt {
  RangeForStmt(super.loc, this.variable, this.range, this.body);
  final VarDecl variable;
  final Expr range;
  final Stmt body;
}

class SwitchStmt extends Stmt {
  SwitchStmt(super.loc, this.value, this.body);
  final Expr value;
  final Stmt body;
}

class CaseStmt extends Stmt {
  CaseStmt(super.loc, this.value, this.body);

  /// Null for `default:`.
  final Expr? value;
  final Stmt body;
}

class BreakStmt extends Stmt {
  BreakStmt(super.loc);
}

class ContinueStmt extends Stmt {
  ContinueStmt(super.loc);
}

class ReturnStmt extends Stmt {
  ReturnStmt(super.loc, this.value);
  final Expr? value;
}

// --------------------------------------------------------------- declarations

enum InitKind { none, expr, list, ctor }

class VarDecl extends Node {
  VarDecl(
    super.loc,
    this.name,
    this.type, {
    this.initKind = InitKind.none,
    this.init,
    this.args = const [],
    this.isStatic = false,
    this.isConst = false,
    this.isExtern = false,
    this.isRtc = false,
  });

  final String name;
  CType type;
  final InitKind initKind;

  /// The `= value` or braced list.
  final Expr? init;

  /// The constructor arguments of `T name(args)`.
  final List<Expr> args;
  final bool isStatic;
  final bool isConst;
  final bool isExtern;

  /// Declared `RTC_DATA_ATTR`: kept across an ESP32 deep sleep.
  final bool isRtc;
}

class Param {
  Param(this.loc, this.name, this.type, [this.defaultValue]);
  final SourceLoc loc;
  final String? name;
  final CType type;
  final Expr? defaultValue;
}

class MemberInit {
  MemberInit(this.loc, this.name, this.args);
  final SourceLoc loc;
  final String name;
  final List<Expr> args;
}

class FuncDecl extends Node {
  FuncDecl(
    super.loc,
    this.name,
    this.ret,
    this.params, {
    this.body,
    this.owner,
    this.isConstructor = false,
    this.inits = const [],
    this.isStatic = false,
    this.variadic = false,
  });

  final String name;
  final CType ret;
  List<Param> params;
  Block? body;
  final StructType? owner;
  final bool isConstructor;
  List<MemberInit> inits;
  final bool isStatic;
  final bool variadic;

  /// Filled by the compiler.
  Object? compiled;

  String get displayName => owner == null ? name : '${owner!.name}::$name';
}

/// A whole parsed sketch, in source order.
class Program {
  Program(this.items);

  /// [VarDecl] and [FuncDecl] items.
  final List<Node> items;
}
