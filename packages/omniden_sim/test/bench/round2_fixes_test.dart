import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

void main() {
  group('parseSi', () {
    test('reads many digits and large prefixes as one decimal, never '
        'wrapping or throwing', () {
      expect(parseSi('1.0000001p'), closeTo(1.0000001e-12, 1e-24));
      expect(parseSi('1.2345678p'), closeTo(1.2345678e-12, 1e-24));
      expect(parseSi('10000000000G'), 1e19);
      expect(parseSi('20000000000G'), 2e19);
      expect(parseSi('1.00000000000000000001k'), closeTo(1000, 1e-9));
      expect(
        parseSi('12345678901234567890k'),
        closeTo(1.2345678901234568e22, 1e8),
      );
    });

    test('keeps the exact values it read before', () {
      expect(parseSi('4k7'), 4700);
      expect(parseSi('4p7'), 4.7e-12);
      expect(parseSi('100n'), 1e-7);
      expect(parseSi('-2.2k'), -2200);
      expect(parseSi('1R5'), 1.5);
      expect(parseSi('k'), isNull);
    });
  });

  group('undoing an edit to the document\'s fields', () {
    test('puts back only the fields it changed', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half', title: 'First');
      final s = BenchSession(doc);
      s.apply('set', {'part': 'board', 'name': 'breadboard', 'value': 'full'});
      // A change made outside the history, as a rename makes it.
      doc.title = 'Second';
      s.undo();
      expect(doc.breadboard, 'half');
      expect(doc.title, 'Second');
      s.redo();
      expect(doc.breadboard, 'full');
      expect(doc.title, 'Second');
    });

    test('a title the edit set and one it cleared both undo exactly', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc);
      s.apply('set', {'part': 'board', 'name': 'title', 'value': 'Mine'});
      expect(doc.title, 'Mine');
      s.undo();
      expect(doc.title, isNull);
      s.redo();
      expect(doc.title, 'Mine');
    });
  });
}
