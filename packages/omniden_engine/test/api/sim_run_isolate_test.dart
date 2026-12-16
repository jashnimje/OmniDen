@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/sim_commands.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A loop with no delay: each simulated millisecond is real work.
const _busy =
    'void setup() { pinMode(9, OUTPUT); }\n'
    'void loop() { digitalWrite(9, HIGH); digitalWrite(9, LOW); }\n';

/// `sim.run` is open to an agent at read and runs up to a minute of
/// simulated time. It runs on an isolate of its own, so the engine keeps
/// answering everyone else while it works, and an agent's run stops after
/// a few seconds of real time.
void main() {
  late Directory home;
  late OmniEngine engine;
  late String id;

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command -> $r');
    return r;
  }

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_sim_isolate');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
    final made = await ok('sim.new', {'name': 'Busy'});
    id = (made['circuit'] as Map)['id'] as String;
    await ok('sim.wire', {'id': id, 'from': 'board.D9', 'to': 'a10'});
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  test('a long run leaves the engine answering', () async {
    final watch = Stopwatch()..start();
    var runDone = Duration.zero;
    final run = engine
        .handle('sim.run', {'id': id, 'ms': 1000, 'sketch': _busy})
        .then((r) {
          runDone = watch.elapsed;
          return r;
        });
    // Let the run start before asking anything else.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final asked = watch.elapsed;
    await ok('engine.status');
    await ok('device.list');
    final answered = watch.elapsed;
    final r = await run;
    expect(r['ok'], isTrue, reason: '$r');
    expect(r['ms'], 1000);
    // The reads come back while the run is still going, not queued behind
    // it.
    expect(runDone - asked, greaterThan(const Duration(milliseconds: 300)));
    expect(answered, lessThan(runDone));
    expect(answered - asked, lessThan(const Duration(milliseconds: 250)));
  });

  test('an agent\'s run stops after a few seconds of real time', () async {
    final watch = Stopwatch()..start();
    final r = await engine.handle('agent.call', {
      'command': 'sim.run',
      // What the agent asks for its own budget does not count.
      'args': {'id': id, 'ms': simRunMaxMs, 'sketch': _busy, 'wallMs': 600000},
    });
    expect(r['ok'], isFalse, reason: '$r');
    final error = r['error'] as Map;
    expect(error['type'], 'timeout');
    expect(error['message'], contains('longer than 5 s of real time'));
    expect(watch.elapsed, lessThan(agentSimRunWall * 2));
    // The engine is fine after.
    await ok('engine.status');
  });

  test('a run still says what went wrong in the program', () async {
    final r = await engine.handle('sim.run', {'id': id, 'hex': 'not hex'});
    expect(r['ok'], isFalse);
    expect((r['error'] as Map)['type'], 'invalid');
    expect((r['error'] as Map)['message'], contains('not Intel HEX'));
  });
}
