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

/// One FreeRTOS task: its own call stack and its own wait. The main task
/// runs setup() and loop(), on core 1 as the ESP32 core does.
///
/// Tasks take turns on one interpreter: a task runs until it waits, or
/// until the FreeRTOS tick (1 ms) when another task can run, so a task that
/// never waits cannot starve the rest. Two busy tasks therefore each run at
/// about half speed, where two real cores would run both at full speed.
class SketchTask {
  SketchTask(
    this.name, {
    this.entry,
    this.param,
    this.priority = 1,
    this.core = 1,
  });

  final String name;

  /// The task function, or null for the main task.
  final CompiledFunction? entry;
  final Object? param;
  int priority;
  final int core;

  /// The stack size the sketch asked for, in bytes.
  int stackBytes = 8192;

  Frame? current;
  int depth = 0;
  WaitTask? wait;
  int waitSlot = -1;
  Frame? waitFrame;
  bool started = false;
  bool deleted = false;
  bool suspended = false;

  /// When the scheduler last picked it, for round robin.
  int lastRunUs = -1;

  /// The task's notification count, for ulTaskNotifyTake.
  int notified = 0;
}

/// A wait that never ends, for a deleted task.
class _Forever extends WaitTask {
  _Forever() {
    wakeAt = 1 << 62;
  }

