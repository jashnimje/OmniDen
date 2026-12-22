/// A requirement's check written as one plain sentence, the way the
/// project's Tests page and `omni project tests` show it: "When you press
/// btn at 500 ms, pin D5 is high at 1000 ms".
library;

import '../learn/lesson.dart';

String _range(num? min, num? max, String unit) {
  // To two places at most, so 0.4 times 100 reads 40.
  String n(num v) {
    final r = (v * 100).round() / 100;
    return r == r.roundToDouble() ? '${r.toInt()}' : '$r';
  }

  final u = unit.isEmpty ? '' : ' $unit';
  if (min != null && max != null) {
    return min == max ? '${n(min)}$u' : '${n(min)} to ${n(max)}$u';
  }
  if (min != null) return 'at least ${n(min)}$u';
  if (max != null) return 'at most ${n(max)}$u';
  return 'any value';
}

String _quoted(String s) => '"$s"';

String _pin(PinExpect p) {
  final window = p.fromMs != null && p.toMs != null
      ? ' from ${p.fromMs} to ${p.toMs} ms'
      : '';
  if (p.level != null) {
    return 'pin ${p.pin} is ${p.level! ? 'high' : 'low'}'
        '${p.atMs == null ? '' : ' at ${p.atMs} ms'}';
  }
  if (p.edges case (final a, final b)) {
    return 'pin ${p.pin} goes high ${_range(a, b, 'times')}$window';
  }
  if (p.duty case (final a, final b)) {
    // The duty is a share from 0 to 1, said as a percentage.
    return 'pin ${p.pin} is high ${_range(a * 100, b * 100, '%')} of the '
        'time$window';
  }
  if (p.hz case (final a, final b)) {
    return 'pin ${p.pin} switches at ${_range(a, b, 'Hz')}$window';
  }
  return 'pin ${p.pin} behaves';
}

/// [check] as one sentence. The steps it takes lead, then what must hold.
String checkWords(LessonCheck check) {
  final steps = [
    for (final s in check.steps)
      if (s.action != 'fetch' || check.kind != 'web')
        '${s.words} at ${s.atMs} ms',
  ];
  final lead = steps.isEmpty ? '' : 'When you ${steps.join(', then ')}, ';
  final String what;
  switch (check.kind) {
    case 'serial':
      what = check.lines.length == 1
          ? 'it prints ${_quoted(check.lines.single)}'
          : 'it prints ${check.lines.map(_quoted).join(', then ')}';
    case 'plot':
      final n = check.samples;
      what =
          '${check.value} stays ${_range(check.min, check.max, '')}'
          '${n > 1 ? ' for $n readings' : ''}';
    case 'meter':
      what = check.measure == 'volts'
          ? 'the meter reads ${_range(check.min, check.max, 'V')} between '
                '${check.between?.join(' and ')}'
          : 'the current through ${check.through} is '
                '${_range(check.min, check.max, 'mA')}';
    case 'pin':
      what = check.pins.map(_pin).join(', and ');
    case 'web':
      what =
          'the page at ${check.url} answers ${check.status}'
          '${check.contains.isEmpty ? '' : ' and holds ${check.contains.map(_quoted).join(' and ')}'}';
    case 'mqtt':
      what = check.contains.isEmpty
          ? 'it publishes on ${check.topic}'
          : 'it publishes ${check.contains.map(_quoted).join(', then ')} on '
                '${check.topic}';
    case 'display':
      what = '${check.part} shows ${check.contains.map(_quoted).join(' and ')}';
    default:
      what = check.prompt ?? 'you tick it when it works';
  }
  final sentence = '$lead$what';
  return sentence.isEmpty
      ? sentence
      : '${sentence[0].toUpperCase()}${sentence.substring(1)}';
}

/// [check] in the lesson file's own format, which `readCheck` reads back:
/// each step keyed by its action (`press: btn`), where
/// `LessonCheck.toJson` names the action in a field of its own.
Map<String, Object?> checkSourceJson(LessonCheck check) => {
  ...check.toJson(),
  if (check.steps.isNotEmpty)
    'steps': [
      for (final s in check.steps)
        {
          'at_ms': s.atMs,
          ...switch (s.action) {
            'press' || 'release' => {s.action: s.part},
            'send' || 'fetch' => {s.action: s.text},
            'set' => {'set': s.part, 'control': s.control, 'value': s.value},
            'publish' => {'publish': s.part, 'value': s.text},
            _ => {'reset': true},
          },
        },
    ],
};
