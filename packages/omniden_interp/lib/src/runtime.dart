import 'board.dart';
import 'errors.dart';
import 'hal.dart';
import 'types.dart';

/// The storage of one function call: parameters, locals and temporaries.
typedef Slots = List<Object?>;

/// A compiled expression: reads slots, returns a value.
typedef Ev = Object? Function(Slots s);

/// A compiled step: runs, returns the index of the next step, or -1 when
/// the engine must look at the call stack again (a call, a return or a
/// wait).
typedef Op = int Function(Slots s);

/// A pointer: an element of some storage list. Plain variables, array
/// elements and struct members all live in lists, so one form covers them.
class Ptr {
  Ptr(this.base, this.index);

  final List<Object?> base;
  final int index;

  Object? read(SourceLoc? loc) {
    if (index < 0 || index >= base.length) throw RuntimeFault(_outside(), loc);
    return base[index];
  }

  void write(Object? v, SourceLoc? loc) {
    if (index < 0 || index >= base.length) throw RuntimeFault(_outside(), loc);
    base[index] = v;
  }

  String _outside() =>
      'A pointer reads or writes outside its array: element $index of an array of ${base.length}.';

  Ptr plus(int n) => Ptr(base, index + n);

  @override
  bool operator ==(Object other) =>
      other is Ptr && identical(other.base, base) && other.index == index;

  @override
  int get hashCode => identityHashCode(base) ^ index;
}

/// A function used as a value, such as an interrupt handler.
class FuncRef {
  FuncRef(this.fn);
  final CompiledFunction fn;

  @override
  bool operator ==(Object other) => other is FuncRef && identical(other.fn, fn);
  @override
  int get hashCode => identityHashCode(fn);
}

class CompiledFunction {
  CompiledFunction(this.name, this.ret, this.params);

  final String name;
  final CType ret;
  final List<CType> params;
  final List<Op> code = [];
  final List<SourceLoc> locs = [];
  int frameSize = 0;
  bool compiled = false;
}

class Frame {
  Frame(this.fn, this.slots, this.caller, this.retSlot);

  final CompiledFunction fn;
  final Slots slots;
  final Frame? caller;

  /// Where the caller wants the return value, or -1.
  final int retSlot;
  int pc = 0;
}

/// A wait that a library call started, such as `delay` or `Stepper.step`.
/// The engine sleeps until [wakeAt] and then calls [wake].
abstract class WaitTask {
  /// Simulated time to wake, in microseconds of HAL time.
  int wakeAt = 0;

  /// The call's return value once the wait is over.
  Object? result;

  /// Called at [wakeAt]. Returns true when the wait is over, or sets a new
  /// [wakeAt] and returns false.
  bool wake(Machine m);
}

class DelayTask extends WaitTask {
  DelayTask(int until) {
    wakeAt = until;
  }

  @override
  bool wake(Machine m) => true;
}

/// A wait that checks a condition every [stepUs] until it holds or the
/// time runs out.
class PollTask extends WaitTask {
  PollTask(this.m, this.stepUs, this.poll) {
    wakeAt = m.hal.micros + stepUs;
  }

  final Machine m;
  final int stepUs;

  /// Returns true when done.
  final bool Function(PollTask t) poll;

  @override
  bool wake(Machine m) {
    if (poll(this)) return true;
    wakeAt = m.hal.micros + stepUs;
    return false;
  }
}

enum RunState {
  /// The sketch can run more.
  running,

  /// The sketch ended, which happens only when a test stops it.
  finished,

  /// A runtime error stopped the sketch; see [Machine.error].
  failed,
}

/// The running state of a sketch and the engine that steps it.
class Machine {
  Machine(this.board, this.types, this.hal)
    : opNs = 1000000 ~/ board.maxOpsPerMs;

  final Board board;
  final Types types;
  final BoardHal hal;

  /// Global variables.
  final List<Object?> globals = [];

  /// Simulated nanoseconds each step costs, from the instruction cap.
  final int opNs;

  /// Steps run so far.
  int ops = 0;
  int _syncedOps = 0;
  int _remNs = 0;
  bool _advancing = false;

  Frame? current;
  int depth = 0;
  int get maxDepth => board.intBits == 16 ? 200 : 1000;

  WaitTask? wait;
  int _waitSlot = -1;
  Frame? _waitFrame;

  /// A user function a library call asked to run, such as an MQTT
  /// callback, with its arguments.
  CompiledFunction? pendingCall;
  List<Object?> pendingArgs = const [];

  bool interruptsOn = true;
  bool inInterrupt = false;
  final List<CompiledFunction> _queuedInterrupts = [];

  SketchError? error;
  RunState state = RunState.running;

  /// The functions run in order at start: global setup, `setup`, then
  /// `loop` forever.
  late CompiledFunction initFn;
  late CompiledFunction setupFn;
  late CompiledFunction loopFn;
  int _phase = 0;

  /// How many times `loop()` has started.
  int loopCount = 0;

