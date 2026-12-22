@Timeout(Duration(minutes: 5))
library;

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:test/test.dart';

import '../../learn/interp_compare_test.dart' show difference, knownMismatches;

/// Where a pin's history on the interpreter differs from the chip model's
/// for a shipped Uno lesson, with why. A pin that starts to agree must come
/// off this list, and a new difference fails until it is added with its
/// reason.
const knownPinDifferences = <String, String>{
  'uno-20 D11':
      'the interpreter\'s SPI library lets go of MOSI after a transfer, so '
      'it ends floating where the chip model keeps driving it low',
};

/// How far two change counts may be apart and still agree: the two
/// targets stop at the same simulated time but run their loops at their
/// own pace, so a pin toggling every few milliseconds lands a few edges
/// apart.
bool _close(int a, int b) =>
    (a - b).abs() <= (a > b ? a : b) * 0.03 || (a - b).abs() <= 2;

/// The same program on both simulator targets of the one board that has
/// both, the Uno: every shipped lesson's compiled program on the chip
/// model and its sketch on the interpreter, through the session code, must
/// pass or fail its check alike, print the same serial output and move its
/// wired pins alike.
void main() {
  final lessons = [
    for (final l in builtInLessons.lessons)
      if (l.board == 'uno' && l.hex != null && l.simulates) l,
  ];

  test('there are Uno lessons to compare', () {
    expect(lessons.length, greaterThan(20));
  });

  for (final l in lessons) {
    test('${l.id} runs alike on sim.chip and sim.interp', () async {
      final chip = SessionSpec.resolve(
        circuit: l.circuit,
        hex: l.hex,
        sketch: l.sketch,
        target: SessionTarget.chip,
      );
      final interp = SessionSpec.resolve(
        circuit: l.circuit,
        hex: l.hex,
        sketch: l.sketch,
        target: SessionTarget.interp,
      );
      expect(chip.fidelity, 'cycle');
      expect(interp.fidelity, 'source');
      final a = await runSessionFor(chip, ms: 2000);
      final b = await runSessionFor(interp, ms: 2000);
      expect(a['runs_on'], isNot(b['runs_on']));
      final mismatch = knownMismatches[l.id];
      final serial = difference('${a['serial']}', '${b['serial']}');
      if (mismatch == null) {
        expect(serial, isNull, reason: '${l.id} serial');
        final ca = runCheckOnSpec(l.check, chip);
        final cb = runCheckOnSpec(l.check, interp);
        expect(cb.passed, ca.passed, reason: '${l.id} check');
      } else {
        expect(serial, isNotNull, reason: '${l.id} now matches: $mismatch');
      }
      final pa = (a['pins'] as Map).cast<String, Object?>();
      final pb = (b['pins'] as Map).cast<String, Object?>();
      expect(pb.keys.toSet(), pa.keys.toSet());
      for (final pin in pa.keys) {
        final x = pa[pin]! as Map, y = pb[pin]! as Map;
        final changes = x['changes'] as int, theirs = y['changes'] as int;
        // A pin toggling fast ends at whichever level the last edge left
        // it, which differs by a few microseconds between the two.
        final fast = changes > 50;
        final agrees =
            _close(changes, theirs) && (fast || x['level'] == y['level']);
        final known = knownPinDifferences['${l.id} $pin'];
        if (known == null) {
          expect(
            agrees,
            isTrue,
            reason:
                '${l.id} $pin: chip $changes changes ending ${x['level']}, '
                'interpreter $theirs ending ${y['level']}',
          );
        } else {
          expect(agrees, isFalse, reason: '${l.id} $pin now agrees: $known');
        }
      }
    });
  }
}
