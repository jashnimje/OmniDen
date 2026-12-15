import 'dart:convert';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

const example = '''
format: 1
title: Blink an LED
board: uno
layout: {breadboard: half, board: left}
parts:
  - id: r1
    kind: resistor
    label: 220 Ohm
    props: {ohms: 220}
    place: {hole: e12, orient: right, span: 4}
  - id: led1
    kind: led
    props: {color: green}
    place: {hole: f16, orient: down}
nets:
  - [board.D9, r1.a]
  - name: led
    pins: [r1.b, led1.anode]
    color: yellow
  - [led1.cathode, board.GND]
''';

List<String> errors(String text) => [
  for (final i in loadCircuit(text).errors) '${i.path}: ${i.message}',
];

void main() {
  test('reads the FORMAT.md example from YAML', () {
    final load = loadCircuit(example);
    expect(load.issues, isEmpty);
    final c = load.circuit!;
    expect(c.board, 'uno');
    expect(c.title, 'Blink an LED');
    expect(c.parts.map((p) => p.id), ['r1', 'led1']);
    expect(c.parts.first.props['ohms'], 220);
    expect(c.parts.first.place!.hole, 'e12');
    expect(c.nets[1].name, 'led');
    expect(c.nets[1].color, 'yellow');
    expect(c.nets[0].pins.first, const PinRef('board', 'D9'));
    expect(c.layout!.breadboard, 'half');
  });

  test('JSON and YAML give the same circuit, and it writes back out', () {
    final fromYaml = loadCircuit(example).orThrow;
    final json = fromYaml.toJsonString();
    final fromJson = loadCircuit(json).orThrow;
    expect(jsonDecode(fromJson.toJsonString()), jsonDecode(json));
  });

  test('board pins resolve by printed label, D or A name and GPIO number', () {
    final uno = boardById('uno')!;
    expect(uno.resolve('D9')!.gpio, 9);
    expect(uno.resolve('pin 9')!.gpio, 9);
    expect(uno.resolve('9')!.gpio, 9);
    expect(uno.resolve('A0')!.gpio, 14);
    expect(uno.resolve('SDA')!.gpio, 18);
    expect(uno.resolve('gnd')!.rail, Rail.ground);
    expect(uno.resolve('3.3V')!.rail, Rail.threeVolt);
    expect(uno.resolve('RESET')!.unmodelled, 'RESET');
    expect(uno.resolve('D14x'), isNull);
    final esp = boardById('esp32')!;
    expect(esp.resolve('IO27')!.gpio, 27);
    expect(esp.resolve('GPIO27')!.gpio, 27);
    expect(esp.resolve('VP')!.gpio, 36);
    expect(boardById('esp8266')!.resolve('D1')!.gpio, 5);
    expect(boardById('pico_w')!.resolve('GP15')!.gpio, 15);
    expect(boardById('nano')!.resolve('A7')!.gpio, 21);
  });

  test('every board id from the app has a board', () {
    expect(boards.keys.toSet(), {
      'uno',
      'nano',
      'pico_w',
      'pico2_w',
      'esp32',
      'esp32s3',
      'esp32c3',
      'esp8266',
      'd1_mini',
    });
  });

  group('the validator', () {
    test('says when the text is not a circuit', () {
      expect(errors('[1, 2'), [startsWith(': Not valid JSON or YAML')]);
      expect(errors('- a\n- b'), [startsWith(': A circuit is a map')]);
    });

    test('needs a format and a known board', () {
      expect(errors('board: uno\nparts: []\nnets: []'), [
        startsWith('format: Missing "format"'),
      ]);
      expect(errors('format: 2\nboard: uno'), [
        startsWith('format: This simulator reads format 1'),
      ]);
      expect(errors('format: 1\nboard: mega'), [
        startsWith('board: Unknown board "mega"'),
      ]);
    });

    test('checks part ids, kinds and properties', () {
      final e = errors('''
format: 1
board: uno
parts:
  - {id: R1, kind: resistor, props: {ohms: 220}}
  - {id: r2, kind: resistor}
  - {id: r2, kind: led, props: {color: purple}}
  - {id: x, kind: flux_capacitor}
  - {id: k, kind: knob, props: {position: 2}}
''');
      expect(
        e,
        contains(
          startsWith(
            'parts[0].id: The id "R1" must start with a lowercase letter',
          ),
        ),
      );
      expect(
        e,
        contains('parts[1].props.ohms: Resistor "r2" needs ohms (Ohm).'),
      );
      expect(e, contains('parts[2].id: Two parts are called "r2".'));
      expect(
        e,
        contains(
          startsWith('parts[2].props.color: color is one of red, orange'),
        ),
      );
      expect(
        e,
        contains(startsWith('parts[3].kind: Unknown kind "flux_capacitor"')),
      );
      expect(
        e,
        contains('parts[4].props.position: position is at most 1, not "2".'),
      );
    });

    test('checks every pin in every net', () {
      final e = errors('''
format: 1
board: uno
parts:
  - {id: led1, kind: led}
nets:
  - [board.D99, led1.anode]
  - [led1.middle, ghost.a, board.GND]
  - [nonsense]
''');
      expect(e, contains('nets[0][0]: Uno has no pin "D99".'));
      expect(
        e,
        contains(
          'nets[1][0]: LED has no pin "middle". Its pins: anode, cathode.',
        ),
      );
      expect(e, contains('nets[1][1]: No part is called "ghost".'));
      expect(
        e,
        contains(
          startsWith('nets[2][0]: A pin is written part.pin or board.pin'),
        ),
      );
    });

    test('warns about unknown props, open pins and joined nets', () {
      final load = loadCircuit('''
format: 1
board: uno
parts:
  - {id: led1, kind: led, props: {glow: 3}}
  - {id: r1, kind: resistor, props: {ohms: 1000}}
nets:
  - [board.D9, led1.anode]
  - [led1.anode, r1.a]
''');
      expect(load.ok, isTrue);
      final w = load.issues.map((i) => i.message).toList();
      expect(w, contains(startsWith('LED has no property "glow"')));
      expect(w, contains('led1: cathode is not connected.'));
      expect(w, contains('r1: b is not connected.'));
      expect(
        w,
        contains('led1.anode is in nets[0] too, so the two nets are one.'),
      );
    });

    test('checks the breadboard hints', () {
      final e = errors('''
format: 1
board: uno
layout: {breadboard: mini}
parts:
  - {id: r1, kind: resistor, props: {ohms: 1}, place: {hole: e25}}
  - {id: r2, kind: resistor, props: {ohms: 1}, place: {hole: q3, orient: sideways}}
''');
      expect(
        e,
        contains(
          'parts[0].place.hole: A mini breadboard has columns 1 to 17, not 25.',
        ),
      );
      expect(
        e,
        contains(startsWith('parts[1].place.hole: A hole is a row letter')),
      );
      expect(
        e,
        contains(
          'parts[1].place.orient: orient is right, down, left or up, not "sideways".',
        ),
      );
    });

    test('orThrow lists the errors', () {
      expect(
        () => loadCircuit('format: 1\nboard: mega').orThrow,
        throwsA(isA<CircuitFormatException>()),
      );
    });
  });
}
