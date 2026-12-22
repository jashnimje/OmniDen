@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 180))
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `omni session`: a live session driven verb by verb through a running
/// hub, and a headless run in one CLI process with no hub.
void main() {
  late Directory home;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_session_cli');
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
    ).run(['--home', home.path, 'session', ...args]);
    return (code, out.toString());
  }

  Future<Map<String, Object?>> ok(List<String> args) async {
    final (code, out) = await omni(args);
    expect(code, 0, reason: '${args.join(' ')}\n$out');
    return jsonDecode(out.substring(out.indexOf('{'))) as Map<String, Object?>;
  }

  test('every verb sends its session command, with help', () {
    final runner = OmniCommandRunner(out: StringBuffer());
    final verbs = runner.verbCommands;
    final sent = <String>{
      for (final MapEntry(:key, :value) in verbs.entries)
        if (key.startsWith('session ')) ...value,
    };
    expect(sent, containsAll(SessionCommand.all));
    final group = runner.commands['session']!;
    for (final v in group.subcommands.values) {
      expect(v.description, isNotEmpty, reason: v.name);
    }
  });

  group('through a running hub', () {
    late OmniEngine engine;
    late LocalServer server;

    setUp(() async {
      engine = await OmniEngine.open(
        home: home,
        secrets: secrets,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );
      server = await LocalServer.start(engine, home: home);
    });

    tearDown(() async {
      await server.close();
      await engine.close();
    });

    test('opens, runs, presses, types, steps and closes a session', () async {
      final opened = await ok(['open', 'uno-06']);
      final s = opened['session'] as Map;
      expect(s['target'], 'sim.chip');
      expect(opened['note'], isNull, reason: 'a hub keeps it open');
      final id = '${s['id']}';
      final listed = await ok(['list']);
      expect(
        [for (final s in listed['sessions'] as List) (s as Map)['id']],
        [id],
      );
      expect(((await ok(['run', id]))['session'] as Map)['state'], 'running');
      await ok(['press', id, 'btn']);
      await ok(['release', id, 'btn']);
      await ok(['send', id, 'hello']);
      final paused = await ok(['pause', id]);
      expect((paused['session'] as Map)['state'], 'paused');
      final at = (paused['session'] as Map)['t'] as int;
      final stepped = await ok(['step', id, '--count', '5']);
      expect((stepped['session'] as Map)['t'], greaterThan(at));
      await ok(['set', id, 'btn', 'pressed', 'true']);
      final ran = await ok(['run', id, '--for', '200ms']);
      expect((ran['session'] as Map)['ms'], 200);
      final sped = await ok(['speed', id, '2']);
      expect((sped['session'] as Map)['speed'], 2);
      final checked = await ok(['check', id]);
      expect((checked['check'] as Map)['passed'], isA<bool>());
      await ok(['reset', id]);
      await ok(['stop', id]);
      final closed = await ok(['close', id]);
      expect(closed['closed'], id);
      final (code, out) = await omni(['pause', id]);
      expect(code, 1);
      expect(out, contains('not_found'));
    });

    test('watch prints the session\'s events as JSON lines', () async {
      final id = '${((await ok(['open', 'uno-05']))['session'] as Map)['id']}';
      await ok(['run', id]);
      final (code, out) = await omni([
        'watch',
        id,
        '--frames',
        '5',
        '--pins',
        'D9',
        '--seconds',
        '1',
      ]);
      expect(code, 0, reason: out);
      final events = [
        for (final line in const LineSplitter().convert(out))
          if (line.startsWith('{')) jsonDecode(line) as Map<String, Object?>,
      ];
      expect(events, isNotEmpty);
      expect(events.every((e) => e['session'] == id), isTrue);
      expect(events.map((e) => e['kind']), contains(SessionKind.frame));
      await ok(['close', id]);
    });

    test('the network verbs reach a board with a radio', () async {
      final id =
          '${((await ok(['open', 'esp32-08']))['session'] as Map)['id']}';
      await ok(['run', id]);
      final fetched = await ok(['fetch', id, '/']);
      expect((fetched['session'] as Map)['done'], isA<bool>());
      final published = await ok(['publish', id, 'omni/test', 'on']);
      expect((published['session'] as Map)['done'], isA<bool>());
      final (code, out) = await omni(['ble', id, 'connect']);
      expect(code, anyOf(0, 1), reason: out);
      expect(out, contains('session'));
      await ok(['close', id]);
    });
  });

  group('with no hub', () {
    test('run --for opens, runs, prints and closes in one process', () async {
      final r = await ok(['run', 'uno-01', '--for', '500ms']);
      expect(r['target'], 'sim.chip');
      expect(r['ms'], 500);
      expect(r['pins'], isA<Map>());
    });

    test('run --for --watch prints events then the result', () async {
      final (code, out) = await omni([
        'run',
        'uno-05',
        '--for',
        '300ms',
        '--watch',
      ]);
      expect(code, 0, reason: out);
      final lines = const LineSplitter().convert(out);
      final events = [
        for (final l in lines)
          if (l.startsWith('{"event"')) jsonDecode(l) as Map<String, Object?>,
      ];
      expect(events.map((e) => e['kind']), contains(SessionKind.state));
      expect(events.map((e) => e['kind']), contains(SessionKind.serial));
      expect(out, contains('"serial"'));
    });

    test('open says the session closes with the command', () async {
      final r = await ok(['open', 'uno-01']);
      expect(r['note'], contains('omni hub'));
    });

    test('a circuit file runs on the interpreter target', () async {
      final f = File('${home.path}/c.yaml')
        ..writeAsStringSync('format: 1\nboard: uno\nparts: []\nnets: []\n');
      final sketch = File('${home.path}/s.ino')
        ..writeAsStringSync(
          'void setup() { Serial.begin(9600); Serial.println("ok"); }\n'
          'void loop() {}\n',
        );
      final r = await ok([
        'run',
        f.path,
        '--sketch',
        sketch.path,
        '--for',
        '1s',
      ]);
      expect(r['target'], 'sim.interp');
      expect(r['serial'], contains('ok'));
    });

    test('a bad time or a missing session is a usage error', () async {
      await expectLater(
        omni(['run', 'uno-01', '--for', 'soon']),
        throwsA(
          isA<UsageException>().having((e) => e.message, 'm', contains('2s')),
        ),
      );
      await expectLater(
        omni(['run', 'uno-01']),
        throwsA(isA<UsageException>()),
      );
    });
  });
}
