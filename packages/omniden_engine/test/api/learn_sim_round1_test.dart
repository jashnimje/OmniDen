import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/learn/wire_steps.dart';
import 'package:omniden_interp/omniden_interp.dart' as interp show PinMode;
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_round1');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: jsonEncode(r));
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

  String idOf(Map<String, Object?> r) => '${(r['circuit']! as Map)['id']}';

  Future<String> titleInFile(String id) async {
    final saved = await call('sim.save', {'id': id});
    return '${(jsonDecode(saved['text']! as String) as Map)['title']}';
  }

  group('learn', () {
    test('next with an unknown track is not found, as list is', () async {
      expect(
        (await error('learn.next', {'track': 'bogus'}))['type'],
        'not_found',
      );
      expect((await call('learn.next', {'track': 'uno'}))['next'], 'uno-01');
    });

    test('a track and a number with no space find two-digit lessons', () async {
      expect(
        ((await call('learn.show', {'id': 'uno10'}))['lesson'] as Map)['id'],
        'uno-10',
      );
      expect(
        ((await call('learn.show', {'id': 'uno6'}))['lesson'] as Map)['id'],
        'uno-06',
      );
      expect(
        ((await call('learn.show', {'id': 'uno 21'}))['lesson'] as Map)['id'],
        'uno-21',
      );
    });

    test('an import dry run lists what the real run does', () async {
      final from = Directory('${home.path}/sketches')..createSync();
      for (final name in ['05_a', '05_b']) {
        Directory('${from.path}/$name').createSync();
        File('${from.path}/$name/$name.ino')
            .writeAsStringSync('void setup(){}');
      }
      final dry = await call('learn.import', {
        'from': from.path,
        'dryRun': true,
      });
      final real = await call('learn.import', {'from': from.path});
      expect(dry['imported'], real['imported']);
      expect(dry['alreadyDone'], real['alreadyDone']);
      expect((real['imported'] as List).length, 1);
    });
  });

  group('sim', () {
    test('rename changes the title in the saved file too', () async {
      final id = idOf(await call('sim.new', {'name': 'First'}));
      await call('sim.rename', {'id': id, 'name': 'Second'});
      expect(await titleInFile(id), 'Second');
      expect(
        (await error('sim.rename', {'id': id, 'name': '   '}))['type'],
        'invalid',
      );
    });

    test('a lesson copy with a name of its own carries that title', () async {
      final id = idOf(
        await call('sim.new', {'lesson': 'uno-02', 'name': 'Mine'}),
      );
      expect(await titleInFile(id), 'Mine');
    });

    test('arguments of the wrong type are invalid, not internal', () async {
      expect(
        (await error('sim.new', {
          'program': {'hex': 5},
        }))['type'],
        'invalid',
      );
      final id = idOf(await call('sim.new', {}));
      expect(
        (await error('sim.wire', {
          'id': id,
          'from': 'board.D9',
          'to': 'a10',
          'color': 5,
        }))['type'],
        'invalid',
      );
      expect(
        (await error('sim.paste', {'id': id, 'clip': 'x'}))['type'],
        'invalid',
      );
    });
  });

  for (final (board, pin) in [('uno', 9), ('esp32', 4), ('pico_w', 15)]) {
    test('analogWrite makes a wave on $board pin $pin', () {
      final sim = Simulation.load(
        'format: 1\ntitle: t\nboard: $board\nparts: []\nnets: []\n',
      );
      sim.historyLimit = 1 << 20;
      final hal = SimHal(sim, List.filled(1024, 0xff));
      hal.pinMode(pin, interp.PinMode.output);
      hal.analogWrite(pin, 128, 256);
      hal.advance(20000);
      expect(sim.history(pin).length, greaterThan(15));
    });
  }

  group('wiring steps', () {
    Circuit circuit(String nets, {String parts = ''}) => loadCircuit('''
format: 1
board: uno
parts:
  - {id: r1, kind: resistor, props: {ohms: 220}}
  - {id: led1, kind: led, label: Red}
$parts
nets:
$nets
''').circuit!;

    test('a run listed from the part still reads from the pin', () {
      final steps = wireSteps(
        circuit('''
  - [led1.anode, r1.b]
  - [board.D9, r1.a]
  - [led1.cathode, board.GND]
'''),
      );
      expect(steps.first.line, 'pin 9 -> 220 Ohm resistor -> Red LED long leg');
    });

    test('a supply branching to two parts is not turned round', () {
      final c = loadCircuit('''
format: 1
board: uno
parts:
  - {id: r1, kind: resistor, props: {ohms: 330}}
  - {id: r2, kind: resistor, props: {ohms: 100}}
nets:
  - [board.5V, r1.a, r2.a]
  - [r1.b, r2.b, board.GND]
''').circuit!;
      final first = wireSteps(c).first.line;
      expect(first, startsWith('5V -> '));
    });
  });
}
