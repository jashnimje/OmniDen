import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_round4');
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

  test(
    'foundations-03 exercises 1 and 2 swap a resistor, not a constant',
    () async {
      final lesson =
          (await call('learn.show', {'id': 'foundations-03'}))['lesson']!
              as Map;
      final exercises = (lesson['exercises'] as List).cast<Map>();
      for (final n in [1, 2]) {
        final ex = exercises.firstWhere((e) => e['number'] == n);
        expect(ex['changesCode'], isFalse, reason: 'exercise $n');
        final task = '${ex['task']}';
        expect(
          task,
          contains('The code stays as it is'),
          reason: 'exercise $n',
        );
        expect(
          task,
          isNot(contains('change the sketch')),
          reason: 'exercise $n',
        );
        // The meter reads the new current with the lesson's own program.
        final r = await call('learn.verify', {
          'id': 'foundations-03',
          'exercise': n,
          'source': lesson['sketch'],
        });
        expect((r['result']! as Map)['passed'], isTrue, reason: '$r');
      }
      // Exercise 3 still asks for a printed value, so it stays a code edit.
      final third = exercises.firstWhere((e) => e['number'] == 3);
      expect(third['changesCode'], isTrue);
    },
  );
}
