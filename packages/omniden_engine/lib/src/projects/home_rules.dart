/// A project's behaviour requirements as rules for the home, once its board
/// has joined: "When you press btn, pin D13 is high" on the bench becomes
/// "When the board's button turns on, turn on its LED", in the engine's
/// rule format (`automation.save`), from the same pins the board was set
/// up on.
library;

import '../learn/lesson.dart';
import 'home_plan.dart';

/// The rule a requirement's [check] stands for on [device], or null when
/// the check is not a behaviour: it needs a step that presses, lets go of
/// or sets an input the board has, then a level on an output the board
/// has, after that step.
Map<String, Object?>? ruleOfCheck(
  LessonCheck check,
  HomePlan plan,
  String device, {
  required String name,
}) {
  final byPart = {for (final p in plan.pins) p.part: p};
  final byPin = {for (final p in plan.pins) p.pin.toUpperCase(): p};
  for (final step in check.steps) {
    final input = byPart[step.part];
    if (input == null || !_inputs.contains(input.mode)) continue;
    final bool to;
    switch (step.action) {
      case 'press':
        to = true;
      case 'release':
        to = false;
      case 'set':
        final v = step.value;
        to = v == true || (v is num && v != 0) || v == 'on' || v == 'high';
      default:
        continue;
    }
    final after = [
      for (final e in check.pins)
        if (e.level != null && (e.atMs ?? 0) > step.atMs) e,
    ]..sort((a, b) => a.atMs!.compareTo(b.atMs!));
    for (final e in after) {
      final output = byPin[e.pin.toUpperCase()];
      if (output == null || output.mode != 'out') continue;
      return {
        'name': name,
        'when': [
          {
            'on': '$device.${input.name}',
            'change': {'to': to},
          },
        ],
        'then': [
          {
            'do': '$device.${output.name}',
            'params': {'value': e.level},
          },
        ],
      };
    }
  }
  return null;
}

/// The pin modes a rule can start from: the digital inputs.
const _inputs = {'in', 'in_pullup'};
