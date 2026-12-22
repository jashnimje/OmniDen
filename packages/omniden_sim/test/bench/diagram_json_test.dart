import 'dart:convert';
import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

import 'bench_test.dart' show shippedCircuits;

const _dir = 'test/fixtures/diagram';

Map<String, Object?> _fixture(String name) =>
    (jsonDecode(File('$_dir/$name.json').readAsStringSync()) as Map)
        .cast<String, Object?>();

/// The joined groups the drawing makes, each as its sorted keys.
Set<String> _groups(BenchDoc doc) => {
  for (final g in connectivityOf(doc.toCircuit()))
    (g.toList()..sort()).join(' '),
};

/// [_groups] with only the board's pins and the pins of parts [ids].
Set<String> _groupsAmong(BenchDoc doc, Set<String> ids) => {
  for (final g in connectivityOf(doc.toCircuit()))
    if ([
          for (final k in g)
            if (k.startsWith('b:') ||
                ids.contains(k.substring(2).split('.').first))
              k,
        ]
        case final keep when keep.length > 1)
      (keep..sort()).join(' '),
};

Set<String> _expect(List<List<String>> groups) => {
  for (final g in groups) (List.of(g)..sort()).join(' '),
};

List<String> _codes(DiagramImport i) => [for (final w in i.warnings) w.code];

/// What a fixture's nets are, written out by hand from its connections.
final _nets = <String, Set<String>>{
  'docs_format': _expect([
    ['b:gpio:13', 'p:led1.anode'],
    ['b:rail:ground', 'p:led1.cathode'],
  ]),
  'docs_ds18b20': {},
  'docs_pico_serial': {},
  'docs_mega_serial': {},
  'docs_attiny_serial': {},
  'blink_breadboard': _expect([
    ['b:gpio:13', 'p:r1.a'],
    ['p:r1.b', 'p:led1.anode'],
    ['b:rail:ground', 'p:led1.cathode'],
  ]),
  'inputs_nano': _expect([
    ['b:gpio:2', 'p:btn1.a'],
    [
      'b:rail:ground',
      'p:btn1.b',
      'p:pot1.a',
      'p:ldr1.b',
      'p:bz1.neg',
      'p:rgb1.common',
    ],
    ['b:gpio:14', 'p:pot1.wiper'],
    ['b:rail:fiveVolt', 'p:pot1.b', 'p:ldr1_r.a'],
    ['b:gpio:15', 'p:ldr1.a', 'p:ldr1_r.b'],
    ['b:gpio:8', 'p:bz1.pos'],
    ['b:gpio:9', 'p:rgb1.r'],
  ]),
  'modules_esp32': _expect([
    [
      'b:rail:threeVolt',
      'p:dht1.vcc',
      'p:oled1.vcc',
      'p:temp1.vcc',
      'p:sr1.vcc',
      'p:sr1.srclr',
    ],
    [
      'b:rail:ground',
      'p:dht1.gnd',
      'p:sonar.gnd',
      'p:pir1.gnd',
      'p:relay1.gnd',
      'p:servo1.gnd',
      'p:lcd1.gnd',
      'p:oled1.gnd',
      'p:temp1.gnd',
      'p:strip1.gnd',
      'p:px1.gnd',
      'p:sr1.gnd',
      'p:sr1.oe',
    ],
    [
      'b:rail:fiveVolt',
      'p:sonar.vcc',
      'p:pir1.vcc',
      'p:relay1.vcc',
      'p:servo1.vcc',
      'p:lcd1.vcc',
      'p:strip1.vcc',
      'p:px1.vcc',
    ],
    ['b:gpio:15', 'p:dht1.data'],
    ['b:gpio:5', 'p:sonar.trig'],
    ['b:gpio:18', 'p:sonar.echo'],
    ['b:gpio:27', 'p:pir1.out'],
    ['b:gpio:26', 'p:relay1.in'],
    ['b:gpio:13', 'p:servo1.signal'],
    ['b:gpio:21', 'p:lcd1.sda', 'p:oled1.sda'],
    ['b:gpio:22', 'p:lcd1.scl', 'p:oled1.scl'],
    ['b:gpio:4', 'p:temp1.dq'],
    ['b:gpio:2', 'p:strip1.din'],
    ['b:gpio:23', 'p:sr1.ser'],
    ['b:gpio:19', 'p:sr1.srclk'],
    ['b:gpio:33', 'p:sr1.rclk'],
  ]),
  'unknowns': _expect([
    ['b:gpio:13', 'p:led1.anode'],
    ['b:rail:ground', 'p:led1.cathode'],
  ]),
  'full_breadboard_s3': _expect([
    ['b:gpio:5', 'p:sr1.ser'],
    ['b:gpio:6', 'p:sr1.srclk'],
    ['b:gpio:7', 'p:sr1.rclk'],
    ['b:rail:threeVolt', 'p:sr1.vcc', 'p:sr1.srclr'],
    ['b:rail:ground', 'p:sr1.gnd', 'p:sr1.oe', 'p:btn1.b'],
    ['b:gpio:4', 'b:gpio:8', 'p:btn1.a'],
  ]),
};

