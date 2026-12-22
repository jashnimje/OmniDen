import '../board.dart';
import '../errors.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// FreeRTOS on the ESP32 family: tasks pinned to a core, delays, queues,
/// mutexes and semaphores, and task notifications. The core puts these in
/// every sketch, so they need no include.
///
/// The two cores are modelled as cooperative tasks on one interpreter (see
/// [SketchTask]): a task runs until it waits, and at the 1 ms tick another
/// ready task takes its turn. Two busy tasks each run at about half speed,
/// where two real cores would run both at full speed, and a task's
/// priority only counts against tasks on its own core.

const _pdTrue = 1;
const _pdFalse = 0;
const _maxDelay = 0xFFFFFFFF;

/// A queue, which is also what a semaphore and a mutex are.
class RtosQueue {
  RtosQueue(this.length, this.itemSize, {this.isMutex = false});

  final int length;
  final int itemSize;
  final bool isMutex;
  final List<List<Object?>> items = [];
  final List<WaitTask> waiters = [];

  /// The task holding a mutex, and how many times it took it.
  SketchTask? holder;
  int holds = 0;

  bool get full => items.length >= length;

  /// Wakes every task waiting on this queue, so it tries again now.
  void notify(int now) {
    for (final w in waiters) {
      if (w.wakeAt > now) w.wakeAt = now;
    }
  }
}

/// A blocking queue call: tries [attempt] at each wake until it works or
/// the deadline passes.
class _QueueWait extends WaitTask {
  _QueueWait(this.q, this.deadline, this.attempt, int now) {
    wakeAt = now;
    q.waiters.add(this);
  }

  final RtosQueue q;
  final int deadline;
  final bool Function() attempt;

  @override
  bool wake(Machine m) {
    final now = m.hal.micros;
    if (attempt()) {
      q.waiters.remove(this);
      result = _pdTrue;
      return true;
    }
    if (now >= deadline) {
      q.waiters.remove(this);
      result = _pdFalse;
      return true;
    }
    wakeAt = deadline;
    return false;
  }
}

/// ulTaskNotifyTake: waits until the task's notification count is above 0.
class _NotifyWait extends WaitTask {
  _NotifyWait(this.task, this.deadline, this.clear, int now) {
    wakeAt = now;
  }

  final SketchTask task;
  final int deadline;
  final bool clear;

  @override
  bool wake(Machine m) {
    if (task.notified > 0) {
      result = task.notified;
      task.notified = clear ? 0 : task.notified - 1;
      return true;
    }
    if (m.hal.micros >= deadline) {
      result = 0;
      return true;
    }
    wakeAt = deadline;
    return false;
  }
}

/// The deadline of a wait of [ticks] from now; portMAX_DELAY never ends.
int _deadline(Machine m, int ticks) =>
    ticks >= _maxDelay ? 1 << 62 : m.hal.micros + ticks * Machine.tickUs;

RtosQueue _queue(Object? q, SourceLoc loc) {
  if (q is RtosQueue) return q;
  throw RuntimeFault(
    'This queue or semaphore handle is NULL or not a queue. Make it with xQueueCreate or xSemaphoreCreate... first.',
    loc,
  );
}

SketchTask? _task(Machine m, Object? h, SourceLoc loc) {
  if (h == null) return null;
  if (h is SketchTask) return h;
  throw RuntimeFault('This is not a task handle.', loc);
}

/// The element type and count one queue item copies, from the pointer the
/// sketch passes and the queue's item size.
(Ev, CType) _itemPtr(CallCtx c, int i) {
  final ty = c.type(i);
  final target = switch (ty) {
    ArrayType() => ty.elem,
    PointerType() => ty.target,
    _ => c.error(
      'Argument ${i + 1} of ${c.name} must point at the item, such as &value.',
    ),
  };
  return (c.raw(i), target);
}

int _countOf(RtosQueue q, CType elem, Board b) {
  final es = elem.size(b);
  if (es <= 0) return 1;
  final n = q.itemSize ~/ es;
  return n < 1 ? 1 : n;
}

List<Object?> _readItem(
  Object? p,
  RtosQueue q,
  CType elem,
  Board b,
  SourceLoc loc,
) {
  if (p is! Ptr) {
    throw RuntimeFault('The item pointer is NULL.', loc);
  }
  final n = _countOf(q, elem, b);
  return [for (var k = 0; k < n; k++) copyValue(p.plus(k).read(loc))];
}

