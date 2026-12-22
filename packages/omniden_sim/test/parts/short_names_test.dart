/// Every part kind carries a short name for the app's tiles and bench
/// labels, kept beside its full name in the model data.
library;

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

void main() {
  final kinds = [...partKinds, placeholderKind];

  test('every part kind has a short name of its own', () {
    for (final k in kinds) {
      expect(k.short, isNotNull, reason: k.id);
      expect(k.shortName, k.short, reason: k.id);
      expect(k.shortName.trim(), isNotEmpty, reason: k.id);
    }
  });

  test('a short name is a word or two, with no brackets, and no longer '
      'than the full name', () {
    for (final k in kinds) {
      final s = k.shortName;
      expect(s.split(' ').length, lessThanOrEqualTo(2), reason: k.id);
      expect(s.length, lessThanOrEqualTo(15), reason: k.id);
      expect(s, isNot(contains('(')), reason: k.id);
      expect(s.length, lessThanOrEqualTo(k.name.length), reason: k.id);
    }
  });

  test('the short names tell the parts apart', () {
    final library = [for (final k in partKinds) k.shortName];
    expect(library.toSet(), hasLength(library.length));
  });

  test('a long name gets a shorter one', () {
    expect(partKindById['hc05']!.shortName, 'HC-05');
    expect(partKindById['hc05']!.name, 'Bluetooth serial module (HC-05)');
    expect(partKindById['bme280']!.shortName, 'BME280');
    expect(partKindById['led']!.shortName, 'LED');
  });
}