  /// Per-machine state of the library models, by library.
  final Map<Object, Object> libraryState = {};

  // ----------------------------------------------------------------- time

  /// Moves HAL time forward by the time the steps run so far took.
  void sync() {
    if (_advancing) return;
    final d = ops - _syncedOps;
    if (d == 0) return;
    _syncedOps = ops;
    final ns = d * opNs + _remNs;
    final us = ns ~/ 1000;
    _remNs = ns - us * 1000;
    if (us > 0) advance(us);
  }

  void advance(int us) {
    if (us <= 0) return;
    if (_advancing) return;
    _advancing = true;
    try {
      hal.advance(us);
    } finally {
      _advancing = false;
    }
  }

  /// HAL time in microseconds, with the steps run so far counted.
  int get now {
    sync();
    return hal.micros;
  }

  int get micros32 => now & 0xFFFFFFFF;
  int get millis32 => (now ~/ 1000) & 0xFFFFFFFF;

  /// Starts a wait. Only calls the compiler marks as waiting may do this.
  void startWait(WaitTask t) {
    if (inInterrupt) {
      throw RuntimeFault(
        'An interrupt handler cannot wait: delay(), pulseIn() and similar calls never return inside one on a real board.',
      );
    }
    wait = t;
  }

  void delayMicros(int us) {
    if (us <= 0) return;
    startWait(DelayTask(now + us));
  }

  /// Asks the engine to run [fn] with [args] right after the current call.
  void callUser(CompiledFunction fn, List<Object?> args) {
    pendingCall = fn;
    pendingArgs = args;
  }

  // -------------------------------------------------------------- calling

  void push(CompiledFunction fn, Slots slots, int retSlot) {
    if (++depth > maxDepth) {
      throw RuntimeFault(
        'Too many function calls inside each other (more than $maxDepth). '
        'This is usually a function that calls itself without stopping.',
      );
    }
    current = Frame(fn, slots, current, retSlot);
  }

  void pop(Object? value) {
    final f = current!;
    depth--;
    current = f.caller;
    if (f.retSlot >= 0) f.caller!.slots[f.retSlot] = value;
  }

  /// Runs a hoisted call's aftermath: a wait or a requested user call.
  /// Returns the op result for the engine.
  int afterCall(Slots s, int temp, Object? result, int next) {
    if (wait != null) {
      _waitSlot = temp;
      _waitFrame = current;
      current!.pc = next;
      return -1;
    }
    if (temp >= 0) s[temp] = result;
    final fn = pendingCall;
    if (fn != null) {
      pendingCall = null;
      current!.pc = next;
      final slots = Slots.filled(fn.frameSize, null);
      for (var k = 0; k < pendingArgs.length; k++) {
        slots[k] = pendingArgs[k];
      }
      push(fn, slots, -1);
      return -1;
    }
    return next;
  }

  // ------------------------------------------------------------ interrupts

  /// Runs an interrupt handler now, the way the chip does, or queues it
  /// while interrupts are off.
  void interrupt(CompiledFunction fn) {
    if (state != RunState.running) return;
    if (!interruptsOn || inInterrupt) {
      if (_queuedInterrupts.length < 16) _queuedInterrupts.add(fn);
      return;
    }
    _runInterrupt(fn);
    while (interruptsOn && _queuedInterrupts.isNotEmpty) {
      _runInterrupt(_queuedInterrupts.removeAt(0));
    }
  }

  void enableInterrupts() {
    interruptsOn = true;
    if (inInterrupt) return;
    while (_queuedInterrupts.isNotEmpty) {
      _runInterrupt(_queuedInterrupts.removeAt(0));
    }
  }

  void _runInterrupt(CompiledFunction fn) {
    final saved = current;
    final savedDepth = depth;
    inInterrupt = true;
    try {
      current = null;
      push(fn, Slots.filled(fn.frameSize, null), -1);
      final limit = ops + board.maxOpsPerMs * 100;
      while (current != null) {
        _step(limit: limit);
        if (ops >= limit && current != null) {
          throw RuntimeFault(
            'An interrupt handler ran for more than 100 simulated milliseconds. '
            'Keep interrupt handlers short.',
          );
        }
      }
    } on RuntimeFault catch (e) {
      _fail(e, current);
    } on SketchError catch (e) {
      error ??= e;
      state = RunState.failed;
    } finally {
      current = saved;
      depth = savedDepth;
      inInterrupt = false;
    }
  }

  // ----------------------------------------------------------------- running

