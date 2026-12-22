// Moving a wire's end or the whole wire as one edit with an exact undo,
// and what a wire would join, worked out before it lands.
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

BenchSession _bench() {
  final s = BenchSession(BenchDoc(board: 'uno', breadboard: 'half'));
  s.apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e10'});
  s.apply('wire', {
    'from': 'board.D9',
    'to': 'a10',
    'bends': [
      [-3, 10],
    ],
  });
  return s;
}

void main() {
  group('moving a wire', () {
    test('an end goes to a free hole in one edit, keeping its id, colour and '
        'bends, and undo puts it back', () {
      final s = _bench();
      final before = s.doc.wires.single.toState();
      final e = s.apply('wire', {'wire': 'w1', 'to': 'b20'});
      expect(e.command, 'reroute');
      final w = s.doc.wires.single;
      expect(w.id, 'w1');
      expect(w.to, const HoleEnd('b20'));
      expect(w.from, const BoardEnd('D9'));
      expect(w.color, before['color']);
      expect(w.bends, [const GridPoint(-3, 10)]);
      s.undo();
      expect(s.doc.wires.single.toState(), before);
      s.redo();
      expect(s.doc.wires.single.to, const HoleEnd('b20'));
    });

    test('an end may stay in its own hole, never goes into a taken one, and '
        'a refused move changes nothing', () {
      final s = _bench();
      s.apply('wire', {'from': 'board.GND', 'to': 'a12'});
      final e = s.apply('wire', {'wire': 'w1', 'to': 'a10'});
      expect(e.changes, isEmpty);
      final before = s.doc.toState();
      expect(
        () => s.apply('wire', {'wire': 'w1', 'to': 'a12'}),
        throwsA(isA<BenchError>()),
      );
      expect(
        () => s.apply('wire', {'wire': 'w1', 'to': 'board.D9'}),
        throwsA(isA<BenchError>()),
      );
      expect(s.doc.toState(), before);
    });

    test('the whole wire moves its hole ends and bends together', () {
      final s = BenchSession(BenchDoc(board: 'uno', breadboard: 'half'));
      s.apply('wire', {
        'from': 'a10',
        'to': 'a14',
        'bends': [
          [3, 12],
        ],
      });
      s.apply('wire', {
        'wire': 'w1',
        'from': 'a11',
        'to': 'a15',
        'bends': [
          [3, 13],
        ],
      });
      final w = s.doc.wires.single;
      expect([w.from, w.to], const [HoleEnd('a11'), HoleEnd('a15')]);
      expect(w.bends, [const GridPoint(3, 13)]);
      s.undo();
      expect(s.doc.wires.single.from, const HoleEnd('a10'));
    });
  });

  group('previewWire', () {
    test('says what a wire would join', () {
      final s = _bench();
      final p = previewWire(s.doc, const BoardEnd('D10'), const HoleEnd('c10'));
      expect(
        p.joins.map((j) => '$j'),
        containsAll(['board.D10', 'led1.anode']),
      );
      expect(p.warning, isNotNull, reason: 'D9 is on that strip already');
      expect(p.short, isFalse);
    });

    test('warns before a supply meets ground, and not for a plain join', () {
      final s = BenchSession(BenchDoc(board: 'uno', breadboard: 'half'));
      s.apply('wire', {'from': 'board.5V', 'to': 'a5'});
      final short = previewWire(
        s.doc,
        const BoardEnd('GND'),
        const HoleEnd('b5'),
      );
      expect(short.short, isTrue);
      expect(short.warning, 'This joins 5V to GND, a short.');
      final plain = previewWire(
        s.doc,
        const BoardEnd('D9'),
        const HoleEnd('b8'),
      );
      expect(plain.warning, isNull);
      expect(plain.short, isFalse);
    });

    test('a moved end is judged without the wire it moves', () {
      final s = BenchSession(BenchDoc(board: 'uno', breadboard: 'half'));
      s.apply('wire', {'from': 'board.5V', 'to': 'a5'});
      s.apply('wire', {'from': 'board.GND', 'to': 'a9'});
      // Moving the ground wire's hole end from a9 into the 5 V strip.
      final p = previewWire(
        s.doc,
        const BoardEnd('GND'),
        const HoleEnd('c5'),
        replacing: 'w2',
      );
      expect(p.short, isTrue);
      final away = previewWire(
        s.doc,
        const BoardEnd('GND'),
        const HoleEnd('c20'),
        replacing: 'w2',
      );
      expect(away.short, isFalse);
    });
  });

  test('a one-pin part, a touch pad, seats in its hole and reads back from '
      'the file', () {
    final s = BenchSession(BenchDoc(board: 'uno', breadboard: 'half'));
    s.apply('add', {'kind': 'touch_pad', 'part': 'pad1', 'hole': 'c12'});
    expect(s.doc.seatsOf(s.doc.part('pad1')!), {'pad': 'c12'});
    final text = s.doc.toCircuit().toJsonString();
    final back = benchFromCircuit(loadCircuit(text).orThrow);
    expect(back.seatsOf(back.part('pad1')!), {'pad': 'c12'});
  });
}
