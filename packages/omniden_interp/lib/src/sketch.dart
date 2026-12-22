import 'board.dart';
import 'compiler.dart';
import 'core_lib.dart';
import 'errors.dart';
import 'hal.dart';
import 'lexer.dart';
import 'libraries/registry.dart';
import 'natives.dart';
import 'parser.dart';
import 'preprocessor.dart';
import 'runtime.dart';
import 'types.dart';

/// A sketch checked for one board, ready to run on any number of HALs.
class Sketch {
  Sketch._(this.source, this.board, this.libraries);

  final String source;
  final Board board;

  /// The library models the sketch includes.
  final List<String> libraries;

  /// Preprocesses, parses and compiles [source] for [board]. Throws a
  /// [SketchError] with a plain message and position when the sketch
  /// cannot run.
  static Sketch compile(String source, {Board? board}) {
    board ??= Board.uno;
    final m = _build(source, board, _NullHal());
    return Sketch._(source, board, m.$2);
  }

  /// Starts the sketch against [hal]. Nothing runs until [SketchRun.runFor].
  ///
  /// [retained] is the RTC memory of the run before, from
  /// [SketchRun.retained]: after a deep sleep or a restart, the owner of
  /// the run starts a new one with it, and the `RTC_DATA_ATTR` variables
  /// take those values before setup() runs.
  SketchRun start(BoardHal hal, {Map<String, Object?>? retained}) {
    final m = _build(source, board, hal).$1;
    m.retainedIn = retained;
    return SketchRun._(m);
  }

  static (Machine, List<String>) _build(
    String source,
    Board board,
    BoardHal hal,
  ) {
    final types = Types(board);
    final libs = <Library>[coreLibrary(board)];
    final pre = Preprocessor(
      onInclude: (header, loc) {
        if (header == 'Arduino.h') return const {};
        final lib = libraryFor(header, board, loc);
        if (lib == null) return const {};
        if (!libs.contains(lib)) libs.add(lib);
        // A header that includes another, as Adafruit_SSD1306.h includes
        // Wire.h, brings that library in too.
        for (final dep in lib.uses) {
          if (!libs.contains(dep)) libs.add(dep);
        }
        return {for (final dep in lib.uses) ...dep.macros, ...lib.macros};
      },
    );
    pre.defineAll(libs.first.macros);
    final toks = pre.run(Lexer(source).lex());
    for (final t in toks) {
      if (t.kind == TokKind.bad) throw t.problem!;
    }
    final nativeTypes = <String, CType>{
      for (final lib in libs)
        for (final c in lib.classes) c.name: c.type,
      for (final lib in libs)
        for (final e in lib.types.entries) e.key: e.value(types),
    };
    final parser = Parser(toks, types, nativeTypes);
    final program = parser.parse();
    final m = Machine(board, types, hal);
    Compiler(program, parser, m, libs).compile();
    return (m, [for (final l in libs.skip(1)) l.name]);
  }
}

/// One running copy of a sketch.
class SketchRun {
  SketchRun._(this.machine);

  final Machine machine;

  RunState get state => machine.state;

  /// The runtime error that stopped the sketch, if any.
  SketchError? get error => machine.error;

  /// How many times `loop()` has started.
  int get loopCount => machine.loopCount;

  /// Interpreter steps run so far.
  int get steps => machine.ops;

  /// Runs for [time] of simulated time and returns. Even a sketch stuck in
  /// an endless loop gives control back, because every step costs
  /// simulated time.
  RunState runFor(Duration time) => machine.runFor(time.inMicroseconds);

  /// Runs for [us] microseconds of simulated time.
  RunState runForMicros(int us) => machine.runFor(us);

  void stop() => machine.stop();

  /// The values of the sketch's `RTC_DATA_ATTR` variables, copied: what a
  /// real ESP32 keeps through a deep sleep, for [Sketch.start].
  Map<String, Object?> get retained => machine.retained;

  /// The FreeRTOS tasks the sketch made, the main task first. Empty when it
  /// made none.
  List<SketchTask> get tasks => List.unmodifiable(machine.tasks);
}

/// A HAL that answers nothing, for compiling without running.
class _NullHal implements BoardHal {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