void _writeItem(Object? p, List<Object?> item, SourceLoc loc) {
  if (p == null) return;
  final ptr = p as Ptr;
  for (var k = 0; k < item.length; k++) {
    ptr.plus(k).write(copyValue(item[k]), loc);
  }
}

NativeFn _fn(NativeBind bind, {bool waits = false}) =>
    NativeFn(bind, waits: waits);

/// Ends the running task's turn, so another ready task runs.
void _yield(Machine m) {
  m.yieldTask();
  m.startWait(DelayTask(m.now));
}

NativeFn _create({required bool pinned}) => _fn((c) {
  c.need(pinned ? 7 : 6);
  final fn = c.function(0);
  if (fn.params.length > 1) {
    c.error('A task function takes one argument, void *parameter.');
  }
  final name = c.text(1);
  final stack = c.ulong(2);
  final param = c.raw(3);
  final prio = c.uint(4);
  final handle = c.raw(5);
  final core = pinned ? c.int_(6) : null;
  final m = c.m;
  final loc = c.loc;
  final b = c.board;
  return Bound(c.t.int_, (s) {
    var onCore = core == null ? 0 : core(s) as int;
    if (onCore < 0 || onCore > 1 || b.id == 'esp32c3') onCore = 0;
    final t = SketchTask(
      name(s) as String,
      entry: fn,
      param: param(s),
      priority: prio(s) as int,
      core: onCore,
    )..stackBytes = stack(s) as int;
    m.spawn(t);
    final h = handle(s);
    if (h is Ptr) h.write(t, loc);
    return _pdTrue;
  });
});

NativeFn _send({
  required bool front,
  bool overwrite = false,
  bool isr = false,
}) => _fn(waits: !isr && !overwrite, (c) {
  c.need(isr || overwrite ? 2 : 3, isr ? 3 : (overwrite ? 2 : 3));
  final q = c.raw(0);
  final (p, elem) = _itemPtr(c, 1);
  final ticks = !isr && !overwrite ? c.ulong(2) : null;
  final woken = isr && c.n > 2 ? c.raw(2) : null;
  final m = c.m;
  final loc = c.loc;
  final b = c.board;
  return Bound(c.t.int_, (s) {
    final queue = _queue(q(s), loc);
    final item = _readItem(p(s), queue, elem, b, loc);
    bool put() {
      if (overwrite) {
        queue.items
          ..clear()
          ..add(item);
      } else if (queue.full) {
        return false;
      } else if (front) {
        queue.items.insert(0, item);
      } else {
        queue.items.add(item);
      }
      queue.notify(m.hal.micros);
      return true;
    }

    if (woken != null) {
      final w = woken(s);
      if (w is Ptr) w.write(0, loc);
    }
    if (put()) return _pdTrue;
    final t = ticks == null ? 0 : ticks(s) as int;
    if (t == 0) return _pdFalse;
    m.startWait(_QueueWait(queue, _deadline(m, t), put, m.now));
    return null;
  });
});

NativeFn _receive({required bool peek, bool isr = false}) =>
    _fn(waits: !isr, (c) {
      c.need(isr ? 2 : 3, 3);
      final q = c.raw(0);
      final p = c.raw(1);
      final ticks = isr ? null : c.ulong(2);
      final m = c.m;
      final loc = c.loc;
      return Bound(c.t.int_, (s) {
        final queue = _queue(q(s), loc);
        final out = p(s);
        bool take() {
          if (queue.items.isEmpty) return false;
          final item = peek ? queue.items.first : queue.items.removeAt(0);
          _writeItem(out, item, loc);
          if (!peek) queue.notify(m.hal.micros);
          return true;
        }

        if (take()) return _pdTrue;
        final t = ticks == null ? 0 : ticks(s) as int;
        if (t == 0) return _pdFalse;
        m.startWait(_QueueWait(queue, _deadline(m, t), take, m.now));
        return null;
      });
    });

