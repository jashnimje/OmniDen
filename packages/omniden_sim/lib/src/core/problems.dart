/// Wiring problems the simulator finds, each with the physics behind it.
library;

enum Severity {
  /// Works, but is not how it should be wired.
  warning,

  /// Damages a part or the board on real hardware.
  danger,
}

class Problem {
  const Problem({
    required this.code,
    required this.severity,
    required this.message,
    required this.physics,
    required this.lesson,
    this.where = const [],
    this.time = 0,
  });

  /// What kind of problem: `led_overcurrent`, `short`, `floating_input`.
  final String code;
  final Severity severity;

  /// What is wrong, with the numbers: "led1 carries 91 mA ...".
  final String message;

  /// Why, in one line.
  final String physics;

  /// The lesson topic that teaches it, such as `ohms-law`.
  final String lesson;

  /// The parts and board pins involved: "led1", "board.D9".
  final List<String> where;

  /// When it was first seen, in nanoseconds of simulated time.
  final int time;

  /// One problem per code and place.
  String get key => '$code:${where.join(',')}';

  Map<String, Object?> toJson() => {
    'code': code,
    'severity': severity.name,
    'message': message,
    'physics': physics,
    'lesson': lesson,
    'where': where,
    'time_ns': time,
  };

  @override
  String toString() => '[$code] $message';
}

/// The problems seen so far. A problem stays once seen, because a burned
/// LED stays burned; only a reset clears them.
class ProblemLog {
  final Map<String, Problem> _seen = {};

  /// Called once for each new problem.
  void Function(Problem problem)? onProblem;

  List<Problem> get all => List.unmodifiable(_seen.values);

  bool has(String code) => _seen.values.any((p) => p.code == code);

  Iterable<Problem> withCode(String code) =>
      _seen.values.where((p) => p.code == code);

  void raise(Problem p) {
    if (_seen.containsKey(p.key)) return;
    _seen[p.key] = p;
    onProblem?.call(p);
  }

  void clear() => _seen.clear();
}

/// Milliamps with sensible digits: "6.4 mA", "91 mA".
String formatMilliamps(double amps) {
  final ma = amps.abs() * 1000;
  if (ma >= 1000) return '${(ma / 1000).toStringAsFixed(1)} A';
  if (ma >= 20) return '${ma.round()} mA';
  return '${ma.toStringAsFixed(1)} mA';
}

String formatVolts(double v) => '${v.toStringAsFixed(1)} V';
