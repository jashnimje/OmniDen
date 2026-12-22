// Layers: hidden, locked, disabled and groups on the bench document, each
// an edit with an exact undo, kept through the circuit file, and a
// disabled item out of the nets and the run.
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// D9 through a resistor to an LED, and the LED to ground.
BenchSession _led() {
  final s = BenchSession(BenchDoc(board: 'uno', breadboard: 'half'));
  s.apply('add', {'kind': 'resistor', 'part': 'r1', 'hole': 'e10'});
  s.apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e16'});
  final r = s.doc.seatsOf(s.doc.part('r1')!);
  final led = s.doc.seatsOf(s.doc.part('led1')!);
  // A hole in the same strip as [hole], across the row.
  String beside(String hole) =>
      '${'abcde'.contains(hole[0]) ? 'a' : 'j'}${hole.substring(1)}';
  s.apply('wire', {'from': 'board.D9', 'to': beside(r['a']!)});
  s.apply('wire', {'from': beside(r['b']!), 'to': beside(led['anode']!)});
  s.apply('wire', {'from': beside(led['cathode']!), 'to': 'board.GND'});
  return s;
}

bool _joined(BenchDoc d, String a, String b) =>
    d.pinsJoinedTo(WireEnd.parse(a)).any((p) => '$p' == b);

void main() {
  test('hide, lock and disable set their flag on parts, wires, the board '
      'and the breadboard, and undo puts each back', () {
    final s = _led();
    final before = s.doc.toState();
    s.apply('hide', {
      'items': ['r1', 'w2', 'board', 'breadboard'],
    });
    expect(s.doc.part('r1')!.layer.hidden, isTrue);
    expect(s.doc.wire('w2')!.layer.hidden, isTrue);
    expect(s.doc.boardLayer.hidden, isTrue);
    expect(s.doc.breadboardLayer.hidden, isTrue);
    s.apply('lock', {
      'items': ['board'],
    });
    s.apply('disable', {
      'items': ['w1'],
    });
    expect(s.doc.wire('w1')!.layer.disabled, isTrue);
    s.undo();
    s.undo();
    s.undo();
    expect(s.doc.toState(), before);
    s.redo();
    s.apply('unhide', {
      'items': ['r1'],
    });
    expect(s.doc.part('r1')!.layer.hidden, isFalse);
    expect(
      () => s.apply('disable', {
        'items': ['board'],
      }),
      throwsA(isA<BenchError>()),
    );
  });

  test('a locked item refuses moves, turns and rewiring, and unlocked it '
      'moves again', () {
    final s = _led();
    s.apply('lock', {
      'items': ['r1', 'w1', 'board'],
    });
    for (final (cmd, args) in [
      ('move', {'part': 'r1', 'dx': 0, 'dy': 1}),
      ('move', {'part': 'board', 'dx': 1, 'dy': 0}),
      ('rotate', {'part': 'r1'}),
      ('flip', {'part': 'r1'}),
      ('wire', {'wire': 'w1', 'to': 'b25'}),
      (
        'bend',
        {
          'wire': 'w1',
          'bends': [
            [1, 1],
          ],
        },
      ),
    ]) {
      expect(
        () => s.apply(cmd, args),
        throwsA(
          isA<BenchError>().having(
            (e) => e.message,
            'message',
            contains('locked'),
          ),
        ),
        reason: cmd,
      );
    }
    s.apply('unlock', {
      'items': ['r1'],
    });
    final at = s.doc.part('r1')!.at;
    s.apply('move', {'part': 'r1', 'dx': 0, 'dy': 1});
    expect(s.doc.part('r1')!.at, isNot(at));
  });

  test('a disabled part or wire joins nothing, drops out of the nets and the '
      'run, and stays in the document and the file', () {
    final s = _led();
    expect(_joined(s.doc, 'board.D9', 'r1.a'), isTrue);
    expect(_joined(s.doc, 'led1.anode', 'r1.b'), isTrue);
    s.apply('disable', {
      'items': ['r1'],
    });
    expect(_joined(s.doc, 'board.D9', 'r1.a'), isFalse);
    expect(_joined(s.doc, 'led1.anode', 'r1.b'), isFalse);
    expect(
      s.doc.nets().expand((n) => n.pins).map((p) => p.owner),
      isNot(contains('r1')),
    );
    final c = s.doc.toCircuit();
    expect(c.part('r1')!.layering.disabled, isTrue);
    expect(c.live.part('r1'), isNull);
    expect(c.live.part('led1'), isNotNull);
    expect(validateCircuit(c.live).where((i) => i.isError), isEmpty);

    s.apply('enable', {
      'items': ['r1'],
    });
    s.apply('disable', {
      'items': ['w3'],
    });
    expect(_joined(s.doc, 'led1.cathode', 'board.GND'), isFalse);
    expect(
      s.doc.toCircuit().live.wires!.map((w) => w.id),
      isNot(contains('w3')),
    );
  });

  test('every layer key survives the circuit file', () {
    final s = _led();
    s.apply('hide', {
      'items': ['w2', 'breadboard'],
    });
    s.apply('lock', {
      'items': ['board', 'led1'],
    });
    s.apply('disable', {
      'items': ['r1'],
    });
    s.apply('group', {
      'items': ['r1', 'led1'],
      'name': 'indicator',
    });
    s.apply('set', {'part': 'w2', 'name': 'label', 'value': 'to the LED'});
    final text = s.doc.toCircuit().toJsonString();
    final back = benchFromCircuit(loadCircuit(text).orThrow);
    expect(back.toState(), s.doc.toState());
  });

  test('a group moves together by name, ungroups, and order moves an item in '
      'the drawing with an exact undo', () {
    final s = _led();
    s.apply('group', {
      'items': ['r1', 'led1'],
    });
    expect(s.doc.groupMembers('group1'), ['r1', 'led1']);
    s.apply('hide', {
      'items': ['group1'],
    });
    expect(s.doc.part('led1')!.layer.hidden, isTrue);
    expect(s.doc.part('r1')!.layer.hidden, isTrue);
    s.apply('ungroup', {
      'items': ['group1'],
    });
    expect(s.doc.groupMembers('group1'), isEmpty);

    final ids = [for (final p in s.doc.parts) p.id];
    s.apply('order', {'item': 'r1', 'to': 'front'});
    expect([for (final p in s.doc.parts) p.id], ['led1', 'r1']);
    s.undo();
    expect([for (final p in s.doc.parts) p.id], ids);
    s.apply('order', {'item': 'w3', 'to': 0});
    expect(s.doc.wires.first.id, 'w3');
    expect(
      () => s.apply('order', {'item': 'r1', 'to': 'sideways'}),
      throwsA(isA<BenchError>()),
    );
  });
}
