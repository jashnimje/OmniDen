/// Runs board sketches from their source, with no compiler, against a
/// small board hardware interface.
library;

export 'src/board.dart' show Board;
export 'src/errors.dart' show SketchError, SketchErrorKind, SourceLoc;
export 'src/hal.dart';
export 'src/libraries/gfx_font.dart' show gfxFont5x7;
export 'src/libraries/ir_link.dart'
    show IrDecode, IrEncode, IrFrame, IrProtocol, IrTiming;
export 'src/libraries/mfrc522.dart' show Rc522, Rc522Reg;
export 'src/libraries/rc_switch.dart'
    show RcDecoder, RcProtocol, RcReceived, rcProtocols, rcPulses;
export 'src/runtime.dart' show RunState, SketchTask;
export 'src/sketch.dart' show Sketch, SketchRun;
