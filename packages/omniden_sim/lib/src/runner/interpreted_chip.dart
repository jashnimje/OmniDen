/// A board with no chip model, run by the interpreter: the sketch's source
/// runs with the board's calls answered by [SimBoardHal], behind the same
/// [Chip] calls the runner makes on the Uno's chip model. It runs the code,
/// not the real chip, so timing and Wi-Fi are simulated.
library;

import 'package:omniden_interp/omniden_interp.dart';

import '../core/chip.dart';
import '../core/problems.dart';
import '../core/time.dart';
import 'board_hal.dart';

class InterpretedChip implements Chip {
  InterpretedChip(this.sketch, this.hal, {required this.clock}) {
    hal
      ..onSleep = _sleep
      ..onRestart = _restart;
    _run = sketch.start(hal);
  }

  final Sketch sketch;
  final SimBoardHal hal;
  final SimClock clock;
  late SketchRun _run;
  int _doneSteps = 0;

  /// The run now, a new one after each deep sleep or restart.
  SketchRun get run => _run;

  /// How many times the sketch started again after a deep sleep or a
  /// restart.
  int restarts = 0;

  SleepWake? _asleep;
  int _sleptAt = 0;
  bool _restartNow = false;

  /// Whether the board is in deep sleep now.
  bool get asleep => _asleep != null;

  @override
  double get clockHz => sketch.board.maxOpsPerMs * 1000.0;

  @override
  int get instructions => _doneSteps + _run.steps;

  @override
  List<int> get eeprom => hal.eeprom;

  @override
  String? get halted => _run.error?.describe;

  void _sleep(SleepWake wake) {
    _asleep = wake;
    _sleptAt = clock.now;
    _run.stop();
    if (wake.never ||
        (sketch.board.isEsp8266 &&
            !hal.esp8266WakeWired &&
            wake.timerUs != null)) {
      hal.wiring.problems.raise(
        Problem(
          code: 'never_wakes',
          severity: Severity.warning,
          message: sketch.board.isEsp8266
              ? 'The ESP8266 sleeps for good: its timer can only wake it when D0 is wired to RST.'
              : 'The sketch went to deep sleep with nothing set to wake it.',
          physics: 'In deep sleep only the RTC runs; a board wakes only from a source enabled before it slept.',
          lesson: 'deep-sleep',
          where: const ['board'],
          time: clock.now,
        ),
      );
    }
  }

  void _restart() {
    _restartNow = true;
    _run.stop();
  }

  /// The wake source that fired by now, or null.
  int? _woken() {
    final w = _asleep!;
    if (sketch.board.isEsp8266 && !hal.esp8266WakeWired) return null;
    final t = w.timerUs;
    if (t != null && clock.now >= _sleptAt + t * nsPerUs) {
      return WakeCause.timer;
    }
    final ext0 = w.ext0Pin;
    if (ext0 != null && hal.wiring.pins[ext0]?.level == w.ext0Level) {
      return WakeCause.ext0;
    }
    if (w.ext1Mask != 0) {
      final levels = [
        for (var g = 0; g < 40; g++)
          if (w.ext1Mask & (1 << g) != 0) hal.wiring.pins[g]?.level ?? false,
      ];
      if (w.ext1AnyHigh ? levels.any((l) => l) : levels.every((l) => !l)) {
        return WakeCause.ext1;
      }
    }
    for (final MapEntry(key: pin, value: threshold) in w.touchPins.entries) {
      final v = hal.touchRead(pin);
      final touched = sketch.board.touchRisesWithFinger
          ? v > threshold
          : v < threshold;
      if (touched) return WakeCause.touchpad;
    }
    return null;
  }

  void _startAgain(int cause) {
    final retained = _run.retained;
    _doneSteps += _run.steps;
    _asleep = null;
    _restartNow = false;
    restarts++;
    hal
      ..releaseAll()
      ..wakeCause = cause;
    _run = sketch.start(hal, retained: retained);
  }

  @override
  void runUntil(int time) {
    while (clock.now < time) {
      if (_restartNow) {
        _startAgain(WakeCause.undefined);
        continue;
      }
      if (_asleep != null) {
        final w = _asleep!;
        // A timer alone wakes at its instant; pins and touch are checked
        // every millisecond.
        final timerAt = w.timerUs == null
            ? null
            : _sleptAt + w.timerUs! * nsPerUs;
        final polls =
            w.ext0Pin != null || w.ext1Mask != 0 || w.touchPins.isNotEmpty;
        var next = time;
        if (timerAt != null && timerAt > clock.now && timerAt < next) {
          next = timerAt;
        }
        if (polls && clock.now + nsPerMs < next) next = clock.now + nsPerMs;
        clock.advanceTo(next);
        final cause = _woken();
        if (cause != null) _startAgain(cause);
        continue;
      }
      if (_run.state != RunState.running) {
        clock.advanceTo(time);
        return;
      }
      final us = (time - clock.now + nsPerUs - 1) ~/ nsPerUs;
      _run.runForMicros(us);
    }
  }

  @override
  void step() => runUntil(clock.now + nsPerUs);
}
