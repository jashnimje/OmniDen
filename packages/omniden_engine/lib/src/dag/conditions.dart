import 'canonical.dart';
import 'sun.dart';

/// What a condition rule can look at while a run is in progress.
class EvalContext {
  const EvalContext({
    required this.now,
    this.globals = const {},
    this.flowVars = const {},
    this.msg = const {},
    this.deviceStates = const {},
    this.people,
    this.home,
    this.stateSince = const {},
    this.stateChanges = const {},
  });

  /// When each thing's state key last changed, for a compare that must
  /// have held for a while (`forMs`). A key with no time has not held.
  final Map<String, Map<String, DateTime>> stateSince;

  /// How long `thing.key` has held its value, or null when unknown.
  Duration? heldFor(String ref) {
    final dot = ref.indexOf('.');
    if (dot < 1) return null;
    final since = stateSince[ref.substring(0, dot)]?[ref.substring(dot + 1)];
    return since == null ? null : now.difference(since);
  }

  /// The latest values each thing's state keys took, oldest first, with
  /// when each was taken, for a compare such as "above 25 for 10 minutes"
  /// that holds across several values.
  final Map<String, Map<String, List<(DateTime, Object?)>>> stateChanges;

  /// How long `thing.key` has had values that [holds], counting back
  /// through [stateChanges], or [heldFor] when it has none. Null when
  /// unknown.
  Duration? heldWhile(String ref, bool Function(Object? value) holds) {
    final dot = ref.indexOf('.');
    if (dot < 1) return null;
    final changes =
        stateChanges[ref.substring(0, dot)]?[ref.substring(dot + 1)];
    if (changes == null || changes.isEmpty) return heldFor(ref);
    DateTime? start;
    for (final (at, value) in changes.reversed) {
      if (!holds(value)) break;
      start = at;
    }
    // The oldest kept value holds too: it has held at least since then.
    return start == null ? null : now.difference(start);
  }

  /// Where the run's home is, for a `sun_window` rule. Null when no
  /// location is set, and then a sun window never holds.
  final HomeLocation? home;

  /// The person things, for a `people` rule. Null reads every state that
  /// looks like a person's (`home` true or false, and a `place`).
  final Set<String>? people;

  /// Whether any person is home.
  bool get anyoneHome => peopleHome(deviceStates, people).isNotEmpty;

  /// Local wall-clock time.
  final DateTime now;
  final Map<String, Object?> globals;
  final Map<String, Object?> flowVars;
  final Map<String, Object?> msg;
  final Map<String, Map<String, Object?>> deviceStates;

  /// `$Name` reads a global, `%name` a run variable, and `msg.key` the
  /// message that reached the condition (`msg.value`, `msg.previous`).
  Object? variable(String name) => name.startsWith(r'$')
      ? globals[name.substring(1)]
      : name.startsWith('%')
      ? flowVars[name.substring(1)]
      : name.startsWith('msg.')
      ? _path(msg, name.substring(4))
      : null;

  /// One side of a `compare`: `{literal}`, `{state: "thing.key"}` (the
  /// thing's current state), `{msg: "key"}` (the message, dotted paths
  /// allowed) or `{var: "$Name" | "%name"}`.
  Object? value(Object? side) {
    if (side is! Map || side.length != 1) return null;
    final ref = side.values.single;
    switch (side.keys.single) {
      case 'literal':
        return ref;
      case 'msg':
        return ref is String ? _path(msg, ref) : null;
      case 'var':
        return ref is String ? variable(ref) : null;
      case 'state':
        if (ref is! String) return null;
        final dot = ref.indexOf('.');
        if (dot < 1) return null;
        return deviceStates[ref.substring(0, dot)]?[ref.substring(dot + 1)];
    }
    return null;
  }

  static Object? _path(Map<String, Object?> from, String path) {
    Object? at = from;
    for (final part in path.split('.')) {
      if (at is! Map) return null;
      at = at[part];
    }
    return at;
  }
}

/// Evaluates one condition rule (the shapes `checkRule` accepts).
bool evaluateRule(Map<String, Object?> rule, EvalContext ctx) {
  switch (rule['type']) {
    case 'all_of':
      return _rules(rule).every((r) => evaluateRule(r, ctx));
    case 'any_of':
      return _rules(rule).any((r) => evaluateRule(r, ctx));
    case 'xor':
      return _rules(rule).where((r) => evaluateRule(r, ctx)).length == 1;
    case 'not':
      return !evaluateRule(Map<String, Object?>.from(rule['rule'] as Map), ctx);
    case 'time_window':
      return inTimeWindow(
        ctx.now,
        rule['start'] as String,
        rule['end'] as String,
      );
    case 'days':
      return (rule['days'] as List).contains(_weekdays[ctx.now.weekday - 1]);
    case 'compare':
      if (!compareValues(
        ctx.value(rule['left']),
        rule['op'] as String,
        ctx.value(rule['right']),
      )) {
        return false;
      }
      // "For at least": the state has held its value that long.
      if (rule['forMs'] case final int ms) {
        final left = rule['left'];
        final ref = left is Map ? left['state'] : null;
        // Held while each value it took kept the compare true, so "above
        // 25" counts on from 26 to 27.
        final right = ctx.value(rule['right']);
        final op = rule['op'] as String;
        final held = ref is String
            ? ctx.heldWhile(
                ref,
                (v) => v is ValueSpan
                    ? v.holds(op, right)
                    : compareValues(v, op, right),
              )
            : null;
        return held != null && held.inMilliseconds >= ms;
      }
      return true;
    case 'sun_window':
      final home = ctx.home;
      if (home == null) return false;
      return inSunWindow(
        ctx.now,
        home,
        after: SunEvent.parse(rule['after']) ?? SunEvent.sunset,
        before: SunEvent.parse(rule['before']) ?? SunEvent.sunrise,
        afterOffset: rule['afterOffsetMinutes'] as int? ?? 0,
        beforeOffset: rule['beforeOffsetMinutes'] as int? ?? 0,
      );
    case 'people':
      return switch (rule['is']) {
        'anyone_home' => ctx.anyoneHome,
        'all_away' => !ctx.anyoneHome,
        _ => throw ArgumentError('unknown people rule ${rule['is']}'),
      };
  }
  throw ArgumentError('unknown rule type ${rule['type']}');
}

