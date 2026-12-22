import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// Every circuit file the lessons and samples ship.
List<File> shippedCircuits() => [
  for (final dir in ['../../lessons', '../omniden_app/assets/samples'])
    ...Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('circuit.yaml')),
]..sort((a, b) => a.path.compareTo(b.path));

String groupsOf(Circuit c) => (connectivityOf(
  c,
).map((g) => (g.toList()..sort()).join(' ')).toList()..sort()).join('\n');

BenchDoc empty({String breadboard = 'half'}) =>
    BenchDoc(board: 'uno', breadboard: breadboard);

void main() {
  group('nets from the drawing', () {
    test('a wire joins its two ends, and a strip joins what sits in it', () {
      final doc = empty();
      final s = BenchSession(doc);
      // An LED with its anode in e10 and its cathode in e11.
      s.apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e10'});
      expect(doc.seatsOf(doc.part('led1')!), {
        'anode': 'e10',
        'cathode': 'e11',
      });
      s.apply('wire', {'from': 'board.D9', 'to': 'c10'});
      s.apply('wire', {'from': 'a11', 'to': 'board.GND'});
      expect(
        groupsOf(doc.toCircuit()),
        'b:gpio:9 p:led1.anode\nb:rail:ground p:led1.cathode',
      );
    });

    test('pins in one strip are joined without any wire', () {
      final doc = empty();
      final s = BenchSession(doc)
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e10'})
        ..apply('add', {'kind': 'led', 'part': 'led2', 'hole': 'b10'});
      expect(s.canUndo, isTrue);
      expect(
        [for (final n in doc.nets()) n.pins.join(' ')],
        ['led1.anode led2.anode', 'led1.cathode led2.cathode'],
      );
    });

    test('the two halves of a column are separate strips, and so are the '
        'two halves of a full board\'s rail', () {
      final doc = empty(breadboard: 'full');
      BenchSession(doc)
        ..apply('wire', {'from': 'board.D2', 'to': 'e5'})
        ..apply('wire', {'from': 'board.D3', 'to': 'f5'})
        ..apply('wire', {'from': 'board.D4', 'to': 'w10'})
        ..apply('wire', {'from': 'board.D5', 'to': 'w40'})
        ..apply('wire', {'from': 'board.D6', 'to': 'w20'});
      final groups = groupsOf(doc.toCircuit());
      expect(groups, isNot(contains('b:gpio:2 b:gpio:3')));
      expect(groups, contains('b:gpio:4 b:gpio:6'));
      expect(groups, isNot(contains('b:gpio:5')));
      expect(Breadboard('full').stripOf('w31'), 'w1');
      expect(Breadboard('full').stripOf('w32'), 'w2');
      expect(Breadboard('half').stripOf('w30'), 'w');
    });

    test('a near miss gives no connection', () {
      final doc = empty();
      final s = BenchSession(doc);
      // The LED's cathode lands in the channel between e and f: no hole.
      s.apply('add', {
        'kind': 'led',
        'part': 'led1',
        'hole': 'e10',
        'orient': 'down',
      });
      expect(doc.seatsOf(doc.part('led1')!), {'anode': 'e10', 'cathode': null});
      expect(doc.pinStates['led1.cathode'], PinState.open);
      expect(doc.pinStates['led1.anode'], PinState.seated);
      // A wire into the next column's strip joins nothing of the LED's.
      s.apply('wire', {'from': 'board.GND', 'to': 'a11'});
      expect(doc.nets(), isEmpty);
      // A second lead pushed into a held hole is not in it.
      s.apply('add', {
        'kind': 'resistor',
        'part': 'r1',
        'at': [7, 9],
      });
      expect(doc.pinStates['r1.a'], PinState.clash);
      expect(groupsOf(doc.toCircuit()), isNot(contains('r1.a')));
      expect(
        () => s.apply('wire', {'from': 'board.D9', 'to': 'e10'}),
        throwsA(isA<BenchError>()),
      );
    });

    test('a wire to a part pin off the breadboard joins it directly', () {
      final doc = empty();
      BenchSession(doc)
        ..apply('add', {
          'kind': 'servo',
          'part': 's1',
          'at': [0, 40],
        })
        ..apply('wire', {'from': 'board.D9', 'to': 's1.signal'})
        ..apply('wire', {'from': 'board.5V', 'to': 's1.vcc'});
      expect(
        groupsOf(doc.toCircuit()),
        'b:gpio:9 p:s1.signal\nb:rail:fiveVolt p:s1.vcc',
      );
      expect(doc.pinStates['s1.gnd'], PinState.open);
      expect(doc.pinStates['s1.vcc'], PinState.wired);
    });
  });

  group('the file', () {
    test('every lesson and sample lays out with exactly its own nets, and '
        'round-trips with the same nets and the same document', () {
      final files = shippedCircuits();
      expect(files.length, greaterThan(70));
      for (final f in files) {
        final text = f.readAsStringSync();
        final load = loadCircuit(text);
        expect(load.ok, isTrue, reason: '${f.path}: ${load.errors}');
        final original = load.circuit!;
        final doc = benchFromCircuit(original);
        final saved = doc.toCircuit();
        expect(groupsOf(saved), groupsOf(original), reason: f.path);
        // Every part pin the file wires is seated or wired, never open.
        final states = doc.pinStates;
        for (final n in original.nets) {
          for (final p in n.pins.where((p) => !p.isBoard)) {
            final kind = partKindById[original.part(p.owner)!.kind]!;
            final key = '${p.owner}.${kind.pin(p.pin)!.name}';
            expect(states[key], isNot(PinState.open), reason: '${f.path} $key');
          }
        }
        // Save, load, save again: the same text and the same nets.
        final again = loadCircuit(saved.toJsonString());
        expect(
          again.issues.where((i) => i.isError),
          isEmpty,
          reason: '${f.path}: ${again.issues}',
        );
        expect(
          again.issues.where((i) => i.path == 'nets'),
          isEmpty,
          reason: f.path,
        );
        expect(groupsOf(again.circuit!), groupsOf(original), reason: f.path);
        final doc2 = benchFromCircuit(again.circuit!);
        expect(
          jsonEncode(doc2.toState()),
          jsonEncode(doc.toState()),
          reason: f.path,
        );
        expect(doc2.toCircuit().toJsonString(), saved.toJsonString());
      }
    });

    test('a one-pin part is never turned, so it reads back the same', () {
      final load = loadCircuit('''
format: 1
board: esp32
parts:
  - {id: pad, kind: touch_pad, place: {hole: a5}}
  - {id: pad2, kind: touch_pad}
nets:
  - [pad.pad, board.IO4]
  - [pad2.pad, board.IO27]
''');
      expect(load.ok, isTrue, reason: '${load.errors}');
      final doc = benchFromCircuit(load.circuit!);
      final pad = doc.parts.firstWhere((p) => p.id == 'pad');
      final pad2 = doc.parts.firstWhere((p) => p.id == 'pad2');
      // Where its hint says, and the other in the next free strip.
      expect(pad.pins['pad'], doc.bb.point('a5'));
      expect([pad.rot, pad2.rot], [0, 0]);
      final again = benchFromCircuit(
        loadCircuit(doc.toCircuit().toJsonString()).circuit!,
      );
      expect(jsonEncode(again.toState()), jsonEncode(doc.toState()));
    });

    test('a workbench file says format 1 and keeps the new keys', () {
      final doc = empty();
      BenchSession(doc)
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e14'})
        ..apply('add', {
          'kind': 'servo',
          'part': 's1',
          'at': [-10, 40],
        })
        ..apply('wire', {
          'from': 'board.D9',
          'to': 'a14',
          'bends': [
            [-3, 13],
          ],
          'color': 'yellow',
        });
      final json = doc.toCircuit().toJson();
      expect(json['format'], 1);
      final parts = json['parts'] as List;
      expect((parts[0] as Map)['seat'], {'anode': 'e14', 'cathode': 'e15'});
      expect((parts[1] as Map)['at'], {'x': -10, 'y': 40});
      expect((parts[1] as Map)['rot'], 90);
      expect((json['wires'] as List).single, {
        'id': 'w1',
        'from': 'board.D9',
        'to': 'a14',
        'bends': [
          [-3, 13],
        ],
        'color': 'yellow',
      });
      expect(json['nets'], [
        {
          'pins': ['board.D9', 'led1.anode'],
        },
      ]);
      expect((json['layout'] as Map)['board_at'], isA<Map>());
    });

    test('the FORMAT.md workbench example loads with its nets', () {
      final text = File('FORMAT.md').readAsStringSync();
      final block = RegExp(
        r'## Workbench documents.*?```yaml\n(.*?)```',
        dotAll: true,
      ).firstMatch(text)!.group(1)!;
      final load = loadCircuit(block);
      expect(load.issues, isEmpty, reason: '${load.issues}');
      expect(
        groupsOf(load.circuit!),
        [
          'b:gpio:9 p:r1.a',
          'b:rail:ground p:led1.cathode',
          'p:led1.anode p:r1.b',
        ].join('\n'),
      );
    });

    test('a seat that does not fit the part is a plain error', () {
      final load = loadCircuit('''
format: 1
board: uno
parts:
  - {id: k1, kind: knob, seat: {a: e1, wiper: e2, b: e5}}
wires: []
''');
      expect(load.ok, isFalse);
      expect(load.errors.single.path, 'parts[0].seat');
    });

    test('nets that disagree with the wires are warned about, and the '
        'wires win', () {
      final load = loadCircuit('''
format: 1
board: uno
parts:
  - {id: led1, kind: led, seat: {anode: e1, cathode: e2}}
nets:
  - [board.D3, led1.anode]
wires:
  - {id: w1, from: board.D9, to: a1}
''');
      expect(load.ok, isTrue);
      expect(load.issues.where((i) => i.path == 'nets'), hasLength(1));
      expect(groupsOf(load.circuit!), 'b:gpio:9 p:led1.anode');
    });
  });

  group('undo and redo', () {
    test('every command undoes and redoes exactly', () {
      final doc = empty();
      final s = BenchSession(doc);
      final states = [jsonEncode(doc.toState())];
      void edit(String c, Map<String, Object?> a) {
        s.apply(c, a);
        states.add(jsonEncode(doc.toState()));
      }

      edit('add', {'kind': 'resistor', 'part': 'r1', 'hole': 'e10'});
      edit('add', {'kind': 'led', 'part': 'led1', 'hole': 'f14'});
      edit('add', {'kind': 'button', 'part': 'btn1'});
      edit('move', {'part': 'led1', 'dx': 0, 'dy': 2});
      edit('rotate', {'part': 'btn1'});
      edit('flip', {'part': 'led1'});
      edit('wire', {
        'from': 'board.D9',
        'to': 'a10',
        'bends': [
          [-2, 9],
        ],
      });
      edit('wire', {'from': 'r1.b', 'to': 'led1.anode'});
      edit('bend', {
        'wire': 'w2',
        'bends': [
          [8, 15],
          [9, 15],
        ],
      });
      edit('colour', {'wire': 'w1', 'color': 'orange'});
      edit('set', {'part': 'r1', 'name': 'ohms', 'value': 330});
      edit('set', {'part': 'r1', 'name': 'label', 'value': '330 Ohm'});
      edit('seat', {
        'part': 'led1',
        'pins': {'anode': 'h20', 'cathode': 'h21'},
      });
      edit('move', {'part': 'board', 'dx': -3, 'dy': 1});
      edit('paste', {
        'clip': BenchCommands.copy(doc, ['r1', 'led1']),
        'dx': 0,
        'dy': 5,
      });
      edit('delete', {
        'parts': ['led1'],
      });
      edit('unwire', {'wire': 'w1'});
      for (var i = states.length - 1; i > 0; i--) {
        expect(jsonEncode(doc.toState()), states[i]);
        s.undo();
        expect(jsonEncode(doc.toState()), states[i - 1], reason: 'undo $i');
      }
      expect(s.canUndo, isFalse);
      for (var i = 1; i < states.length; i++) {
        s.redo();
        expect(jsonEncode(doc.toState()), states[i], reason: 'redo $i');
      }
      expect(s.canRedo, isFalse);
    });

    test('random edits undo all the way back, and the history survives '
        'being written out', () {
      final rnd = Random(7);
      final doc = empty();
      final s = BenchSession(doc);
      final start = jsonEncode(doc.toState());
      final kinds = ['led', 'resistor', 'button', 'knob', 'servo'];
      for (var i = 0; i < 120; i++) {
        final ids = [for (final p in doc.parts) p.id];
        final wires = [for (final w in doc.wires) w.id];
        final pick = rnd.nextInt(8);
        try {
          switch (pick) {
            case 0 || 1:
              s.apply('add', {'kind': kinds[rnd.nextInt(kinds.length)]});
            case 2 when ids.isNotEmpty:
              s.apply('move', {
                'part': ids[rnd.nextInt(ids.length)],
                'dx': rnd.nextInt(5) - 2,
                'dy': rnd.nextInt(5) - 2,
              });
            case 3 when ids.isNotEmpty:
              s.apply('rotate', {'part': ids[rnd.nextInt(ids.length)]});
            case 4 when ids.length >= 2:
              final p = doc.part(ids[rnd.nextInt(ids.length)])!;
              final q = doc.part(ids[rnd.nextInt(ids.length)])!;
              s.apply('wire', {
                'from': '${p.id}.${p.pins.keys.first}',
                'to': '${q.id}.${q.pins.keys.last}',
              });
            case 5 when ids.isNotEmpty:
              s.apply('delete', {
                'parts': [ids[rnd.nextInt(ids.length)]],
              });
            case 6 when wires.isNotEmpty:
              s.apply('unwire', {'wire': wires[rnd.nextInt(wires.length)]});
            case 7 when ids.isNotEmpty:
              s.apply('paste', {
                'clip': BenchCommands.copy(doc, [ids.first]),
              });
          }
        } on BenchError {
          // Some random edits are refused; a refused edit changes nothing.
        }
      }
      final end = jsonEncode(doc.toState());
      // Through JSON, as the engine keeps it.
      final kept = [
        for (final e in s.done)
          BenchEdit.fromJson(jsonDecode(jsonEncode(e.toJson()))),
      ];
      final s2 = BenchSession(doc, done: kept);
      while (s2.canUndo) {
        s2.undo();
      }
      expect(jsonEncode(doc.toState()), start);
      while (s2.canRedo) {
        s2.redo();
      }
      expect(jsonEncode(doc.toState()), end);
    });

    test('a refused edit leaves the document as it was', () {
      final doc = empty();
      final s = BenchSession(doc)
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e10'});
      final before = jsonEncode(doc.toState());
      expect(
        () =>
            s.apply('set', {'part': 'led1', 'name': 'color', 'value': 'pink'}),
        throwsA(isA<BenchError>()),
      );
      expect(
        () => s.apply('delete', {
          'parts': ['led1', 'nope'],
        }),
        throwsA(isA<BenchError>()),
      );
      expect(jsonEncode(doc.toState()), before);
      expect(s.done, hasLength(1));
    });
  });

  group('wire colours', () {
    test('black on ground, red on a supply, then the signal colours in '
        'turn', () {
      final doc = empty();
      final s = BenchSession(doc)
        ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'e10'});
      s.apply('wire', {'from': 'board.GND', 'to': 'a11'});
      s.apply('wire', {'from': 'board.5V', 'to': 'w3'});
      s.apply('wire', {'from': 'board.D9', 'to': 'a10'});
      s.apply('wire', {'from': 'board.D3', 'to': 'a20'});
      // Into the ground strip from the other side: black too.
      s.apply('wire', {'from': 'b11', 'to': 'a25'});
      expect(
        [for (final w in doc.wires) w.color],
        ['black', 'red', 'yellow', 'green', 'black'],
      );
    });
  });

  test('a resistor takes a new value while the circuit runs, and the LED '
      'dims', () {
    final doc = empty();
    BenchSession(doc)
      ..apply('add', {
        'kind': 'resistor',
        'part': 'r1',
        'hole': 'e10',
        'props': {'ohms': 220},
      })
      ..apply('add', {'kind': 'led', 'part': 'led1', 'hole': 'a14'})
      ..apply('wire', {'from': 'board.5V', 'to': 'a10'})
      ..apply('wire', {'from': 'b15', 'to': 'board.GND'});
    final sim = Simulation(doc.toCircuit());
    sim.runFor(const Duration(milliseconds: 30));
    final before = sim.partState('led1')['current_ma'] as num;
    expect(sim.setProp('r1', 'ohms', 1000), isTrue);
    sim.runFor(const Duration(milliseconds: 30));
    final after = sim.partState('led1')['current_ma'] as num;
    expect(before, greaterThan(10));
    expect(after, lessThan(before / 3));
    // A property with no live path resets with it.
    expect(sim.setProp('led1', 'color', 'blue'), isFalse);
    expect(sim.partState('led1')['current_ma'], isNotNull);
  });

  test('values read and print with SI prefixes', () {
    expect(parseSi('4k7'), 4700);
    expect(parseSi('100n'), closeTo(1e-7, 1e-15));
    expect(parseSi('2.2M'), 2200000);
    expect(parseSi('4R7'), closeTo(4.7, 1e-9));
    expect(parseSi('220 Ohm'), 220);
    expect(parseSi('10uF'), closeTo(1e-5, 1e-12));
    expect(parseSi('1k'), 1000);
    expect(parseSi('k'), isNull);
    expect(parseSi('pink'), isNull);
    expect(formatSi(4700, 'Ohm'), '4.7 kOhm');
    expect(formatSi(220, 'Ohm'), '220 Ohm');
    expect(formatSi(1e-7, 'F'), '100 nF');
    expect(scaleValue(220, 10), 2200);
    expect(scaleValue(220, 0.1), 22);
    expect(scaleValue(1e9, 10, max: 1e9), 1000000000);
    expect(sliderValue(sliderPosition(4700, 0.01, 1e9), 0.01, 1e9), 4700);
  });

  test('a new resistor starts at 220 Ohm and keeps a value', () {
    final doc = empty();
    final s = BenchSession(doc)..apply('add', {'kind': 'resistor'});
    expect(doc.parts.single.props['ohms'], 220);
    expect(
      () => s.apply('set', {'part': 'r1', 'name': 'ohms', 'value': null}),
      throwsA(isA<BenchError>()),
    );
    expect(loadCircuit(doc.toCircuit().toJsonString()).ok, isTrue);
  });
}