/// Takes a semaphore or a mutex, waiting up to its ticks.
NativeFn _take({bool isr = false, bool recursive = false}) =>
    _fn(waits: !isr, (c) {
      c.need(isr ? 1 : 2, 2);
      final q = c.raw(0);
      final ticks = isr ? null : c.ulong(1);
      final m = c.m;
      final loc = c.loc;
      return Bound(c.t.int_, (s) {
        final queue = _queue(q(s), loc);
        final me = m.activeTask;
        bool take() {
          if (recursive && identical(queue.holder, me) && queue.holds > 0) {
            queue.holds++;
            return true;
          }
          if (queue.items.isEmpty) return false;
          queue.items.removeAt(0);
          if (queue.isMutex) {
            queue.holder = me;
            queue.holds = 1;
          }
          return true;
        }

        if (take()) return _pdTrue;
        final t = ticks == null ? 0 : ticks(s) as int;
        if (t == 0) return _pdFalse;
        m.startWait(_QueueWait(queue, _deadline(m, t), take, m.now));
        return null;
      });
    });

NativeFn _give({bool isr = false, bool recursive = false}) => _fn((c) {
  c.need(1, 2);
  final q = c.raw(0);
  final woken = isr && c.n > 1 ? c.raw(1) : null;
  final m = c.m;
  final loc = c.loc;
  return Bound(c.t.int_, (s) {
    final queue = _queue(q(s), loc);
    if (woken != null) {
      final w = woken(s);
      if (w is Ptr) w.write(0, loc);
    }
    if (queue.isMutex) {
      // Only the task that took a mutex may give it back.
      if (!identical(queue.holder, m.activeTask) || queue.holds == 0) {
        return _pdFalse;
      }
      if (recursive && --queue.holds > 0) return _pdTrue;
      queue.holds = 0;
      queue.holder = null;
    }
    if (queue.full) return _pdFalse;
    queue.items.add(const []);
    queue.notify(m.hal.micros);
    return _pdTrue;
  });
});

NativeFn _notifyGive({bool isr = false}) => _fn((c) {
  c.need(1, 2);
  final h = c.raw(0);
  final m = c.m;
  final loc = c.loc;
  return Bound(isr ? c.t.void_ : c.t.int_, (s) {
    final t = _task(m, h(s), loc) ?? m.activeTask;
    t.notified++;
    final w = identical(t, m.activeTask) ? m.wait : t.wait;
    if (w is _NotifyWait && w.wakeAt > m.hal.micros) w.wakeAt = m.hal.micros;
    return isr ? null : _pdTrue;
  });
});

