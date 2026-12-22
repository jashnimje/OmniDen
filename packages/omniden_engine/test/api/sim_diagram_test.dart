@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart'
    show connectivityOf, diagramProblems, importDiagramText, BenchDoc;
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// The docs' example with a part that has no model yet and the file's own
/// serial monitor settings.
final _diagram = jsonEncode({
  'version': 1,
  'author': 'A Learner',
  'editor': 'wokwi',
  'parts': [
    {'type': 'wokwi-arduino-uno', 'id': 'uno', 'top': 160, 'left': 0},
    {
      'type': 'wokwi-led',
      'id': 'led1',
      'left': 100,
      'top': 50,
      'attrs': {'color': 'green'},
    },
    {'type': 'wokwi-7segment', 'id': 'seg1', 'left': 200, 'top': 0},
  ],
  'connections': [
    ['led1:A', 'uno:13', 'green', <Object?>[]],
    ['led1:C', 'uno:GND.1', 'black', <Object?>[]],
    ['seg1:A', 'uno:2', 'green', <Object?>[]],
  ],
  'serialMonitor': {'display': 'always'},
});

void main() {
  late Directory home;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_sim_diagram');
  });

  tearDown(() async {
    await home.delete(recursive: true);
  });

  Future<OmniEngine> open() => OmniEngine.open(
    home: home,
    secrets: secrets,
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
  );

  group('sim.import and sim.export', () {
    test('a diagram.json file becomes a circuit, with its warnings, and '
        'goes back out as it came', () async {
      final engine = await open();
      final r = await engine.handle('sim.import', {
        'text': _diagram,
        'name': 'From online',
      });
      expect(r['ok'], isTrue, reason: jsonEncode(r));
      expect(r['format'], 'diagram');
      final c = r['circuit']! as Map;
      expect(c['name'], 'From online');
      expect(c['from'], 'import diagram');
      expect(
        [
          for (final n in c['nets'] as List)
            ((n as Map)['pins'] as List).join(' '),
        ],
        ['board.D13 led1.anode', 'board.GND led1.cathode'],
      );
      final warnings = [for (final w in r['warnings']! as List) (w as Map)];
      expect(
        warnings.map((w) => w['message']).join('\n'),
        contains('No model yet for wokwi-7segment'),
      );

      final id = c['id']! as String;
      final out = await engine.handle('sim.export', {
        'id': id,
        'format': 'diagram',
      });
      expect(out['ok'], isTrue, reason: jsonEncode(out));
      expect(jsonDecode(out['text']! as String), jsonDecode(_diagram));
      expect(diagramProblems(jsonDecode(out['text']! as String)), isEmpty);

      // An edit after the import is in the export, and the rest is kept.
      final moved = await engine.handle('sim.colour', {
        'id': id,
        'wire': 'w1',
        'color': 'yellow',
      });
      expect(moved['ok'], isTrue, reason: jsonEncode(moved));
      final again = jsonDecode(
        (await engine.handle('sim.export', {'id': id}))['text']! as String,
      ) as Map;
      expect((again['connections'] as List).first, [
        'led1:A',
        'uno:13',
        'yellow',
        <Object?>[],
      ]);
      expect(again['serialMonitor'], {'display': 'always'});

      // Our own format, from the same command.
      final file = await engine.handle('sim.export', {
        'id': id,
        'format': 'circuit',
      });
      expect(jsonDecode(file['text']! as String)['format'], 1);
      await engine.close();
    });

    test(
      'a lesson circuit exports as valid diagram.json with its nets',
      () async {
        final engine = await open();
        final made = await engine.handle('sim.new', {'lesson': 'uno-06'});
        expect(made['ok'], isTrue, reason: jsonEncode(made));
        final id = (made['circuit']! as Map)['id']! as String;
        final doc = BenchDoc.fromState(
          ((made['circuit']! as Map)['doc']! as Map).cast<String, Object?>(),
        );
        final out = await engine.handle('sim.export', {'id': id});
        final text = out['text']! as String;
        expect(diagramProblems(jsonDecode(text)), isEmpty);
        final back = importDiagramText(text).doc;
        expect(
          connectivityOf(back.toCircuit()),
          connectivityOf(doc.toCircuit()),
        );
        await engine.close();
      },
    );

    test(
      'the format is told from the text, and a wrong one is refused',
      () async {
        final engine = await open();
        final circuit = await engine.handle('sim.import', {
          'text': 'format: 1\nboard: uno\nparts: []\nnets: []\n',
        });
        expect(circuit['ok'], isTrue, reason: jsonEncode(circuit));
        expect(circuit['format'], 'circuit');
        final bad = await engine.handle('sim.import', {'text': '[1, 2]'});
        expect(bad['ok'], isFalse);
        expect(
          (bad['error']! as Map)['message'],
          contains('neither diagram.json nor a circuit file'),
        );
        final broken = await engine.handle('sim.import', {
          'text': '{"parts": 3, "connections": []}',
          'format': 'diagram',
        });
        expect(broken['ok'], isFalse);
        final wrong = await engine.handle('sim.export', {
          'id': (circuit['circuit']! as Map)['id'],
          'format': 'svg',
        });
        expect(wrong['ok'], isFalse);
        await engine.close();
      },
    );

    test('an agent imports at setup and exports at read', () {
      expect(agentRefusal('sim.export', const {}, AgentAccess.read), isNull);
      expect(agentRefusal('sim.import', const {}, AgentAccess.read), isNotNull);
      expect(agentRefusal('sim.import', const {}, AgentAccess.setup), isNull);
    });
  });

  group('omni sim import and export', () {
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

    test('import tells the format from the file, and export writes '
        'diagram.json to a file', () async {
      final file = File('${home.path}/diagram.json')
        ..writeAsStringSync(_diagram);
      final (code, out) = await omni(['import', file.path]);
      expect(code, 0, reason: out);
      final r = jsonDecode(out.substring(out.indexOf('{'))) as Map;
      final id = (r['circuit'] as Map)['id'] as String;
      expect(r['format'], 'diagram');
      expect('${r['warnings']}', contains('No model yet for wokwi-7segment'));

      final path = '${home.path}/out.json';
      final (code2, out2) = await omni([
        'export',
        id,
        '--format',
        'diagram',
        '--out',
        path,
      ]);
      expect(code2, 0, reason: out2);
      expect(jsonDecode(File(path).readAsStringSync()), jsonDecode(_diagram));

      final (code3, out3) = await omni(['export', id]);
      expect(code3, 0, reason: out3);
      expect(out3, contains('"wokwi-7segment"'));

      final plain = File('${home.path}/notes.txt')..writeAsStringSync('hi');
      await expectLater(
        omni(['import', plain.path]),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'message',
            contains('neither diagram.json nor a circuit file'),
          ),
        ),
      );
    });
  });
}
