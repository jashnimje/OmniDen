/// Runs board sketches from their source, with no compiler, against a
/// small board hardware interface.
library;

export 'src/board.dart' show Board;
export 'src/errors.dart' show SketchError, SketchErrorKind, SourceLoc;
export 'src/hal.dart';
export 'src/libraries/gfx_font.dart' show gfxFont5x7;
export 'src/runtime.dart' show RunState, SketchTask;
export 'src/sketch.dart' show Sketch, SketchRun;