final Map<String, NativeFn> _functions = {
  'xTaskCreatePinnedToCore': _create(pinned: true),
  'xTaskCreate': _create(pinned: false),
  'vTaskDelete': _fn(waits: true, (c) {
    c.need(1);
    final h = c.raw(0);
    final m = c.m;
    final loc = c.loc;
    return voidCall(c, (s) => m.deleteTask(_task(m, h(s), loc)));
  }),
  'vTaskDelay': _fn(waits: true, (c) {
    c.need(1);
    final ticks = c.ulong(0);
    final m = c.m;
    return voidCall(c, (s) {
      final t = ticks(s) as int;
      if (t == 0) {
        _yield(m);
      } else {
        m.delayMicros(t * Machine.tickUs);
      }
    });
  }),
  'vTaskDelayUntil': _delayUntil(returns: false),
  'xTaskDelayUntil': _delayUntil(returns: true),
  'taskYIELD': _fn(waits: true, (c) {
    c.need(0);
    final m = c.m;
    return voidCall(c, (_) => _yield(m));
  }),
  'portYIELD_FROM_ISR': _fn((c) => voidCall(c, (_) {})),
  'xTaskGetTickCount': _tickCount(),
  'xTaskGetTickCountFromISR': _tickCount(),
  'xPortGetCoreID': _fn((c) {
    final m = c.m;
    return Bound(c.t.int_, (_) => m.activeTask.core);
  }),
  'xTaskGetCurrentTaskHandle': _fn((c) {
    final m = c.m;
    return Bound(PointerType(c.t.void_), (_) => m.activeTask);
  }),
  'pcTaskGetName': _taskName(),
  'pcTaskGetTaskName': _taskName(),
  'uxTaskGetStackHighWaterMark': _fn((c) {
    c.need(1);
    final h = c.raw(0);
    final m = c.m;
    final loc = c.loc;
    return Bound(c.t.uint, (s) {
      final t = _task(m, h(s), loc) ?? m.activeTask;
      // A task that has never run deep has most of its stack left; the
      // interpreter does not count stack bytes, so this is an estimate.
      return t.stackBytes * 3 ~/ 4;
    });
  }),
  'uxTaskPriorityGet': _fn((c) {
    final h = c.raw(0);
    final m = c.m;
    final loc = c.loc;
    return Bound(
      c.t.uint,
      (s) => (_task(m, h(s), loc) ?? m.activeTask).priority,
    );
  }),
  'vTaskPrioritySet': _fn((c) {
    c.need(2);
    final h = c.raw(0);
    final p = c.uint(1);
    final m = c.m;
    final loc = c.loc;
    return voidCall(
      c,
      (s) => (_task(m, h(s), loc) ?? m.activeTask).priority = p(s) as int,
    );
  }),
  'vTaskSuspend': _fn(waits: true, (c) {
    c.need(1);
    final h = c.raw(0);
    final m = c.m;
    final loc = c.loc;
    return voidCall(c, (s) {
      final t = _task(m, h(s), loc) ?? m.activeTask;
      t.suspended = true;
      if (identical(t, m.activeTask)) _yield(m);
    });
  }),
  'vTaskResume': _fn((c) {
    c.need(1);
    final h = c.raw(0);
    final m = c.m;
    final loc = c.loc;
    return voidCall(c, (s) => _task(m, h(s), loc)?.suspended = false);
  }),
  'xTaskNotifyGive': _notifyGive(),
  'vTaskNotifyGiveFromISR': _notifyGive(isr: true),
  'ulTaskNotifyTake': _fn(waits: true, (c) {
    c.need(2);
    final clear = c.boolean(0);
    final ticks = c.ulong(1);
    final m = c.m;
    return Bound(c.t.ulong, (s) {
      final me = m.activeTask;
      final w = _NotifyWait(
        me,
        _deadline(m, ticks(s) as int),
        clear(s) == 1,
        m.now,
      );
      if (w.wake(m) && (w.result as int) > 0) return w.result;
      if ((ticks(s) as int) == 0) return 0;
      w.wakeAt = w.deadline;
      m.startWait(w);
      return null;
    });
  }),
  'xQueueCreate': _fn((c) {
    c.need(2);
    final len = c.uint(0);
    final size = c.uint(1);
    return Bound(
      PointerType(c.t.void_),
      (s) => RtosQueue(len(s) as int, size(s) as int),
    );
  }),
  'vQueueDelete': _fn((c) => voidCall(c, (_) {})),
  'xQueueSend': _send(front: false),
  'xQueueSendToBack': _send(front: false),
  'xQueueSendToFront': _send(front: true),
  'xQueueOverwrite': _send(front: false, overwrite: true),
  'xQueueSendFromISR': _send(front: false, isr: true),
  'xQueueSendToBackFromISR': _send(front: false, isr: true),
  'xQueueSendToFrontFromISR': _send(front: true, isr: true),
  'xQueueReceive': _receive(peek: false),
  'xQueuePeek': _receive(peek: true),
  'xQueueReceiveFromISR': _receive(peek: false, isr: true),
  'uxQueueMessagesWaiting': _queueCount(spaces: false),
  'uxQueueMessagesWaitingFromISR': _queueCount(spaces: false),
  'uxQueueSpacesAvailable': _queueCount(spaces: true),
  'xQueueReset': _fn((c) {
    final q = c.raw(0);
    final loc = c.loc;
    final m = c.m;
    return Bound(c.t.int_, (s) {
      final queue = _queue(q(s), loc)..items.clear();
      queue.notify(m.hal.micros);
      return _pdTrue;
    });
  }),
  'xSemaphoreCreateMutex': _semaphore(mutex: true),
  'xSemaphoreCreateRecursiveMutex': _semaphore(mutex: true),
  'xSemaphoreCreateBinary': _semaphore(mutex: false),
  'xSemaphoreCreateCounting': _fn((c) {
    c.need(2);
    final max = c.uint(0);
    final init = c.uint(1);
    return Bound(PointerType(c.t.void_), (s) {
      final q = RtosQueue(max(s) as int, 0);
      for (var k = 0; k < (init(s) as int) && !q.full; k++) {
        q.items.add(const []);
      }
      return q;
    });
  }),
  'vSemaphoreDelete': _fn((c) => voidCall(c, (_) {})),
  'xSemaphoreTake': _take(),
  'xSemaphoreTakeRecursive': _take(recursive: true),
  'xSemaphoreTakeFromISR': _take(isr: true),
  'xSemaphoreGive': _give(),
  'xSemaphoreGiveRecursive': _give(recursive: true),
  'xSemaphoreGiveFromISR': _give(isr: true),
  'uxSemaphoreGetCount': _queueCount(spaces: false),
};

