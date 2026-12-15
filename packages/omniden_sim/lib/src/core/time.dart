/// Simulated time and the event queue every part and chip shares.
///
/// Time is a whole number of nanoseconds from power-on. It moves only when
/// the simulation runs, never with the wall clock, so a run is the same on a
/// fast desktop and a slow phone.
library;

/// Nanoseconds in common units, for readable schedules.
const int nsPerUs = 1000;
const int nsPerMs = 1000000;
const int nsPerSecond = 1000000000;

/// A callback waiting in the queue. Keep it to cancel it.
class SimEvent {
  SimEvent._(this.time, this._seq, this.callback);

  /// When it fires, in nanoseconds.
  final int time;
  final int _seq;
  final void Function() callback;
  bool _cancelled = false;
  bool _fired = false;

  bool get pending => !_cancelled && !_fired;
}

/// The simulated clock and its event queue, ordered by time and then by the
/// order the events were added.
///
/// A chip model runs its CPU up to [nextEventTime], then calls [syncTo] and
/// [fireDue]. Whenever an event is added earlier than the one at the head,
/// [onEarliestChanged] tells the chip, so it can stop its CPU loop sooner.
class SimClock {
  final List<SimEvent> _heap = [];
  int _seq = 0;
  int _now = 0;

  /// Told when the earliest pending event moves earlier.
  void Function(int time)? onEarliestChanged;

  /// The current simulated time, in nanoseconds.
  int get now => _now;

  /// The current time as a [Duration], rounded down to microseconds.
  Duration get elapsed => Duration(microseconds: _now ~/ nsPerUs);

  /// Moves the time forward to [time] without firing anything. A chip calls
  /// this before it hands a pin change or bus transfer to the shared layer,
  /// so those see the instant the CPU made them.
  void syncTo(int time) {
    if (time > _now) _now = time;
  }

  /// Schedules [callback] at [time]. A time in the past fires at the next
  /// [fireDue].
  SimEvent at(int time, void Function() callback) {
    final event = SimEvent._(time, _seq++, callback);
    final wasEarliest = _heap.isEmpty ? null : _heap.first.time;
    _push(event);
    if (wasEarliest == null || time < wasEarliest) {
      onEarliestChanged?.call(time);
    }
    return event;
  }

  /// Schedules [callback] [delay] nanoseconds from now.
  SimEvent after(int delay, void Function() callback) =>
      at(_now + (delay < 0 ? 0 : delay), callback);

  void cancel(SimEvent? event) {
    if (event != null) event._cancelled = true;
  }

  /// The time of the next pending event, or null when the queue is empty.
  int? get nextEventTime {
    _dropCancelled();
    return _heap.isEmpty ? null : _heap.first.time;
  }

  /// Fires every event due at or before [now], in order, including events
  /// those events add for the same instant.
  void fireDue() {
    while (true) {
      _dropCancelled();
      if (_heap.isEmpty || _heap.first.time > _now) return;
      final event = _pop();
      event._fired = true;
      event.callback();
    }
  }

  /// Runs with no chip: jumps from event to event up to [time], skipping the
  /// idle time between them, then sets the clock to [time].
  void advanceTo(int time) {
    while (true) {
      final next = nextEventTime;
      if (next == null || next > time) break;
      syncTo(next);
      fireDue();
    }
    syncTo(time);
  }

  /// Back to time zero with an empty queue.
  void reset() {
    _heap.clear();
    _now = 0;
    _seq = 0;
  }

  void _dropCancelled() {
    while (_heap.isNotEmpty && _heap.first._cancelled) {
      _pop();
    }
  }

  static bool _before(SimEvent a, SimEvent b) =>
      a.time < b.time || (a.time == b.time && a._seq < b._seq);

  void _push(SimEvent e) {
    _heap.add(e);
    var i = _heap.length - 1;
    while (i > 0) {
      final parent = (i - 1) >> 1;
      if (!_before(_heap[i], _heap[parent])) break;
      final t = _heap[i];
      _heap[i] = _heap[parent];
      _heap[parent] = t;
      i = parent;
    }
  }

  SimEvent _pop() {
    final top = _heap.first;
    final last = _heap.removeLast();
    if (_heap.isNotEmpty) {
      _heap[0] = last;
      var i = 0;
      while (true) {
        final l = 2 * i + 1, r = l + 1;
        var m = i;
        if (l < _heap.length && _before(_heap[l], _heap[m])) m = l;
        if (r < _heap.length && _before(_heap[r], _heap[m])) m = r;
        if (m == i) break;
        final t = _heap[i];
        _heap[i] = _heap[m];
        _heap[m] = t;
        i = m;
      }
    }
    return top;
  }
}
