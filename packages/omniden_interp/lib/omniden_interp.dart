/// Runs board sketches from their source, with no compiler, against a
/// small board hardware interface.
library;

export 'src/board.dart' show Board;
export 'src/errors.dart' show SketchError, SketchErrorKind, SourceLoc;
export 'src/hal.dart';
export 'src/runtime.dart' show RunState;
export 'src/sketch.dart' show Sketch, SketchRun;