void main() {
  group('every fixture', () {
    for (final MapEntry(key: name, value: nets) in _nets.entries) {
      test('$name imports, joins what its connections join, and survives '
          'import, export, import', () async {
        final json = _fixture(name);
        final first = importDiagram(json, title: name);
        expect(_groups(first.doc), nets);
        // The document runs: what it holds builds a simulation.
        final sim = Simulation(first.doc.toCircuit().live);
        expect(sim.circuit.parts.length, first.doc.parts.length);
        await sim.dispose();

        final out = exportDiagram(first.doc);
        // Nothing changed, so every part and connection goes back exactly
        // as it came, unknown keys too.
        if (json.containsKey('version')) expect(out.json, json);
        final again = importDiagram(jsonDecode(out.text), title: name);
        expect(_groups(again.doc), nets);
        expect(
          [for (final p in again.doc.parts) p.toState()],
          [for (final p in first.doc.parts) p.toState()],
        );
        expect(
          [for (final w in again.doc.wires) w.toState()],
          [for (final w in first.doc.wires) w.toState()],
        );
        expect(again.doc.board, first.doc.board);
        expect(again.doc.breadboard, first.doc.breadboard);
      });
    }

    test('every fixture in the folder is checked', () {
      final files = {
        for (final f in Directory(_dir).listSync())
          f.uri.pathSegments.last.replaceAll('.json', ''),
      };
      expect(files, _nets.keys.toSet());
    });
  });

  group('import', () {
    test('the docs example: a board, an LED with its colour, a route', () {
      final i = importDiagram(_fixture('docs_format'));
      final led = i.doc.part('led1')!;
      expect(led.kind, 'led');
      expect(led.props['color'], 'red');
      // Without a breadboard, pixels become grid steps of 9.6 pixels.
      expect(led.at, const GridPoint(10, 5));
      expect(i.doc.boardAt, const GridPoint(0, 17));
      final w = i.doc.wires.last;
      expect(w.color, 'black');
      expect(w.from, const PinEnd('led1', 'cathode'));
      expect(w.to, const BoardEnd('GND'));
      expect(w.bends, isNotEmpty);
      expect(_codes(i), ['approximate_route']);
    });

    test('seats on the breadboard become seats, holes and rails map to '
        'ours, and colours and routes carry over', () {
      final i = importDiagram(_fixture('blink_breadboard'));
      final d = i.doc;
      expect(d.breadboard, 'half');
      expect(d.seatsOf(d.part('r1')!), {'a': 'c5', 'b': 'c9'});
      expect(d.seatsOf(d.part('led1')!), {'anode': 'e9', 'cathode': 'e10'});
      expect(d.part('r1')!.props['ohms'], 220);
      expect(d.part('led1')!.props['color'], 'green');
      expect(d.part('led1')!.label, 'Status');
      // Seats are not wires.
      expect(d.wires, hasLength(3));
      final d13 = d.wires.firstWhere((w) => w.from == const BoardEnd('D13'));
      expect(d13.to, const HoleEnd('a5'));
      // gold has no match, the nearest is yellow.
      expect(d13.color, 'yellow');
      expect(d13.bends, isNotEmpty);
      // tn.8 is the 8th hole of the top negative rail: column 10.
      expect(d.wires[1].to, const HoleEnd('x10'));
      expect(d.wires[2].to, const HoleEnd('x2'));
      expect(i.doc.diagram!['keys'], {
        'serialMonitor': {'display': 'always'},
      });
    });

    test('pins and attributes map to ours, and the light sensor module '
        'becomes the sensor with its resistor', () {
      final i = importDiagram(_fixture('inputs_nano'));
      final d = i.doc;
      expect(d.board, 'nano');
      expect(d.part('pot1')!.props['position'], closeTo(512 / 1023, 1e-9));
      expect(d.part('ldr1')!.props, {'lux': 200, 'r10': 50000});
      expect(d.part('ldr1_r')!.props, {'ohms': 10000});
      expect(d.part('rgb1')!.props, {'common': 'cathode'});
      expect(d.part('btn1')!.kind, 'button');
      expect(
        i.warnings.firstWhere((w) => w.code == 'unmapped_pin').message,
        contains('ldr1 pin DO has no match here'),
      );
      expect(
        i.warnings.firstWhere((w) => w.code == 'unmapped_attr').message,
        allOf(contains('btn1 color'), contains('btn1 key')),
      );
      expect(_codes(i), contains('approximate_part'));
      // The DO wire stays as it came, for export.
      expect(
        exportDiagram(d).json['connections'],
        contains(equals(['ldr1:DO', 'nano:7', 'green', <Object?>[]])),
      );
    });

    test('every module type maps with its pins and attributes', () {
      final i = importDiagram(_fixture('modules_esp32'));
      final d = i.doc;
      expect(d.board, 'esp32');
      Map<String, Object?> props(String id) => d.part(id)!.props;
      expect(props('dht1'), {'temperature': 30, 'humidity': 55});
      expect(props('sonar'), {'distance_cm': 120});
      expect(props('pir1'), {
        'delay_s': 8,
        'block_s': 1.2,
        'trigger': 'single',
      });
      expect(props('relay1'), {'trigger': 'low'});
      expect(props('lcd1'), {'address': 0x3f});
      expect(props('oled1'), {'address': 0x3c});
      expect(props('temp1'), {'pullup': true, 'temperature': 25.5});
      expect(props('strip1'), {'count': 12});
      expect(props('px1'), {'count': 1});
      expect(d.part('sr1')!.kind, 'shift_register_74hc595');
      // D2 on that devkit is GPIO 2, not our D2, which is a flash pin.
      expect(
        d.wires.any(
          (w) =>
              w.from == const PinEnd('strip1', 'din') &&
              w.to == const BoardEnd('IO2'),
        ),
        isTrue,
      );
      expect(_codes(i), containsAll(['approximate_board', 'unmapped_pin']));
    });

    test('an unknown part becomes a placeholder that keeps its JSON, and '
        'unknown keys, bad parts and bad connections are kept', () async {
      final json = _fixture('unknowns');
      final i = importDiagram(json);
      final d = i.doc;
      final seg = d.part('seg1')!;
      expect(seg.kind, placeholderKindId);
      expect(seg.label, 'No model yet for wokwi-7segment');
      expect(seg.props, {'type': 'wokwi-7segment'});
      for (final id in ['kp1', 'enc1', 'lcd2', 'chip1']) {
        expect(d.part(id)!.kind, placeholderKindId, reason: id);
      }
      expect(d.part('lcd2')!.label, 'No model yet for wokwi-lcd1602');
      // The placeholder's model says so too.
      final sim = Simulation(d.toCircuit());
      expect(sim.wiring.parts['seg1']!.state, {
        'note': 'No model yet for wokwi-7segment',
      });
      await sim.dispose();
      final messages = [for (final w in i.warnings) w.message].join('\n');
      expect(messages, contains('No model yet for wokwi-7segment'));
      expect(messages, contains('No model yet for chip-foo'));
      expect(messages, contains('Two parts are called "led1"'));
      expect(messages, contains('Part 9 has no id or no type'));
      expect(messages, contains('Connection 9 is not'));
      expect(messages, contains('ghost'));
      expect(_codes(i), containsAll(['approximate_colour', 'unmapped_attr']));
      // Only the two LED wires are drawn.
      expect(d.wires, hasLength(2));
      expect(exportDiagram(d).json, json);
    });

    test('a DIP chip seats across the centre channel, a second lead in a '
        'hole moves along its strip, and a button\'s four legs all join', () {
      final i = importDiagram(_fixture('full_breadboard_s3'));
      final d = i.doc;
      expect(d.breadboard, 'full');
      expect(d.rails, 'continuous');
      // Pins 1 to 8 along row f, 9 to 16 back along row e.
      expect(d.seatsOf(d.part('sr1')!), {
        'q1': 'f10',
        'q2': 'f11',
        'q3': 'f12',
        'q4': 'f13',
        'q5': 'f14',
        'q6': 'f15',
        'q7': 'f16',
        'gnd': 'f17',
        'q7s': 'e17',
        'srclr': 'e16',
        'srclk': 'e15',
        'rclk': 'e14',
        'oe': 'e13',
        'ser': 'e12',
        'q0': 'e11',
        'vcc': 'e10',
      });
      expect(d.seatsOf(d.part('btn1')!), {'a': 'e30', 'b': 'f30'});
      expect(_codes(i), contains('hole_moved'));
      expect(_codes(i), isNot(contains('unseated')));
      final moved = d.wires.firstWhere((w) => w.from == const BoardEnd('8'));
      expect(moved.to, isNot(const HoleEnd('e30')));
      expect(d.bb.stripOf((moved.to as HoleEnd).hole), 'L30');
    });

    test('a diagram with no board opens on an Uno, and an unknown board is '
        'kept as a placeholder', () {
      final none = importDiagram(_fixture('docs_ds18b20'));
      expect(none.doc.board, 'uno');
      expect(_codes(none), contains('no_board'));
      expect(none.doc.parts.map((p) => p.kind).toSet(), {'ds18b20'});
      expect(none.warnings.firstWhere((w) => w.code == 'unmapped_attr').items, [
        'temp1 deviceID',
        'temp2 deviceID',
        'temp3 deviceID',
      ]);
      // The board was not in the file, and nothing is wired to it.
      final out = exportDiagram(none.doc).json;
      expect(
        [for (final p in out['parts'] as List) (p as Map)['id']],
        ['temp1', 'temp2', 'temp3'],
      );

      final mega = importDiagram(_fixture('docs_mega_serial'));
      expect(mega.doc.board, 'uno');
      expect(mega.doc.part('mega')!.kind, placeholderKindId);
      expect(
        mega.warnings.first.message,
        'No model yet for wokwi-arduino-mega, so the circuit opens on an Uno '
        'and mega is kept as it is for export.',
      );
    });

    test('the Pico opens as a Pico W, and the serial monitor wires and '
        'settings are kept', () {
      final i = importDiagram(_fixture('docs_pico_serial'));
      expect(i.doc.board, 'pico_w');
      expect(_codes(i), ['approximate_board']);
      expect(i.doc.wires, isEmpty);
      expect(exportDiagram(i.doc).json, _fixture('docs_pico_serial'));
    });

    test('text that is not diagram.json is refused in plain words', () {
      expect(
        () => importDiagramText('{not json'),
        throwsA(
          isA<BenchError>().having(
            (e) => e.message,
            'message',
            startsWith('This is not a diagram.json file'),
          ),
        ),
      );
      expect(() => importDiagram([1, 2]), throwsA(isA<BenchError>()));
      expect(() => importDiagram({'parts': 3}), throwsA(isA<BenchError>()));
    });

    test('the format of a text is told apart', () {
      expect(
        circuitTextFormat(File('$_dir/docs_format.json').readAsStringSync()),
        'diagram',
      );
      expect(circuitTextFormat('format: 1\nboard: uno\n'), 'circuit');
      expect(
        circuitTextFormat('{"parts": [{"type": "wokwi-led"}]}'),
        'diagram',
      );
      expect(circuitTextFormat('[1]'), isNull);
      expect(circuitTextFormat('{'), isNull);
    });
  });

  group('export after edits', () {
    test('a moved part, a recoloured wire and a new part are written new, '
        'the rest as it came', () {
      final json = _fixture('docs_format');
      final i = importDiagram(json);
      final s = BenchSession(i.doc)
        ..apply('move', {'part': 'led1', 'dx': 2, 'dy': 0})
        ..apply('colour', {'wire': 'w1', 'color': 'grey'})
        ..apply('add', {
          'kind': 'resistor',
          'part': 'r9',
          'at': [20, 20],
          'props': {'ohms': 4700},
        })
        ..apply('wire', {'from': 'r9.a', 'to': 'board.D9'});
      final out = exportDiagram(s.doc).json;
      final parts = out['parts'] as List;
      final led = parts[1] as Map;
      // Two steps right of where it was, in its own pixels.
      expect(led['left'], closeTo(100 + 2 * 9.6, 0.01));
      expect(led['top'], 50);
      final r9 = parts.last as Map;
      expect(r9['type'], 'wokwi-resistor');
      expect(r9['attrs'], {'value': '4700'});
      final conns = out['connections'] as List;
      expect(conns[0], ['led1:A', 'uno:13', 'gray', <Object?>[]]);
      expect(conns.last, ['r9:1', 'uno:9', isA<String>(), isA<List>()]);
      expect(diagramProblems(out), isEmpty);
      final again = importDiagram(out);
      expect(_groups(again.doc), _groups(s.doc));
    });

    test('a deleted placeholder takes its kept wires with it', () {
      final i = importDiagram(_fixture('unknowns'));
      BenchSession(i.doc).apply('delete', {
        'parts': ['chip1'],
      });
      final out = exportDiagram(i.doc).json;
      expect([
        for (final p in out['parts'] as List) (p as Map)['id'],
      ], isNot(contains('chip1')));
      expect(
        (out['connections'] as List).any((c) => '$c'.contains('chip1')),
        isFalse,
      );
    });

    test('a changed property is written as its attribute', () {
      final i = importDiagram(_fixture('inputs_nano'));
      BenchSession(i.doc)
        ..apply('set', {'part': 'pot1', 'name': 'position', 'value': 1.0})
        ..apply('set', {'part': 'rgb1', 'name': 'common', 'value': 'anode'});
      final parts = {
        for (final p in exportDiagram(i.doc).json['parts'] as List)
          (p as Map)['id']: p,
      };
      expect((parts['pot1'] as Map)['attrs'], {'value': '1023'});
      expect((parts['rgb1'] as Map)['attrs'], {'common': 'anode'});
      // The companion resistor is part of the module, not a part there.
      expect(parts.containsKey('ldr1_r'), isFalse);
    });
  });

  group('our circuits as diagram.json', () {
    final files = shippedCircuits();

    test('there are circuits to export', () {
      expect(files.length, greaterThan(40));
    });

    for (final f in files) {
      final name = f.path
          .split('/')
          .reversed
          .skip(1)
          .take(2)
          .toList()
          .reversed
          .join('/');
      test('$name exports to valid diagram.json and reads back with the '
          'same nets', () {
        final load = loadCircuit(f.readAsStringSync());
        if (!load.ok) return markTestSkipped('${load.errors.first}');
        final doc = benchFromCircuit(load.circuit!);
        final out = exportDiagram(doc);
        expect(diagramProblems(out.json), isEmpty);
        expect(out.json['version'], 1);
        expect(out.json['editor'], diagramEditor);
        // What has no type there is left out, with its wires.
        final left = <String>{
          for (final w in out.warnings)
            if (w.code == 'no_type') ...w.items,
        };
        final kept = BenchDoc.fromState(doc.toState());
        if (left.isNotEmpty) {
          BenchSession(kept).apply('delete', {'parts': left.toList()});
        }
        // diagram.json cannot say a rail is split, and the export says so.
        if (doc.bb.split) {
          expect(
            out.warnings.map((w) => w.message),
            contains(contains('split in the middle')),
          );
          kept.rails = 'continuous';
        }
        final again = importDiagram(jsonDecode(out.text)).doc;
        // A bare light sensor goes as the module, which reads back with
        // the module's own resistor beside it: those are all it adds.
        final ids = {for (final p in kept.parts) p.id};
        final added = [
          for (final p in again.parts)
            if (!ids.contains(p.id)) p,
        ];
        for (final p in added) {
          expect(p.id, endsWith('_r'));
          expect(
            again.part(p.id.replaceFirst(RegExp(r'_r$'), ''))!.kind,
            'light_sensor',
          );
        }
        expect(_groupsAmong(again, ids), _groups(kept));
        expect(again.board, doc.board);
        expect(
          {
            for (final p in again.parts)
              if (ids.contains(p.id)) p.id: p.kind,
          },
          {for (final p in kept.parts) p.id: p.kind},
        );
      });
    }
  });

  group('the mapping table', () {
    test('every row with a kind names that kind\'s pins and properties', () {
      for (final row in diagramPartTypes) {
        final kind = row.kind == null ? null : partKindById[row.kind];
        if (row.kind != null) expect(kind, isNotNull, reason: row.type);
        if (kind == null) continue;
        for (final pin in row.pins.values) {
          expect(kind.pin(pin), isNotNull, reason: '${row.type} $pin');
        }
        for (final a in row.attrs) {
          expect(kind.prop(a.prop), isNotNull, reason: '${row.type} ${a.attr}');
        }
        for (final p in row.props.keys) {
          expect(kind.prop(p), isNotNull, reason: '${row.type} $p');
        }
        if (row.companion case final c?) {
          final ck = partKindById[c.kind]!;
          for (final pin in [...c.pins.values, c.join.$2]) {
            expect(ck.pin(pin), isNotNull, reason: '${row.type} $pin');
          }
        }
      }
      for (final b in diagramBoardTypes) {
        if (b.board != null) expect(boardById(b.board!), isNotNull);
      }
    });

    test('every board pin each board type writes reads back as the same '
        'pin', () {
      for (final b in diagramBoardTypes) {
        if (!b.export) continue;
        final spec = boardById(b.board!)!;
        final doc = BenchDoc(board: spec.id, breadboard: 'none');
        final s = BenchSession(doc);
        for (final g in spec.gpios) {
          s.apply('add', {
            'kind': 'touch_pad',
            'part': 'p$g',
            'at': [40, g],
          });
          s.apply('wire', {
            'from': 'p$g.pad',
            'to': 'board.${spec.labelOf(g)}',
          });
        }
        final out = exportDiagram(doc).json;
        expect(diagramProblems(out).where((p) => !p.contains('p')), isEmpty);
        final again = importDiagram(out).doc;
        for (final w in again.wires) {
          final want = doc.wires.firstWhere((x) => x.from == w.from).to;
          expect(
            boardKey(spec, (w.to as BoardEnd).pin),
            boardKey(spec, (want as BoardEnd).pin),
            reason: '${b.type} ${w.from}',
          );
        }
      }
    });

    test('the schema check finds what breaks the format', () {
      expect(diagramProblems([]), isNotEmpty);
      expect(
        diagramProblems({
          'version': 2,
          'author': 1,
          'editor': 'x',
          'parts': [
            {'id': 'a', 'type': 'wokwi-led'},
            {'id': 'a', 'type': 'wokwi-led', 'left': 'x'},
          ],
          'connections': [
            ['a:A', 'b:1', 'red', <Object?>[]],
            [
              'a:Z',
              'a:C',
              'red',
              ['q5', '*', '*'],
            ],
            ['a:A'],
          ],
        }),
        [
          'version is 2, not 1.',
          'author is not text.',
          'Two parts are called "a".',
          'a: left is not a number.',
          'connections[0]: no part is called "b".',
          'connections[1]: a (wokwi-led) has no pin "Z".',
          'connections[1]: "q5" is not a route step.',
          'connections[1]: the route has two "*".',
          'connections[2] is not [from, to, colour, route].',
        ],
      );
    });

    test('the network stays out of diagram.json, and says so', () {
      final doc = BenchDoc(
        board: 'esp32',
        breadboard: 'none',
        network: readNetworkSpec({
          'wifi': [
            {'ssid': 'Home', 'password': 'secret12'},
          ],
        }, []),
      );
      final out = exportDiagram(doc);
      expect(out.json.keys, isNot(contains('network')));
      expect(out.warnings.map((w) => w.code), contains('no_network'));
      // Our own format keeps it.
      expect(doc.toCircuit().toJson().keys, contains('network'));
    });
  });
}
