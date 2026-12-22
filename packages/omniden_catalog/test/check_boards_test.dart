import 'dart:io';

import 'package:test/test.dart';

import '../tool/check_boards.dart';
import '../tool/embed_catalog.dart' show boardsDir;

String _board(
  String id, {
  String extra = '',
  String firmware = '{supported: false, why: none}',
}) =>
    '''
format: 1
id: $id
name: $id
vendor: Test
source: https://example.com/$id
$extra
mcu: {part: T, chip: t, family: other, arch: arm, clock_mhz: 1}
power: {logic_volts: 3.3}
capabilities: [gpio]
pins:
  0: [digital]
physical:
  usb: top
  naming: sides
  size_mm: [1, 1]
  pitch_mm: 2.54
  row_spacing_in: 0.6
  breadboard: {straddles: false, free_holes: [0, 0]}
  rows: [{id: l, side: left, count: 1, pins: [0]}]
toolchains: {micropython: {firmware: X}}
flash: {methods: [{method: uf2}]}
simulate: {paths: [], why: none}
firmware: $firmware
''';

void main() {
  test('every board in boards/ passes, one at a time', () {
    final all = <String, String>{
      for (final f in Directory(boardsDir).listSync().whereType<File>())
        if (f.path.endsWith('.board.yaml'))
          f.uri.pathSegments.last: f.readAsStringSync(),
    };
    final results = checkBoards(all, all.keys.toList());
    expect({
      for (final e in results.entries)
        if (e.value != null) e.key: e.value,
    }, isEmpty);
    expect(results.length, greaterThanOrEqualTo(81));
  });

  test('each file is checked with its parents and its profile board only', () {
    final all = {
      'a.board.yaml': _board('a'),
      'b.board.yaml': _board('b', extra: 'inherits: a'),
      'c.board.yaml': _board('c', extra: 'inherits: nope'),
      'd.board.yaml': 'format: [',
      'e.board.yaml': _board('e', firmware: '{supported: true, profile: f}'),
      'f.board.yaml': _board('f', firmware: '{supported: true, profile: f}'),
      'g.board.yaml': _board('g')
          .replaceFirst('flash: {methods: [{method: uf2}]}', ''),
      'h.board.yaml': _board('h', extra: 'inherits: i'),
      'i.board.yaml': _board('i', extra: 'inherits: h'),
    };
    final results = checkBoards(all, [...all.keys, 'z.board.yaml']);
    expect(results['a.board.yaml'], isNull);
    expect(results['b.board.yaml'], isNull);
    expect(results['c.board.yaml'], 'inherits nope, which has no file');
    expect(results['d.board.yaml'], startsWith('is not valid YAML'));
    expect(results['e.board.yaml'], isNull);
    expect(results['f.board.yaml'], isNull);
    expect(results['g.board.yaml'], 'no flasher puts a program on it');
    expect(results['h.board.yaml'], 'inherits in a loop through h');
    expect(results['z.board.yaml'], 'no such file in boards/');
  });
}
