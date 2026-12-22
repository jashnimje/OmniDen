@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 90))
library;

import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';
import '../support/virtual_board.dart';

/// A finished project joining the home: the circuit's parts set up on the
/// pins it uses, on the real firmware core built natively as the virtual
/// board, over loopback UDP.
Future<void> main() async {
  final noCompiler = await VirtualBoard.build() == null;
  late Directory home;
  late OmniEngine engine;
  VirtualBoard? board;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_project_home');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      discoveryTargets: () async => [InternetAddress.loopbackIPv4],
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
  });

  tearDown(() async {
    await board?.stop();
    board = null;
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> call(
    String command,
    Map<String, Object?> args,
  ) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: ${jsonEncode(r)}');
    return r;
  }

  test('a board in the home takes the circuit\'s parts on their pins, beside '
      'the pins it has, and the project says it joined', () async {
    board = await VirtualBoard.start(
      node: 'porch_board',
      udp: true,
      helloEveryMs: 60000,
    );
    await call('device.add', {
      'id': 'porch',
      'driver': 'omniden_board',
      'host': '127.0.0.1',
      'port': board!.udpPort,
    });
    await call('board.pins', {
      'id': 'porch',
      'pins': {
        'bell': {'pin': 4, 'mode': 'in_pullup', 'kind': 'button'},
      },
    });
    await call('project.new', {'lesson': 'uno-10'});
    await call('project.require.add', {
      'id': 'p1',
      'text': 'The LED lights when someone walks up',
      'check': {
        'kind': 'pin',
        'run_ms': 3000,
        'steps': [
          {'at_ms': 1000, 'set': 'pir', 'control': 'motion', 'value': true},
        ],
        'expect': [
          {'pin': 'D9', 'at_ms': 2000, 'level': 'high'},
        ],
        'prompt': 'Walk up to it',
      },
    });
    final plan = await call('project.home', {'id': 'p1'});
    final pins = (plan['boardPins'] as Map).cast<String, Object?>();
    expect(pins.values.map((p) => (p as Map)['kind']), contains('motion'));
    final r = await call('project.home.apply', {'id': 'p1', 'device': 'porch'});
    expect(r['device'], 'porch');
    final device = (await call('device.get', {'id': 'porch'}))['device'] as Map;
    final set = ((device['settings'] as Map)['pins'] as Map).keys;
    expect(set, containsAll(['bell', ...pins.keys]));
    final p = (r['project'] as Map).cast<String, Object?>();
    expect(p['homeDevice'], 'porch');
    final task = (p['tasks'] as List).cast<Map>().firstWhere(
      (t) => t['milestone'] == 'home',
    );
    expect(task['done'], isNotNull);
    // The behaviour requirement comes back as a rule on the board's own
    // pins, which the home saves as it is.
    final offered = (r['suggestions'] as List).cast<Map>();
    final walk = offered.firstWhere((s) => s['requirement'] == 'r2');
    final spec = (walk['spec'] as Map).cast<String, Object?>();
    expect(jsonEncode(spec['when']), contains('porch.'));
    expect(jsonEncode(spec['then']), contains('"value":true'));
    await call('automation.save', {'form': 'rule', 'spec': spec});
    final again = await call('project.home', {'id': 'p1'});
    expect(
      (again['suggestions'] as List).map((s) => (s as Map)['requirement']),
      isNot(contains('r2')),
    );
  }, skip: noCompiler ? 'no C++ compiler for the virtual board' : null);

  test('a thing that is not a board is refused, and link alone records '
      'the board', () async {
    await call('driver.register', {
      'manifest': {
        'schemaVersion': 1,
        'id': 'test_light',
        'name': 'Test light',
        'category': 'light',
        'transport': {'type': 'virtual'},
        'capabilities': [
          {
            'id': 'power',
            'type': 'toggle',
            'label': 'Power',
            'command': {'set': 'power', 'value': '{{value}}'},
            'stateJsonPath': r'$.power',
          },
        ],
      },
    });
    await call('device.add', {
      'id': 'lamp',
      'name': 'Lamp',
      'driver': 'test_light',
    });
    await call('project.new', {'lesson': 'uno-10'});
    final refused = await engine.handle('project.home.apply', {
      'id': 'p1',
      'device': 'lamp',
    });
    expect(refused['ok'], isFalse);
    final shown = await call('project.show', {'id': 'p1'});
    expect((shown['project'] as Map)['homeDevice'], isNull);
    final linked = await call('project.home.link', {
      'id': 'p1',
      'device': 'lamp',
    });
    expect((linked['project'] as Map)['homeDevice'], 'lamp');
    final log = ((linked['project'] as Map)['log'] as List).cast<Map>();
    expect(log.last['text'], 'Added to the home: Lamp');
  });
}
