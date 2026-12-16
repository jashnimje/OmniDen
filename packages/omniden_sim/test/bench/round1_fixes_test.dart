import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

Simulation _sim(String board, String parts, String nets) =>
    Simulation.load('format: 1\nboard: $board\nparts:\n$parts\nnets:\n$nets');

void main() {
  group('a part straight across the supply', () {
    test('an LED from 5V to GND draws its current and is a problem', () {
      final s = _sim('uno', '  - {id: led1, kind: led}\n', '''
  - [board.5V, led1.anode]
  - [led1.cathode, board.GND]
''');
      expect(s.part<LedModel>('led1').current, greaterThan(0.1));
      expect(s.problems.map((p) => p.code), contains('led_overcurrent'));
    });

    test('a blue LED on the ESP32 3V3 rail is a problem too', () {
      final s = _sim(
        'esp32',
        '  - {id: led1, kind: led, props: {color: blue}}\n',
        '''
  - [board.3V3, led1.anode]
  - [led1.cathode, board.GND]
''',
      );
      expect(s.part<LedModel>('led1').current, greaterThan(0.01));
    });
  });

  group('board and breadboard changes that would strand a wire', () {
    test('switching to a board without a wired pin is refused', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc);
      s.apply('wire', {'from': 'board.D13', 'to': 'a10'});
      expect(
        () => s.apply('set', {
          'part': 'board',
          'name': 'board',
          'value': 'esp32',
        }),
        throwsA(isA<BenchError>()),
      );
      expect(doc.board, 'uno');
      // The document still works.
      expect(doc.nets, returnsNormally);
      expect(doc.toCircuit, returnsNormally);
    });

    test('a switch whose wired pins all exist goes through', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc);
      s.apply('wire', {'from': 'board.D9', 'to': 'a10'});
      s.apply('set', {'part': 'board', 'name': 'board', 'value': 'nano'});
      expect(doc.board, 'nano');
    });

    test('shrinking the breadboard under a wire is refused, and the file '
        'still loads', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'full');
      final s = BenchSession(doc);
      s.apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e50'});
      s.apply('wire', {'from': 'board.D9', 'to': 'a50'});
      expect(
        () => s.apply('set', {
          'part': 'board',
          'name': 'breadboard',
          'value': 'half',
        }),
        throwsA(isA<BenchError>()),
      );
      expect(doc.breadboard, 'full');
      expect(loadCircuit(doc.toCircuit().toJsonString()).ok, isTrue);
    });
  });

  test('a nets-only circuit keeps its rails setting', () {
    final c = loadCircuit('''
format: 1
board: uno
layout: {breadboard: full, rails: continuous}
parts:
  - {id: r1, kind: resistor, props: {ohms: 220}}
nets:
  - [board.D9, r1.a]
  - [r1.b, board.GND]
''');
    expect(c.ok, isTrue, reason: '${c.errors}');
    final doc = layoutFromNets(c.circuit!);
    expect(doc.rails, 'continuous');
    expect(doc.toCircuit().layout?.rails, 'continuous');
  });

  group('values', () {
    test('NaN and Infinity are not values', () {
      expect(parseSi('NaN'), isNull);
      expect(parseSi('Infinity'), isNull);
      expect(parseSi('-Infinity'), isNull);
    });

    test('a property refuses a value that is not finite', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc);
      s.apply('add', {'kind': 'resistor', 'part': 'r1'});
      expect(
        () =>
            s.apply('set', {'part': 'r1', 'name': 'ohms', 'value': double.nan}),
        throwsA(isA<BenchError>()),
      );
      expect(doc.toCircuit().toJsonString, returnsNormally);
    });

    test('sub-unit prefixes read exactly', () {
      expect(parseSi('100n'), 1e-7);
      expect(parseSi('10uF'), 1e-5);
      expect(parseSi('4p7'), 4.7e-12);
    });
  });

  group('edit arguments', () {
    test('a part turned by anything but a right angle is refused', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc);
      expect(
        () => s.apply('add', {
          'kind': 'servo',
          'part': 's1',
          'at': [-10, 40],
          'rot': 45,
        }),
        throwsA(isA<BenchError>()),
      );
      s.apply('add', {
        'kind': 'servo',
        'part': 's1',
        'at': [-10, 40],
        'rot': 450,
      });
      expect(doc.part('s1')!.rot, 90);
      expect(loadCircuit(doc.toCircuit().toJsonString()).ok, isTrue);
    });

    test('deleting the same part twice in one edit deletes it once', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc);
      s.apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e10'});
      s.apply('delete', {
        'parts': ['led1', 'led1'],
      });
      expect(doc.part('led1'), isNull);
      s.undo();
      expect(doc.part('led1'), isNotNull);
    });
  });
}
