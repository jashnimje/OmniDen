/// LEDs: a piecewise-linear diode per die, with a brightness the app can
/// draw that follows the current averaged over 20 ms, as an eye sees PWM.
library;

import '../core/problems.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// Forward voltage at the knee and series resistance per colour, chosen so
/// each reads its typical datasheet forward voltage at 20 mA.
const ledColours = {
  'red': (1.8, 10.0),
  'orange': (1.85, 10.0),
  'yellow': (1.85, 10.0),
  'green': (1.9, 10.0),
  'blue': (2.9, 15.0),
  'white': (2.9, 15.0),
};

/// The time the brightness is averaged over.
const int brightnessWindow = 20 * nsPerMs;

/// Averages a current over the last [brightnessWindow].
class CurrentAverage {
  final List<(int, double)> _steps = [];
  double _now = 0;

  void set(int time, double amps) {
    if (_steps.isNotEmpty && _steps.last.$2 == amps) return;
    _steps.add((time, amps));
    _now = amps;
    _trim(time);
  }

  double get latest => _now;

  /// The mean current over the window ending at [time]. Before the first
  /// step the LED was dark.
  double at(int time) {
    _trim(time);
    final start = time - brightnessWindow;
    var charge = 0.0;
    for (var i = 0; i < _steps.length; i++) {
      final from = _steps[i].$1 < start ? start : _steps[i].$1;
      final to = i + 1 < _steps.length ? _steps[i + 1].$1 : time;
      if (to > from) charge += _steps[i].$2 * (to - from);
    }
    return charge / brightnessWindow;
  }

  void _trim(int time) {
    final start = time - brightnessWindow;
    while (_steps.length > 1 && _steps[1].$1 <= start) {
      _steps.removeAt(0);
    }
  }

  void clear() {
    _steps.clear();
    _now = 0;
  }
}

/// One LED die and the checks on its current.
class LedDie {
  LedDie(this.part, this.label, this.diode);

  final PartModel part;
  final String label;
  final Diode diode;
  final CurrentAverage avg = CurrentAverage();

  void solved() {
    final now = part.ctx.clock.now;
    avg.set(now, diode.current);
    final rated = part.number('max_ma') / 1000;
    if (diode.current > rated) {
      part.raise(
        Problem(
          code: 'led_overcurrent',
          severity: Severity.danger,
          message:
              '${part.displayName}$label carries ${formatMilliamps(diode.current)}. An LED takes about ${formatMilliamps(rated)}, so it will burn out.',
          physics: 'An LED holds its voltage almost fixed, so only a resistor in series limits its current: R = (supply - LED voltage) / current.',
          lesson: 'led-resistor',
          where: [part.id],
          time: now,
        ),
      );
    }
  }

  double brightness(int now) =>
      (avg.at(now) / (part.number('max_ma') / 1000)).clamp(0.0, 1.0);
}

class LedModel extends PartModel {
  LedModel(super.spec, super.kind);

  late final LedDie die;

  @override
  void addElements() {
    final (vf0, rs0) = ledColours[prop('color')]!;
    final d = element(
      Diode(
        id,
        net('anode'),
        net('cathode'),
        forwardVolts: numberOf(spec.props['vf'], vf0),
        seriesOhms: numberOf(spec.props['rs'], rs0),
      ),
    );
    die = LedDie(this, '', d);
  }

  @override
  void start() {
    (die.diode.anode.group ?? die.diode.cathode.group)?.onSolved((_) {
      final was = die.avg.latest;
      die.solved();
      if (die.avg.latest != was) changed();
    });
    die.solved();
  }

  double get current => die.diode.current;
  double get brightness => die.brightness(ctx.clock.now);
  double get averageCurrent => die.avg.at(ctx.clock.now);

  @override
  Map<String, Object?> get state => {
    'color': prop('color'),
    'on': die.diode.on,
    'current_ma': current * 1000,
    'average_ma': averageCurrent * 1000,
    'brightness': brightness,
    'overdriven': ctx.problems
        .withCode('led_overcurrent')
        .any((p) => p.where.contains(id)),
  };
}

class RgbLedModel extends PartModel {
  RgbLedModel(super.spec, super.kind);

  final Map<String, LedDie> dies = {};

  static const _channels = {
    'r': (1.8, 10.0),
    'g': (2.9, 15.0),
    'b': (2.9, 15.0),
  };

  @override
  void addElements() {
    final anode = prop('common') == 'anode';
    for (final MapEntry(key: c, value: (vf, rs)) in _channels.entries) {
      final d = element(
        Diode(
          id,
          anode ? net('common') : net(c),
          anode ? net(c) : net('common'),
          forwardVolts: vf,
          seriesOhms: rs,
        ),
      );
      dies[c] = LedDie(this, ' ($c)', d);
    }
  }

  @override
  void start() {
    for (final die in dies.values) {
      (die.diode.anode.group ?? die.diode.cathode.group)?.onSolved((_) {
        final was = die.avg.latest;
        die.solved();
        if (die.avg.latest != was) changed();
      });
      die.solved();
    }
  }

  double brightnessOf(String c) => dies[c]!.brightness(ctx.clock.now);

  @override
  Map<String, Object?> get state {
    int v(String c) => (brightnessOf(c) * 255).round();
    final hex = [
      v('r'),
      v('g'),
      v('b'),
    ].map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return {
      'common': prop('common'),
      'r': brightnessOf('r'),
      'g': brightnessOf('g'),
      'b': brightnessOf('b'),
      'color': '#$hex',
    };
  }
}
