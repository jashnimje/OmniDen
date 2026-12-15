@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart' show connectivityOf, loadCircuit;
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `omni sim`, building and running a circuit from the command line alone.
/// Each call is its own run of the CLI, with its own engine, as it is in a
/// terminal.
void main() {
  late Directory home;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_sim_cli');
  });

  tearDown(() async {
    await home.delete(recursive: true);
  });

  Future<(int, String)> omni(List<String> args) async {
    final out = StringBuffer();
    final code = await OmniCommandRunner(
      out: out,
      engineFactory: (h, {tap}) => OmniEngine.open(
        home: h,
        secrets: secrets,
        tap: tap,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      ),
    ).run(['--home', home.path, 'sim', ...args]);
    return (code, out.toString());
  }

  Future<Map<String, Object?>> ok(List<String> args) async {
    final (code, out) = await omni(args);
    expect(code, 0, reason: '${args.join(' ')}\n$out');
    return jsonDecode(out.substring(out.indexOf('{'))) as Map<String, Object?>;
  }

  test('every verb sends its sim command', () {
    final verbs = OmniCommandRunner(out: StringBuffer()).verbCommands;
    for (final v in [
      'list',
      'new',
      'open',
      'show',
      'save',
      'rename',
      'remove',
      'place',
      'move',
      'rotate',
      'flip',
      'delete',
      'wire',
      'unwire',
      'bend',
      'colour',
      'set',
      'seat',
      'copy',
      'paste',
      'undo',
      'redo',
      'check',
      'nets',
      'program',
      'run',
    ]) {
      expect(verbs['sim $v'], {'sim.$v'}, reason: v);
    }
  });

  test(
    'a blink circuit built from nothing, run, and its LED pin toggles',
    () async {
      final made = await ok(['new', '--name', 'Blink']);
      final id = (made['circuit'] as Map)['id'] as String;
      await ok([
        'place',
        id,
        'resistor',
        '--hole',
        'e10',
        '--prop',
        'ohms=220',
        '--label',
        '220 Ohm',
      ]);
      await ok(['place', id, 'led', '--hole', 'a14', '--prop', 'color=red']);
      await ok(['wire', id, 'board.D9', 'a10', '--bend=-2,9']);
      final wired = await ok(['wire', id, 'b15', 'board.GND']);
      final nets = [
        for (final n in ((wired['circuit'] as Map)['nets'] as List).cast<Map>())
          n['line'],
      ];
      expect(nets, [
        'pin 9 -> r1 (220 Ohm) a',
        'GND -> led1 cathode',
        'r1 (220 Ohm) b -> led1 anode',
      ]);
      expect((wired['circuit'] as Map).containsKey('doc'), isFalse);

      final checked = await ok(['check', id]);
      expect(
        (checked['wiring'] as List).where(
          (w) => (w as Map)['code'] == 'open_pin',
        ),
        isEmpty,
      );

      await ok(['program', id, '--lesson', 'uno-08']);
      final run = await ok(['run', id, '--ms', '3000']);
      final d9 = (run['pins'] as Map)['D9'] as Map;
      expect(d9['changes'], greaterThanOrEqualTo(2));
      expect(run['serial'], contains('Two LEDs, two rates.'));
      final led = (run['parts'] as Map)['led1'] as Map;
      expect(led.containsKey('brightness'), isTrue);

      // A HEX file given on the command line runs the same.
      final hex = File('${home.path}/blink.hex');
      final shown = await ok(['show', id]);
      await hex.writeAsString(
        ((shown['circuit'] as Map)['program'] as Map)['hex'] as String,
      );
      final again = await ok(['run', id, '--hex', hex.path, '--ms', '1200']);
      expect(
        ((again['pins'] as Map)['D9'] as Map)['changes'],
        greaterThanOrEqualTo(2),
      );

      // Saved to a file, it loads with the same nets.
      final file = '${home.path}/blink.json';
      final saved = await ok(['save', id, '--out', file]);
      expect(saved['written'], endsWith('blink.json'));
      final load = loadCircuit(File(file).readAsStringSync());
      expect(load.ok, isTrue, reason: '${load.issues}');
      expect(connectivityOf(load.circuit!), hasLength(3));
      final (_, text) = await omni(['save', id]);
      expect(jsonDecode(text), isA<Map>());
    },
  );

  test(
    'undo and redo across separate runs, and the other edit verbs',
    () async {
      final id =
          ((await ok(['new', '--name', 'Edits']))['circuit'] as Map)['id']
              as String;
      await ok(['place', id, 'led', '--part', 'led1', '--hole', 'e10']);
      await ok(['move', id, 'led1', '--hole', 'e12']);
      await ok(['move', id, 'led1', '--by', '0,1']);
      await ok(['rotate', id, 'led1']);
      await ok(['rotate', id, 'led1', '--by', '270']);
      await ok(['flip', id, 'led1']);
      await ok(['seat', id, 'led1', 'anode=e20', 'cathode=f20']);
      await ok(['set', id, 'led1', 'color', 'green']);
      await ok(['wire', id, 'board.D3', 'a20', '--color', 'blue']);
      await ok(['bend', id, 'w1', '--at', '-2,19']);
      await ok(['colour', id, 'w1', 'yellow']);
      final copied = await omni(['copy', id, 'led1']);
      final clip = File('${home.path}/clip.json')..writeAsStringSync(copied.$2);
      final pasted = await ok([
        'paste',
        id,
        '--clip',
        clip.path,
        '--by',
        '0,4',
      ]);
      expect((pasted['edit'] as Map)['added'], ['led2']);
      await ok(['unwire', id, 'w1']);
      await ok(['delete', id, 'led2']);
      var doc = ((await ok(['show', id]))['circuit'] as Map)['doc'] as Map;
      expect((doc['parts'] as List), hasLength(1));
      expect(doc['wires'], isEmpty);

      await ok(['undo', id]);
      await ok(['undo', id]);
      doc = ((await ok(['show', id]))['circuit'] as Map)['doc'] as Map;
      expect((doc['parts'] as List), hasLength(2));
      expect((doc['wires'] as List), hasLength(1));
      await ok(['redo', id]);
      doc = ((await ok(['show', id]))['circuit'] as Map)['doc'] as Map;
      expect(doc['wires'], isEmpty);

      final (refused, out) = await omni(['set', id, 'led1', 'color', 'pink']);
      expect(refused, 1);
      expect(out, contains('color is one of'));

      await ok(['rename', id, 'Renamed']);
      final list = await ok(['list']);
      expect(((list['circuits'] as List).single as Map)['name'], 'Renamed');
      await ok(['remove', id]);
      expect((await ok(['list']))['circuits'], isEmpty);
    },
  );

  test('a lesson copied to the workbench, and opened', () async {
    final made = await ok(['new', '--lesson', 'uno-06']);
    final id = (made['circuit'] as Map)['id'] as String;
    expect((made['circuit'] as Map)['program'], {
      'label': 'A button turns the LED on',
      'kind': 'hex',
    });
    final opened = await ok(['open', id, '--full']);
    expect((opened['circuit'] as Map)['canUndo'], isFalse);
    final nets = await ok(['nets', id]);
    expect(nets['nets'], hasLength(4));
  });
}
