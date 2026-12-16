/// Values written the way parts are marked: `4k7`, `100n`, `2.2M`, `10u`.
library;

import 'dart:math';

const _exponents = {
  'p': -12,
  'n': -9,
  'u': -6,
  'µ': -6,
  'm': -3,
  'k': 3,
  'K': 3,
  'M': 6,
  'G': 9,
};

/// Reads [text] as a number with an SI prefix: `4k7` is 4700, `100n` is
/// 1e-7, `2.2M` is 2.2e6, `4R7` is 4.7, and a unit after it is ignored
/// (`220 Ohm`, `10uF`). Null when it is not a value.
num? parseSi(String text) {
  var t = text.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  // A unit after the number and prefix is dropped.
  t = t.replaceFirst(RegExp(r'(ohms?|Ohms?|Ω|F|H|V|A|Hz|W|s|lx|C|%)$'), '');
  // num.tryParse takes NaN and Infinity, which no part value is.
  final plain = num.tryParse(t);
  if (plain != null) return plain.isFinite ? plain : null;
  final m = RegExp(r'^(-?\d*)(?:\.(\d+))?([pnuµmkKMGR])(\d*)$').firstMatch(t);
  if (m == null) return null;
  final whole = m.group(1)!;
  final frac = m.group(2);
  final prefix = m.group(3)!;
  final after = m.group(4)!;
  if (whole.isEmpty || whole == '-') {
    if (frac == null && after.isEmpty) return null;
  }
  if (frac != null && after.isNotEmpty) return null;
  // The digits and a power of ten read as one decimal, so the value is a
  // single rounding however many digits there are: 4p7 is 47e-13, exactly
  // the double 4.7e-12.
  final fraction = frac ?? after;
  final digits =
      '${whole == '-'
          ? '-0'
          : whole.isEmpty
          ? '0'
          : whole}$fraction';
  final exp = (prefix == 'R' ? 0 : _exponents[prefix]!) - fraction.length;
  final v = double.parse('${digits}e$exp');
  if (!v.isFinite) return null;
  return v == v.roundToDouble() && v.abs() < 1e15 ? v.round() : v;
}

/// [value] with an SI prefix and [unit]: 4700 and `Ohm` read `4.7 kOhm`,
/// 220 reads `220 Ohm`.
String formatSi(num value, [String? unit]) {
  if (value == 0) return unit == null ? '0' : '0 $unit';
  const steps = [
    (1e9, 'G'),
    (1e6, 'M'),
    (1e3, 'k'),
    (1.0, ''),
    (1e-3, 'm'),
    (1e-6, 'u'),
    (1e-9, 'n'),
    (1e-12, 'p'),
  ];
  for (final (scale, p) in steps) {
    if (value.abs() < scale * 0.9995) continue;
    final n = value / scale;
    final digits = n.abs() >= 100 ? 0 : (n.abs() >= 10 ? 1 : 2);
    var s = n.toStringAsFixed(digits);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    if (p.isEmpty) return unit == null ? s : '$s $unit';
    return '$s $p${unit ?? ''}';
  }
  final e = value.toStringAsExponential(2);
  return unit == null ? e : '$e $unit';
}

/// [value] times [factor], kept inside [min] and [max] when given.
num scaleValue(num value, double factor, {num? min, num? max}) {
  num v = value * factor;
  if (min != null) v = v < min ? min : v;
  if (max != null) v = v > max ? max : v;
  final rounded = double.parse(v.toStringAsPrecision(3));
  return rounded == rounded.roundToDouble() && rounded.abs() < 1e15
      ? rounded.round()
      : rounded;
}

/// The step a slider for a value between [min] and [max] moves on: a
/// log scale for ranges that span decades.
bool logScale(num min, num max) => min > 0 && max / min >= 1000;

/// [t] from 0 to 1 along a slider from [min] to [max].
num sliderValue(double t, num min, num max) {
  if (logScale(min, max)) {
    final v = min * pow(max / min, t.clamp(0, 1));
    return double.parse(v.toStringAsPrecision(2));
  }
  final v = min + (max - min) * t.clamp(0, 1);
  return double.parse(v.toStringAsPrecision(3));
}

/// Where [value] sits from 0 to 1 on a slider from [min] to [max].
double sliderPosition(num value, num min, num max) {
  if (max <= min) return 0;
  if (logScale(min, max)) {
    final v = value.clamp(min, max);
    return log(v / min) / log(max / min);
  }
  return ((value - min) / (max - min)).clamp(0, 1).toDouble();
}