  @override
  bool wake(Machine m) {
    wakeAt = 1 << 62;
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
  final List<(CompiledFunction, List<Object?>)> _queuedInterrupts = [];

  /// Called as simulated time moves, for library models whose events come
  /// from outside the sketch, such as a phone connecting over Bluetooth
  /// LE. They run sketch code through [interrupt].
  final List<void Function()> pollers = [];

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

  /// The global slots of `RTC_DATA_ATTR` variables, by name: what survives
  /// a deep sleep.
  final Map<String, int> rtcSlots = {};

  /// The RTC memory a restart carries in, applied before setup() runs.
  Map<String, Object?>? retainedIn;

  /// Called after simulated time moves, for library models that watch
  /// something with no interrupt of its own, such as a touch pad.
  final List<void Function()> timeHooks = [];

  /// The FreeRTOS tasks. Empty until the sketch creates one, so a sketch
  /// with no tasks runs exactly as before.
  final List<SketchTask> tasks = [];
  late SketchTask _active;
  int _sliceEnd = 0;

  /// The FreeRTOS tick, in microseconds.
  static const tickUs = 1000;

  /// The task running now. Before any task exists, the main task.
  SketchTask get activeTask {
    if (tasks.isEmpty) _mainTask();
    return _active;
  }

  SketchTask _mainTask() {
    if (tasks.isEmpty) {
      final main = SketchTask(
        'loopTask',
        core: board.isEsp32Family && board.cores == 1 ? 0 : 1,
      );
      main.started = true;
      tasks.add(main);
      _active = main;
    }
    return tasks.first;
  }

  /// Adds [t] to the tasks; it runs at the scheduler's next turn.
  void spawn(SketchTask t) {
    _mainTask();
    tasks.add(t);
  }

  /// Ends the running task's slice, so another task runs next.
  void yieldTask() => _sliceEnd = 0;

  /// The values of the RTC memory variables, copied, for the next run.
  Map<String, Object?> get retained => {
    for (final e in rtcSlots.entries) e.key: copyValue(globals[e.value]),
  };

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
    if (timeHooks.isNotEmpty && us > tickUs) {
      // A watcher such as a touch interrupt sees time pass a tick at a
      // time, as the chip's own sensor would.
      for (var left = us; left > 0;) {
        final step = left < tickUs ? left : tickUs;
        advance(step);
        left -= step;
      }
      return;
    }
    _advancing = true;
    try {
      hal.advance(us);
    } finally {
      _advancing = false;
    }
    if (!inInterrupt) {
      for (final p in pollers) {
        p();
      }
    }
    if (timeHooks.isNotEmpty) {
      for (final h in List.of(timeHooks)) {
        h();
      }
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
  void interrupt(CompiledFunction fn, {List<Object?> args = const []}) {
    if (state != RunState.running) return;
    if (!interruptsOn || inInterrupt) {
      if (_queuedInterrupts.length < 16) _queuedInterrupts.add((fn, args));
      return;
    }
    _runInterrupt(fn, args);
    while (interruptsOn && _queuedInterrupts.isNotEmpty) {
      final (f, a) = _queuedInterrupts.removeAt(0);
      _runInterrupt(f, a);
    }
  }

  void enableInterrupts() {
    interruptsOn = true;
    if (inInterrupt) return;
    while (_queuedInterrupts.isNotEmpty) {
      final (f, a) = _queuedInterrupts.removeAt(0);
      _runInterrupt(f, a);
    }
  }

  void _runInterrupt(CompiledFunction fn, [List<Object?> args = const []]) {
    final saved = current;
    final savedDepth = depth;
    inInterrupt = true;
    try {
      current = null;
      final slots = Slots.filled(fn.frameSize, null);
      for (var k = 0; k < args.length; k++) {
        slots[k] = args[k];
      }
      push(fn, slots, -1);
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
      if (tasks.length > 1) return _runTasks(end);
      while (state == RunState.running) {
        if (tasks.length > 1) return _runTasks(end);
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
        _applyRetained();
        push(setupFn, Slots.filled(setupFn.frameSize, null), -1);
      default:
        loopCount++;
        push(loopFn, Slots.filled(loopFn.frameSize, null), -1);
    }
  }

  void _applyRetained() {
    final r = retainedIn;
    if (r == null) return;
    for (final e in r.entries) {
      final slot = rtcSlots[e.key];
      if (slot != null) globals[slot] = copyValue(e.value);
    }
  }

  // ------------------------------------------------------------- tasks

  WaitTask? _waitOf(SketchTask t) => identical(t, _active) ? wait : t.wait;

  bool _runnable(SketchTask t, int now) {
    if (t.deleted || t.suspended) return false;
    final w = _waitOf(t);
    return w == null || w.wakeAt <= now;
  }

  /// The task to run now: the running one while its slice lasts, else on
  /// each core its highest-priority ready task, and of those the one that
  /// waited longest. Null when every task waits.
  SketchTask? _pick(int now) {
    if (now < _sliceEnd && _runnable(_active, now)) return _active;
    SketchTask? best;
    for (final core in const [0, 1]) {
      SketchTask? top;
      for (final t in tasks) {
        if (t.core != core || !_runnable(t, now)) continue;
        if (top == null ||
            t.priority > top.priority ||
            t.priority == top.priority && t.lastRunUs < top.lastRunUs) {
          top = t;
        }
      }
      if (top != null && (best == null || top.lastRunUs < best.lastRunUs)) {
        best = top;
      }
    }
    return best;
  }

  void _switchTo(SketchTask t, int now) {
    if (!identical(t, _active)) {
      _active
        ..current = current
        ..depth = depth
        ..wait = wait
        ..waitSlot = _waitSlot
        ..waitFrame = _waitFrame;
      current = t.current;
      depth = t.depth;
      wait = t.wait;
      _waitSlot = t.waitSlot;
      _waitFrame = t.waitFrame;
      _active = t;
    }
    t.lastRunUs = now;
    _sliceEnd = now + tickUs;
  }

  /// Deletes [t], or the running task when null. A deleted task never runs
  /// again; deleting the running one ends its turn.
  void deleteTask(SketchTask? t) {
    final target = t ?? activeTask;
    target.deleted = true;
    if (identical(target, _active)) {
      startWait(_Forever());
      _sliceEnd = 0;
    }
  }

  RunState _runTasks(int end) {
    while (state == RunState.running) {
      sync();
      final now = hal.micros;
      if (now >= end) return state;
      final next = _pick(now);
      if (next == null) {
        var wake = end;
        for (final t in tasks) {
          if (t.deleted || t.suspended) continue;
          final w = _waitOf(t);
          if (w != null && w.wakeAt < wake) wake = w.wakeAt;
        }
        advance(wake - now);
        if (hal.micros <= now) return state;
        continue;
      }
      if (!identical(next, _active) || now >= _sliceEnd) _switchTo(next, now);
      final w = wait;
      if (w != null) {
        if (!w.wake(this)) continue;
        wait = null;
        if (_waitSlot >= 0) _waitFrame!.slots[_waitSlot] = w.result;
        _waitSlot = -1;
        _waitFrame = null;
        continue;
      }
      if (current == null) {
        final t = _active;
        if (t.entry == null) {
          _nextPhase();
        } else if (!t.started) {
          t.started = true;
          final fn = t.entry!;
          final slots = Slots.filled(fn.frameSize, null);
          if (fn.params.isNotEmpty) slots[0] = t.param;
          push(fn, slots, -1);
        } else {
          throw RuntimeFault(
            'The task "${t.name}" returned from its function. On the ESP32 a task must loop forever or end itself with vTaskDelete(NULL).',
          );
        }
        continue;
      }
      _step(endUs: _sliceEnd < end ? _sliceEnd : end);
    }
    return state;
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

/// A deep copy of a variable's value: arrays and structs are lists.
Object? copyValue(Object? v) =>
    v is List<Object?> ? [for (final e in v) copyValue(e)] : v;
