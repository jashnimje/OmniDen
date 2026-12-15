/// Where a sketch problem is, as a 1-based line and column.
class SourceLoc {
  const SourceLoc(this.line, this.column);

  final int line;
  final int column;

  static const none = SourceLoc(0, 0);

  @override
  String toString() => 'line $line, column $column';
}

/// What kind of problem a [SketchError] reports.
enum SketchErrorKind {
  /// The sketch is not valid sketch code, for example a missing semicolon.
  syntax,

  /// A name the sketch uses does not exist, such as an unknown function.
  unknownName,

  /// Valid sketch code that the offline interpreter does not run. The same
  /// sketch runs exactly when it is compiled on the hub or the computer.
  unsupported,

  /// A type mismatch or a similar mistake the compiler would reject.
  type,

  /// `#error` in the sketch, usually a board the sketch does not cover.
  preprocessor,

  /// A fault while the sketch runs, such as division by zero.
  runtime,
}

/// A problem in a sketch, in plain words, with where it is.
class SketchError implements Exception {
  SketchError(this.kind, this.message, [this.loc = SourceLoc.none]);

  final SketchErrorKind kind;
  final String message;
  final SourceLoc loc;

  bool get isRuntime => kind == SketchErrorKind.runtime;

  /// The message with its position, the way the app shows it.
  String get describe => loc.line > 0
      ? 'Line ${loc.line}, column ${loc.column}: $message'
      : message;

  @override
  String toString() => describe;
}

/// The sentence every unsupported-feature message ends with.
const runsExactlyElsewhere =
    'The same sketch runs exactly when it is compiled on the hub or the computer.';

/// Builds the error for a feature the interpreter does not run.
SketchError unsupported(String what, SourceLoc loc) => SketchError(
  SketchErrorKind.unsupported,
  '$what is not supported by the offline interpreter. $runsExactlyElsewhere',
  loc,
);

/// Thrown inside running code. The engine adds the location of the
/// statement that was running when [loc] is not known.
class RuntimeFault implements Exception {
  RuntimeFault(this.message, [this.loc]);

  final String message;
  final SourceLoc? loc;

  @override
  String toString() => message;
}