  /// Runs the sketch for [us] microseconds of simulated time and returns.
  /// The instruction cap makes even an endless loop give control back.
  RunState runFor(int us) {
    if (state != RunState.running) return state;
    try {
      sync();
      final end = hal.micros + us;
      while (state == RunState.running) {
        final w = wait;
        if (w != null) {
          final t = hal.micros;
          if (t < w.wakeAt) {
            final target = w.wakeAt < end ? w.wakeAt : end;
            advance(target - t);
            if (hal.micros < w.wakeAt) return state;
          }
          if (!w.wake(this)) continue;
          wait = null;
          if (_waitSlot >= 0) _waitFrame!.slots[_waitSlot] = w.result;
          _waitSlot = -1;
          _waitFrame = null;
          continue;
        }
        if (current == null) {
          _nextPhase();
          continue;
        }
        sync();
        if (hal.micros >= end) return state;
        _step(endUs: end);
        if (current != null && wait == null && hal.micros >= end) return state;
      }
    } on RuntimeFault catch (e) {
      _fail(e, current);
    } on SketchError catch (e) {
      error ??= e;
      state = RunState.failed;
    }
    return state;
  }

  void _nextPhase() {
    switch (_phase) {
      case 0:
        _phase = 1;
        push(initFn, Slots.filled(initFn.frameSize, null), -1);
      case 1:
        _phase = 2;
        push(setupFn, Slots.filled(setupFn.frameSize, null), -1);
      default:
        loopCount++;
        push(loopFn, Slots.filled(loopFn.frameSize, null), -1);
    }
  }

  void _fail(RuntimeFault e, Frame? f) {
    error ??= SketchError(
      SketchErrorKind.runtime,
      e.message,
      e.loc ?? _faultLoc ?? SourceLoc.none,
    );
    state = RunState.failed;
  }

  SourceLoc? _faultLoc;

  /// Runs steps until the call stack changes in a way the caller must see,
  /// a wait starts, the slice ends or [limit] steps have run.
  void _step({int endUs = -1, int limit = -1}) {
    var f = current!;
    var code = f.fn.code;
    var s = f.slots;
    var pc = f.pc;
    var budget = 256;
    try {
      while (true) {
        ops++;
        final next = code[pc](s);
        if (next >= 0) {
          pc = next;
          if (--budget == 0) {
            budget = 256;
            f.pc = pc;
            if (state != RunState.running) return;
            if (limit >= 0) {
              if (ops >= limit) return;
            } else {
              sync();
              if (endUs >= 0 && hal.micros >= endUs) return;
            }
          }
          continue;
        }
        final c = current;
        if (c == null || wait != null || state != RunState.running) return;
        f = c;
        code = f.fn.code;
        s = f.slots;
        pc = f.pc;
      }
    } on RuntimeFault catch (e) {
      _faultLoc = pc < f.fn.locs.length ? f.fn.locs[pc] : null;
      if (e.loc == null) {
        throw RuntimeFault(e.message, _faultLoc);
      }
      rethrow;
    } on RangeError {
      // A native that missed a bounds check must stop the sketch with a
      // message, never crash the run.
      _faultLoc = pc < f.fn.locs.length ? f.fn.locs[pc] : null;
      throw RuntimeFault(
        'This reads or writes outside an array or a text.',
        _faultLoc,
      );
    } on TypeError {
      _faultLoc = pc < f.fn.locs.length ? f.fn.locs[pc] : null;
      throw RuntimeFault(
        'A value of the wrong type reached this line.',
        _faultLoc,
      );
    }
  }

  /// Stops the sketch, for tests and the app's stop button.
  void stop() {
    if (state == RunState.running) state = RunState.finished;
  }
}

/// Reads the C string at [p]: bytes up to the first zero.
String readCString(Object? p, [SourceLoc? loc]) {
  if (p == null) throw RuntimeFault('A text pointer is NULL.', loc);
  if (p is String) return p;
  final ptr = p as Ptr;
  final sb = StringBuffer();
  final base = ptr.base;
  for (var i = ptr.index; i < base.length; i++) {
    final v = base[i];
    final c = (v is int ? v : 0) & 0xFF;
    if (c == 0) return sb.toString();
    sb.writeCharCode(c);
  }
  throw RuntimeFault(
    'This text has no ending zero inside its array, so it runs past the end.',
    loc,
  );
}

/// A fresh char array holding [text] and a closing zero.
List<Object?> cStringList(String text, IntType charType) {
  final out = List<Object?>.filled(text.length + 1, 0);
  for (var i = 0; i < text.length; i++) {
    out[i] = charType.wrap(text.codeUnitAt(i) & 0xFF);
  }
  return out;
}

/// Writes [text] and a closing zero into the array at [p].
void writeCString(Ptr p, String text, IntType charType, [SourceLoc? loc]) {
  if (p.index + text.length + 1 > p.base.length || p.index < 0) {
    throw RuntimeFault(
      'The text "${text.length > 20 ? '${text.substring(0, 20)}...' : text}" needs ${text.length + 1} '
      'characters with its ending zero, but the array has room for ${p.base.length - p.index}.',
      loc,
    );
  }
  for (var i = 0; i < text.length; i++) {
    p.base[p.index + i] = charType.wrap(text.codeUnitAt(i) & 0xFF);
  }
  p.base[p.index + text.length] = 0;
}