NativeFn _semaphore({required bool mutex}) => _fn((c) {
  c.need(0);
  return Bound(PointerType(c.t.void_), (_) {
    final q = RtosQueue(1, 0, isMutex: mutex);
    if (mutex) q.items.add(const []);
    return q;
  });
});

NativeFn _queueCount({required bool spaces}) => _fn((c) {
  c.need(1);
  final q = c.raw(0);
  final loc = c.loc;
  return Bound(c.t.uint, (s) {
    final queue = _queue(q(s), loc);
    return spaces ? queue.length - queue.items.length : queue.items.length;
  });
});

NativeFn _tickCount() => _fn((c) {
  c.need(0);
  final m = c.m;
  return Bound(c.t.ulong, (_) => m.millis32);
});

NativeFn _taskName() => _fn((c) {
  c.need(0, 1);
  final h = c.n > 0 ? c.raw(0) : null;
  final m = c.m;
  final loc = c.loc;
  final ch = c.t.char;
  return Bound(PointerType(c.t.char), (s) {
    final t = (h == null ? null : _task(m, h(s), loc)) ?? m.activeTask;
    return Ptr(cStringList(t.name, ch), 0);
  });
});

NativeFn _delayUntil({required bool returns}) => _fn(waits: true, (c) {
  c.need(2);
  final prev = c.raw(0);
  final inc = c.ulong(1);
  final m = c.m;
  final loc = c.loc;
  return Bound(returns ? c.t.int_ : c.t.void_, (s) {
    final p = prev(s);
    if (p is! Ptr) throw RuntimeFault('vTaskDelayUntil needs &lastWake.', loc);
    final next = ((p.read(loc) as int) + (inc(s) as int)) & 0xFFFFFFFF;
    p.write(next, loc);
    final wait = ((next - m.millis32) & 0xFFFFFFFF).toSigned(32);
    if (wait <= 0) return returns ? _pdFalse : null;
    m.delayMicros(wait * Machine.tickUs);
    return returns ? _pdTrue : null;
  });
});

/// The FreeRTOS names the ESP32 core gives every sketch.
Map<String, String> freeRtosMacros(Board b) => {
  'pdTRUE': '1',
  'pdFALSE': '0',
  'pdPASS': '1',
  'pdFAIL': '0',
  'errQUEUE_FULL': '0',
  'errQUEUE_EMPTY': '0',
  'portMAX_DELAY': '0xffffffffUL',
  'portTICK_PERIOD_MS': '1',
  'portTICK_RATE_MS': '1',
  'configTICK_RATE_HZ': '1000',
  'CONFIG_FREERTOS_HZ': '1000',
  'tskIDLE_PRIORITY': '0',
  'configMAX_PRIORITIES': '25',
  'configMINIMAL_STACK_SIZE': '768',
  'tskNO_AFFINITY': '0x7FFFFFFF',
  'ARDUINO_RUNNING_CORE': b.id == 'esp32c3' ? '0' : '1',
  'CONFIG_ARDUINO_RUNNING_CORE': b.id == 'esp32c3' ? '0' : '1',
  'portNUM_PROCESSORS': b.id == 'esp32c3' ? '1' : '2',
  'pdMS_TO_TICKS(ms)': '((TickType_t)(ms))',
  'pdTICKS_TO_MS(t)': '((uint32_t)(t))',
  'configASSERT(x)': '((void)0)',
};

Map<String, NativeFn> get freeRtosFunctions => _functions;

final Map<String, CType Function(Types t)> freeRtosTypes = {
  'TaskHandle_t': (t) => PointerType(t.void_),
  'QueueHandle_t': (t) => PointerType(t.void_),
  'SemaphoreHandle_t': (t) => PointerType(t.void_),
  'TickType_t': (t) => t.ulong,
  'BaseType_t': (t) => t.int_,
  'UBaseType_t': (t) => t.uint,
};
