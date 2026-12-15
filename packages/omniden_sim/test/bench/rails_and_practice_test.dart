import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

BenchDoc _doc({String breadboard = 'half', String? rails}) =>
    BenchDoc(board: 'uno', breadboard: breadboard, rails: rails);

List<String> _codes(BenchDoc d) => [for (final n in wiringNotes(d)) n.code];

void main() {
  group('the rail split is a property of the breadboard', () {
    test('half rails run end to end; full rails split unless the file says '
        'continuous', () {
      expect(const Breadboard('half').split, isFalse);
      expect(const Breadboard('half', rails: 'split').split, isFalse);
      expect(const Breadboard('full').split, isTrue);
      expect(const Breadboard('full').stripOf('w32'), 'w2');
      const whole = Breadboard('full', rails: 'continuous');
      expect(whole.split, isFalse);
      expect(whole.stripOf('w1'), whole.stripOf('w63'));
      expect(whole.holesOf('w'), hasLength(63));
    });

    test('a continuous full board joins the two halves of a rail', () {
      final doc = _doc(breadboard: 'full', rails: 'continuous');
      BenchSession(doc)
        ..apply('wire', {'from': 'board.D4', 'to': 'w10'})
        ..apply('wire', {'from': 'board.D5', 'to': 'w40'});
      expect(doc.nets().single.pins.join(' '), 'board.D4 board.D5');
    });

    test('the file keeps rails, and reads back as it wrote', () {
      final doc = _doc(breadboard: 'full', rails: 'continuous');
      final c = doc.toCircuit();
      expect(c.layout!.rails, 'continuous');
      final load = loadCircuit(c.toJsonString());
      expect(load.issues, isEmpty);
      expect(load.circuit!.layout!.rails, 'continuous');
      expect(benchFromCircuit(load.circuit!).rails, 'continuous');
      final bad = loadCircuit(
        'format: 1\nboard: uno\nlayout: {breadboard: full, rails: zigzag}\n',
      );
      expect(bad.errors.single.path, 'layout.rails');
    });

    test('the rails change as an edit undo takes back', () {
      final doc = _doc(breadboard: 'full');
      final s = BenchSession(doc);
      s.apply('set', {'part': 'board', 'name': 'rails', 'value': 'continuous'});
      expect(doc.bb.split, isFalse);
      s.undo();
      expect(doc.bb.split, isTrue);
      expect(
        () => s.apply('set', {'part': 'board', 'name': 'rails', 'value': 'x'}),
        throwsA(isA<BenchError>()),
      );
    });
  });

  group('what is joined', () {
    test('a hole lights its strip, and a net lights every strip on it', () {
      final doc = _doc();
      BenchSession(doc)
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e10'})
        ..apply('wire', {'from': 'a10', 'to': 'f20'});
      expect(doc.holesJoinedTo(const HoleEnd('j3')), {
        'f3',
        'g3',
        'h3',
        'i3',
        'j3',
      });
      final lit = doc.holesJoinedTo(const PinEnd('led1', 'anode'));
      expect(lit, containsAll(['a10', 'e10', 'f20', 'j20']));
      // The channel joins nothing across it.
      expect(lit, isNot(contains('f10')));
      expect(lit, isNot(contains('e11')));
      final nets = doc.holeNets();
      expect(nets['a10'], nets['j20']);
      expect(nets['a11'], isNot(nets['a10']));
    });
  });

  group('wiring notes', () {
    test('power left on one side of an unbridged split is a warning', () {
      final doc = _doc(breadboard: 'full');
      BenchSession(doc)
        ..apply('wire', {'from': 'board.5V', 'to': 'w5'})
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e40'})
        ..apply('wire', {'from': 'w40', 'to': 'a40'});
      final notes = wiringNotes(doc);
      expect(notes.first.code, 'split_rail');
      expect(notes.first.warning, isTrue);
      expect(notes.first.message, contains('LED 1'));
      expect(notes.first.lesson, railsLesson);
      // A wire across the gap bridges it.
      BenchSession(doc).apply('wire', {'from': 'w30', 'to': 'w33'});
      expect(_codes(doc), isNot(contains('split_rail')));
      // The same drawing on continuous rails needs no bridge.
      final whole = _doc(breadboard: 'full', rails: 'continuous');
      BenchSession(whole)
        ..apply('wire', {'from': 'board.5V', 'to': 'w5'})
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e40'})
        ..apply('wire', {'from': 'w40', 'to': 'a40'});
      expect(_codes(whole), isNot(contains('split_rail')));
    });

    test('ground on red and the supply on blue', () {
      final doc = _doc();
      BenchSession(doc)
        ..apply('wire', {'from': 'board.GND', 'to': 'w3', 'color': 'black'})
        ..apply('wire', {'from': 'board.5V', 'to': 'x3', 'color': 'red'});
      expect(_codes(doc), containsAll(['ground_on_plus', 'power_on_minus']));
      for (final n in wiringNotes(doc)) {
        expect(n.warning, isFalse);
        expect(n.reason, isNotEmpty);
        expect(n.lesson, practiceLesson);
      }
    });

    test('both + rails used but not joined, and joined', () {
      final doc = _doc();
      final s = BenchSession(doc)
        ..apply('wire', {'from': 'board.5V', 'to': 'w3', 'color': 'red'})
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'f20'})
        ..apply('wire', {'from': 'z20', 'to': 'j20'});
      expect(_codes(doc), contains('rails_not_joined'));
      s.apply('wire', {'from': 'w1', 'to': 'z1', 'color': 'red'});
      expect(_codes(doc), isNot(contains('rails_not_joined')));
    });

    test('5 V and 3.3 V on one pair of rails', () {
      final doc = _doc();
      BenchSession(doc)
        ..apply('wire', {'from': 'board.5V', 'to': 'w3', 'color': 'red'})
        ..apply('wire', {'from': 'board.3.3V', 'to': 'x3', 'color': 'red'});
      expect(_codes(doc), contains('mixed_supplies'));
    });

    test('a red wire on ground and a black wire on the supply', () {
      final doc = _doc();
      BenchSession(doc)
        ..apply('wire', {'from': 'board.GND', 'to': 'a5', 'color': 'red'})
        ..apply('wire', {'from': 'board.5V', 'to': 'a9', 'color': 'black'});
      final notes = [
        for (final n in wiringNotes(doc))
          if (n.code == 'wire_colour') n.message,
      ];
      expect(notes, [
        'A red wire carries ground.',
        'A black wire carries the supply.',
      ]);
    });

    test('a powered part with no ground', () {
      final doc = _doc();
      final s = BenchSession(doc)
        ..apply('add', {'kind': 'dht22', 'part': 'dht', 'hole': 'e10'})
        ..apply('wire', {'from': 'board.5V', 'to': 'a10', 'color': 'red'});
      final note = wiringNotes(doc).firstWhere((n) => n.code == 'no_ground');
      expect(
        note.message,
        startsWith('DHT22 temperature and humidity sensor is powered'),
      );
      s.apply('wire', {'from': 'board.GND', 'to': 'a12', 'color': 'black'});
      expect(_codes(doc), isNot(contains('no_ground')));
    });

    test('a tidy circuit earns no notes', () {
      final doc = _doc();
      BenchSession(doc)
        ..apply('wire', {'from': 'board.5V', 'to': 'w3', 'color': 'red'})
        ..apply('wire', {'from': 'board.GND', 'to': 'x3', 'color': 'black'})
        ..apply('add', {'kind': 'dht22', 'part': 'dht', 'hole': 'e10'})
        ..apply('wire', {'from': 'w10', 'to': 'a10', 'color': 'red'})
        ..apply('wire', {'from': 'x12', 'to': 'a12', 'color': 'black'});
      expect(wiringNotes(doc), isEmpty);
    });
  });
}