/// The people [states] say are home: of [people] when given, else of every
/// state shaped like a person's.
Set<String> peopleHome(
  Map<String, Map<String, Object?>> states,
  Set<String>? people,
) => {
  for (final e in states.entries)
    if ((people?.contains(e.key) ??
            (e.value['home'] is bool && e.value.containsKey('place'))) &&
        e.value['home'] == true)
      e.key,
};

const _weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// `==` and `!=` take any values, numbers by value and lists and objects by
/// content. The ordering operators hold only between two numbers, so a
/// missing value never passes a threshold.
/// Several values a state key took one after another, kept as one entry
/// of [EvalContext.stateChanges] once there are too many to keep each: the
/// lowest and highest number, and each other value. A compare holds over
/// the span when it holds for every value in it.
class ValueSpan {
  const ValueSpan._(this.low, this.high, this.others, {this.lost = false});

  /// The most other values a span keeps before it can no longer say.
  static const keptOthers = 8;

  final num? low;
  final num? high;
  final List<Object?> others;

  /// More different values than a span keeps went into it, so no compare
  /// is known to hold over it.
  final bool lost;

  /// [a] and then [b], each a value or a span, as one span.
  static ValueSpan merge(Object? a, Object? b) {
    num? low;
    num? high;
    final others = <Object?>[];
    var lost = false;
    void take(Object? v) {
      switch (v) {
        case ValueSpan s:
          lost |= s.lost;
          take(s.low);
          take(s.high);
          s.others.forEach(take);
        case num n:
          low = low == null || n < low! ? n : low;
          high = high == null || n > high! ? n : high;
        case null:
          break;
        default:
          if (!others.any((o) => valuesEqual(o, v))) others.add(v);
      }
    }

    take(a);
    take(b);
    // A null value is kept as one of the others, so a compare sees it.
    if (a == null || b == null) others.add(null);
    if (others.length > keptOthers) {
      lost = true;
      others.removeRange(keptOthers, others.length);
    }
    return ValueSpan._(low, high, others, lost: lost);
  }

  /// Whether `value op right` held for every value in the span.
  bool holds(String op, Object? right) {
    if (lost) return false;
    for (final v in [?low, ?high, ...others]) {
      if (!compareValues(v, op, right)) return false;
    }
    // A number between the lowest and the highest may have been [right].
    if (op == '!=' && right is num && low != null && high != null) {
      if (right > low! && right < high!) return false;
    }
    return true;
  }
}

bool compareValues(Object? left, String op, Object? right) => switch (op) {
  '==' => valuesEqual(left, right),
  '!=' => !valuesEqual(left, right),
  _ when left is! num || right is! num => false,
  '<' => left < right,
  '<=' => left <= right,
  '>' => left > right,
  '>=' => left >= right,
  _ => false,
};

Iterable<Map<String, Object?>> _rules(Map<String, Object?> rule) =>
    (rule['rules'] as List).map((r) => Map<String, Object?>.from(r as Map));

/// Numbers by value (80 equals 80.0), lists and objects by content. A
/// boolean also matches the word a device reports for it, so `on` written
/// as true holds for a TV whose power reads "on".
bool valuesEqual(Object? a, Object? b) {
  if (a is List || a is Map) {
    return (b is List || b is Map) && canonicalJson(a) == canonicalJson(b);
  }
  if (a is bool && b is String) return _boolWord(b) == a;
  if (b is bool && a is String) return _boolWord(a) == b;
  return a == b;
}

bool? _boolWord(String word) => switch (word.trim().toLowerCase()) {
  'on' || 'yes' || 'true' => true,
  'off' || 'no' || 'false' => false,
  _ => null,
};

/// True when [now] is inside `start..end`, both `HH:MM`. A window whose end
/// is earlier than its start crosses midnight, so 18:00 to 05:00 includes
/// 23:00 and 02:00. The start minute is inside, the end minute is not. Equal
/// start and end mean the whole day.
bool inTimeWindow(DateTime now, String start, String end) {
  final s = _minutes(start);
  final e = _minutes(end);
  final m = now.hour * 60 + now.minute;
  if (s == e) return true;
  return s < e ? (m >= s && m < e) : (m >= s || m < e);
}

int _minutes(String hhmm) {
  final parts = hhmm.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}
