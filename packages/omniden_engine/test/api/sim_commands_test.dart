import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart' show connectivityOf, loadCircuit;
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

void main() {
  late Directory home;
  late OmniEngine engine;

  Future<OmniEngine> open(String dir) => OmniEngine.open(
    home: Directory('${home.path}/$dir'),
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
  );

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_sim');
    engine = await open('engine');
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
    OmniEngine? on,
  ]) async {
    final r = await (on ?? engine).handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: ${jsonEncode(r)}');
    return r;
  }

  Future<Map<String, Object?>> error(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isFalse, reason: jsonEncode(r));
    return r['error']! as Map<String, Object?>;
  }

  Map<String, Object?> circuitOf(Map<String, Object?> r) =>
      r['circuit']! as Map<String, Object?>;

  List<String> netLines(Map<String, Object?> c) => [
    for (final n in (c['nets'] as List).cast<Map>())
      (n['pins'] as List).join(' '),
  ];

  /// A blink circuit: D9 through a resistor to an LED to ground.
  Future<String> blink() async {
    final c = circuitOf(await call('sim.new', {'name': 'Blink'}));
    final id = c['id']! as String;
    await call('sim.place', {
      'id': id,
      'kind': 'resistor',
      'hole': 'e10',
      'props': {'ohms': 220},
    });
    await call('sim.place', {'id': id, 'kind': 'led', 'hole': 'a14'});
    await call('sim.wire', {'id': id, 'from': 'board.D9', 'to': 'a10'});
    await call('sim.wire', {'id': id, 'from': 'b15', 'to': 'board.GND'});
    return id;
  }

  test('new, list, open and show', () async {
    final r = await call('sim.new', {'name': 'First', 'board': 'uno'});
    final c = circuitOf(r);
    expect(c['id'], 'c1');
    expect(c['name'], 'First');
    expect(c['board'], 'uno');
    expect(c['canUndo'], isFalse);
    expect((c['file'] as Map)['format'], 1);
    expect((c['doc'] as Map)['breadboard'], 'half');
    await call('sim.new', {'name': 'Second'});
    final list = (await call('sim.list'))['circuits'] as List;
    expect(list.map((c) => (c as Map)['id']), ['c2', 'c1']);
    expect((list.last as Map)['parts'], 0);
    final shown = circuitOf(await call('sim.show', {'id': 'c1'}));
    expect(shown['name'], 'First');
    expect((await error('sim.show', {'id': 'c9'}))['type'], 'not_found');
    expect(
      (await error('sim.new', {'board': 'nope'}))['message'],
      contains('no board'),
    );
  });

  test('every edit verb changes the document and its nets', () async {
    final id = await blink();
    var c = circuitOf(await call('sim.show', {'id': id}));
    expect(netLines(c), [
      'board.D9 r1.a',
      'board.GND led1.cathode',
      'r1.b led1.anode',
    ]);
    expect((c['pins'] as Map)['led1.anode'], 'seated');
    expect(((c['nets'] as List).first as Map)['line'], 'pin 9 -> r1 a');
    await call('sim.place', {'id': id, 'kind': 'button', 'part': 'btn'});
    await call('sim.move', {'id': id, 'part': 'btn', 'dx': 0, 'dy': 2});
    await call('sim.rotate', {'id': id, 'part': 'btn'});
    await call('sim.flip', {'id': id, 'part': 'led1'});
    await call('sim.bend', {
      'id': id,
      'wire': 'w1',
      'bends': [
        [-2, 9],
      ],
    });
    await call('sim.colour', {'id': id, 'wire': 'w1', 'color': 'orange'});
    await call('sim.set', {
      'id': id,
      'part': 'r1',
      'name': 'ohms',
      'value': 330,
    });
    await call('sim.seat', {
      'id': id,
      'part': 'btn',
      'pins': {'a': 'f20', 'b': 'f22'},
    });
    final clip = (await call('sim.copy', {
      'id': id,
      'parts': ['r1'],
    }))['clip'];
    final pasted = await call('sim.paste', {
      'id': id,
      'clip': clip,
      'dx': 0,
      'dy': 8,
    });
    expect((pasted['edit'] as Map)['added'], ['r2']);
    await call('sim.unwire', {'id': id, 'wire': 'w2'});
    c = circuitOf(
      await call('sim.delete', {
        'id': id,
        'parts': ['btn'],
      }),
    );
    final doc = c['doc']! as Map;
    expect((doc['parts'] as List).map((p) => (p as Map)['id']), [
      'r1',
      'led1',
      'r2',
    ]);
    final w1 = (doc['wires'] as List).cast<Map>().single;
    expect(w1['color'], 'orange');
    expect(w1['bends'], [
      [-2, 9],
    ]);
    // The LED, flipped, has its cathode where its anode was.
    expect(netLines(c), contains('r1.b led1.cathode'));
    expect(
      (await error('sim.wire', {
        'id': id,
        'from': 'board.D9',
        'to': 'a14',
      }))['message'],
      contains('already holds'),
    );
  });

  test(
    'undo and redo, saved at once, and kept after the engine closes',
    () async {
      final id = await blink();
      final full = circuitOf(await call('sim.show', {'id': id}))['doc'];
      var c = circuitOf(await call('sim.undo', {'id': id}));
      expect((c['doc'] as Map)['wires'], hasLength(1));
      expect(c['canRedo'], isTrue);
      await engine.close();
      engine = await open('engine');
      c = circuitOf(await call('sim.show', {'id': id}));
      expect((c['doc'] as Map)['wires'], hasLength(1));
      c = circuitOf(await call('sim.redo', {'id': id}));
      expect(jsonEncode(c['doc']), jsonEncode(full));
      for (var i = 0; i < 4; i++) {
        await call('sim.undo', {'id': id});
      }
      c = circuitOf(await call('sim.show', {'id': id}));
      expect((c['doc'] as Map)['parts'], isEmpty);
      expect(c['canUndo'], isFalse);
      expect(
        (await error('sim.undo', {'id': id}))['message'],
        'Nothing to undo.',
      );
      // A new edit drops what was undone.
      await call('sim.place', {'id': id, 'kind': 'led'});
      c = circuitOf(await call('sim.show', {'id': id}));
      expect(c['canRedo'], isFalse);
      // Opening starts a fresh history.
      c = circuitOf(await call('sim.open', {'id': id}));
      expect(c['canUndo'], isFalse);
      expect((c['doc'] as Map)['parts'], hasLength(1));
    },
  );

  test('a lesson opens as a copy with its program, and the lesson stays as '
      'it was', () async {
    final before = await call('learn.show', {'id': 'uno-06', 'program': true});
    final c = circuitOf(await call('sim.new', {'lesson': 'uno-06'}));
    expect(c['from'], 'lesson uno-06');
    expect(c['name'], 'A button turns the LED on');
    expect((c['program'] as Map)['kind'], 'hex');
    final id = c['id']! as String;
    final opened = circuitOf(await call('sim.open', {'id': id}));
    expect((opened['program'] as Map)['hex'], (before['lesson'] as Map)['hex']);
    final lesson = loadCircuit((before['lesson'] as Map)['circuit'] as String)
        .orThrow;
    expect(
      connectivityOf(loadCircuit(jsonEncode(opened['file'])).orThrow)
          .map((g) => (g.toList()..sort()).join())
          .toSet(),
      connectivityOf(lesson).map((g) => (g.toList()..sort()).join()).toSet(),
    );
    await call('sim.delete', {
      'id': id,
      'parts': ['led1'],
    });
    final after = await call('learn.show', {'id': 'uno-06', 'program': true});
    expect(
      (after['lesson'] as Map)['circuit'],
      (before['lesson'] as Map)['circuit'],
    );
    final ex = circuitOf(
      await call('sim.new', {'lesson': 'uno-06', 'exercise': 1}),
    );
    expect(ex['from'], 'lesson uno-06 exercise 1');
  });

  test('check finds an open pin and a loose wire, and nets says what is '
      'joined', () async {
    final id = await blink();
    await call('sim.place', {
      'id': id,
      'kind': 'servo',
      'part': 's1',
      'at': [0, 40],
    });
    await call('sim.wire', {'id': id, 'from': 'board.D3', 'to': 'j28'});
    final r = await call('sim.check', {'id': id});
    final wiring = (r['wiring'] as List).cast<Map>();
    expect(
      wiring.where((w) => w['code'] == 'open_pin').map((w) => w['message']),
      // Named as a person names the part, never by its id.
      contains(startsWith('Servo 1 signal is in no hole')),
    );
    expect(wiring.map((w) => w['code']), contains('loose_wire'));
    expect(r['problems'], isA<List>());
    final nets = (await call('sim.nets', {'id': id}))['nets'] as List;
    expect(nets, hasLength(3));
  });

  test('save gives the file, and run toggles the LED pin with a lesson '
      'program', () async {
    final id = await blink();
    final saved = await call('sim.save', {'id': id});
    final load = loadCircuit(saved['text']! as String);
    expect(load.ok, isTrue);
    await call('sim.program', {'id': id, 'lesson': 'uno-08'});
    final r = await call('sim.run', {'id': id, 'ms': 2200});
    final d9 = (r['pins'] as Map)['D9'] as Map;
    expect(d9['changes'], greaterThanOrEqualTo(4));
    expect(r['serial'], contains('Two LEDs, two rates.'));
    expect((r['parts'] as Map)['led1'], isA<Map>());
    // With no program, the circuit runs on its own.
    final none = circuitOf(await call('sim.new', {}))['id'];
    final idle = await call('sim.run', {'id': none, 'ms': 10});
    expect(idle['serial'], '');
    expect((await error('sim.run', {'id': id, 'ms': 0}))['type'], 'invalid');
  });

  test('a sketch runs on the interpreter', () async {
    final id = await blink();
    final r = await call('sim.run', {
      'id': id,
      'ms': 1000,
      'sketch':
          'void setup() { pinMode(9, OUTPUT); Serial.begin(9600); '
          'Serial.println("hi"); }\n'
          'void loop() { digitalWrite(9, HIGH); delay(100); '
          'digitalWrite(9, LOW); delay(100); }\n',
    });
    expect(r['serial'], contains('hi'));
    expect(((r['pins'] as Map)['D9'] as Map)['changes'], greaterThan(4));
  });

  test('backups keep the circuits, merged or replaced', () async {
    final id = await blink();
    await call('sim.program', {'id': id, 'hex': ':00000001FF\n'});
    final backup = (await call('config.export'))['backup']! as Map;
    final circuits = (backup['circuits'] as List).cast<Map>();
    expect(circuits.single['id'], id);
    expect((circuits.single['program'] as Map)['hex'], ':00000001FF\n');

    final other = await open('other');
    addTearDown(other.close);
    // The backup's own c1, here and renamed: made at the same moment, so a
    // second import takes it over by id. A c1 made here in the same second
    // would too, but whether two calls share a second depends on the
    // machine's speed, so the test does not lean on it.
    await call('config.import', {'backup': backup}, other);
    await call('sim.rename', {'id': id, 'name': 'Mine'}, other);
    await call('config.import', {'backup': backup}, other);
    var list = (await call('sim.list', const {}, other))['circuits'] as List;
    expect(list, hasLength(1), reason: 'the backup c1 replaced mine by id');
    expect((list.single as Map)['name'], 'Blink');
    final shown = circuitOf(await call('sim.show', {'id': id}, other));
    expect(
      netLines(shown),
      netLines(circuitOf(await call('sim.show', {'id': id}))),
    );
    await call('sim.new', {'name': 'Another'}, other);
    await call('config.import', {'backup': backup, 'mode': 'replace'}, other);
    list = (await call('sim.list', const {}, other))['circuits'] as List;
    expect(list.map((c) => (c as Map)['name']), ['Blink']);
    final bad = {
      ...backup,
      'circuits': [
        {
          'id': 'x',
          'name': 'x',
          'circuit': {'format': 9},
        },
      ],
    };
    final r = await other.handle('config.import', {'backup': bad});
    expect(r['ok'], isFalse);
  });

  test('an agent reads at read level and edits at setup level', () {
    for (final c in [
      'sim.list',
      'sim.show',
      'sim.save',
      'sim.nets',
      'sim.check',
      'sim.copy',
      'sim.run',
    ]) {
      expect(agentRefusal(c, const {'id': 'c1'}, AgentAccess.read), isNull);
    }
    for (final c in [
      'sim.new',
      'sim.open',
      'sim.place',
      'sim.wire',
      'sim.delete',
      'sim.undo',
      'sim.redo',
      'sim.set',
      'sim.program',
      'sim.remove',
    ]) {
      expect(
        agentRefusal(c, const {'id': 'c1'}, AgentAccess.read),
        isNotNull,
        reason: c,
      );
      expect(agentRefusal(c, const {'id': 'c1'}, AgentAccess.setup), isNull);
    }
  });

  test('a new circuit with no name is the next free Circuit N, on the '
      'board used last, and its board changes as an edit', () async {
    final first = circuitOf(await call('sim.new', const {}));
    expect(first['name'], 'Circuit 1');
    expect(first['board'], 'uno');
    final id = first['id']! as String;
    final nano = circuitOf(
      await call('sim.set', {
        'id': id,
        'part': 'board',
        'name': 'board',
        'value': 'nano',
      }),
    );
    expect(nano['board'], 'nano');
    expect(nano['canUndo'], isTrue);
    expect(
      (await error('sim.set', {
        'id': id,
        'part': 'board',
        'name': 'board',
        'value': 'nope',
      }))['message'],
      contains('no board'),
    );
    final second = circuitOf(await call('sim.new', const {}));
    expect(second['name'], 'Circuit 2');
    expect(second['board'], 'nano');
    // A name given, or a gap in the numbers, is kept to.
    await call('sim.rename', {'id': id, 'name': 'Lamp'});
    expect(circuitOf(await call('sim.new', const {}))['name'], 'Circuit 1');
    expect(circuitOf(await call('sim.new', {'name': 'Mine'}))['name'], 'Mine');
    final back = circuitOf(await call('sim.undo', {'id': id}));
    expect(back['board'], 'uno');
  });

  test('rename and remove', () async {
    final id = await blink();
    expect(
      circuitOf(await call('sim.rename', {'id': id, 'name': 'Lamp'}))['name'],
      'Lamp',
    );
    await call('sim.remove', {'id': id});
    expect((await call('sim.list'))['circuits'], isEmpty);
  });
}
