@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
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
    expect(verbs['sim rewire'], {'sim.wire'});
    for (final v in [
      'hide',
      'unhide',
      'lock',
      'unlock',
      'disable',
      'enable',
      'group',
      'ungroup',
      'order',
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
      // One end moved, its colour and bend kept, as one edit.
      await ok(['rewire', id, 'w1', '--to', 'a22']);
      final moved =
          (((await ok(['show', id]))['circuit'] as Map)['doc'] as Map)['wires']
              as List;
      expect((moved.single as Map)['to'], 'a22');
      expect((moved.single as Map)['color'], 'yellow');
      expect((moved.single as Map)['bends'], [
        [-2, 19],
      ]);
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

  test(
    'layers from the CLI: hide, lock, turn off, group and order, each '
    'undone, kept through a reopen, a saved file and a copy of a lesson',
    () async {
      final made = await ok(['new', '--lesson', 'uno-06']);
      final id = (made['circuit'] as Map)['id'] as String;
      Future<Map> show() async =>
          ((await ok(['show', id]))['circuit'] as Map)['doc'] as Map;
      final parts = [
        for (final p in (await show())['parts'] as List) (p as Map)['id'],
      ];
      final wires = [
        for (final w in (await show())['wires'] as List) (w as Map)['id'],
      ];
      final a = '${parts[0]}', b = '${parts[1]}', w = '${wires[0]}';
      await ok(['hide', id, w, 'breadboard']);
      await ok(['lock', id, 'board']);
      await ok(['disable', id, a]);
      await ok(['group', id, a, b, '--name', 'pair']);
      await ok(['order', id, a, '--to', 'front']);
      final (locked, why) = await omni(['move', id, 'board', '--by', '1,0']);
      expect(locked, 1);
      expect(why, contains('locked'));

      // Each run is a fresh engine on the same home: a reopen.
      var d = await show();
      Map part(String x) =>
          (d['parts'] as List).cast<Map>().firstWhere((p) => p['id'] == x);
      expect(part(a)['disabled'], isTrue);
      expect(part(a)['group'], 'pair');
      expect((d['parts'] as List).cast<Map>().last['id'], a);
      expect(d['boardLayer'], {'locked': true});
      expect(d['breadboardLayer'], {'hidden': true});

      // A saved file, read back as a new circuit, keeps every key.
      final saved = await ok(['save', id]);
      final file = File('${home.path}/layers.json')
        ..writeAsStringSync('${saved['text'] ?? jsonEncode(saved)}');
      final copy = await ok(['new', '--file', file.path]);
      final copyId = (copy['circuit'] as Map)['id'] as String;
      final copied =
          ((await ok(['show', copyId]))['circuit'] as Map)['doc'] as Map;
      expect(copied['parts'], d['parts']);
      expect(copied['wires'], d['wires']);
      expect(copied['boardLayer'], d['boardLayer']);

      // And the turned-off part is out of the nets the run uses.
      final nets = await ok(['nets', id]);
      expect('${nets['nets']}', isNot(contains('$a.')));

      for (final v in ['ungroup', 'enable', 'unlock', 'unhide']) {
        await ok([
          v,
          id,
          if (v == 'ungroup') 'pair' else a,
          if (v == 'unlock') 'board',
          if (v == 'unhide') w,
        ]);
      }
      for (var i = 0; i < 9; i++) {
        await ok(['undo', id]);
      }
      d = await show();
      expect(part(a)['disabled'], isNull);
      expect(d['boardLayer'], isNull);
    },
  );

  test('sim run takes what the Network tool and serial monitor do part '
      'way, and prints what the network did', () async {
    final made = await ok(['new', '--lesson', 'esp32-08']);
    final id = '${(made['circuit']! as Map)['id']}';
    final r = await ok([
      'run',
      id,
      '--ms',
      '5000',
      '--serial',
      '300:den-broker-1',
      '--publish',
      '4000:den/light/set=on',
      '--fetch',
      '4500:/',
    ]);
    final network = r['network']! as Map;
    final broker = network['broker']! as Map;
    expect([
      for (final m in broker['messages']! as List) (m as Map)['payload'],
    ], containsAllInOrder(['on', 'on']));
    expect(network['pages'], hasLength(1));
    await expectLater(
      omni(['run', id, '--ble', '100:wave']),
      throwsA(
        isA<UsageException>().having(
          (e) => e.message,
          'message',
          contains('--ble is MS:connect'),
        ),
      ),
    );
  });
}
