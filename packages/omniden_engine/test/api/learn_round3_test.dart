import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_round3');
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

  test('foundations-06 asks for no code edit, and every Foundations '
      'exercise that keeps the lesson\'s code passes with it', () async {
    final listed = await call('learn.list', {'track': 'foundations'});
    final ids = [
      for (final l
          in ((listed['tracks']! as List).single as Map)['lessons'] as List)
        (l as Map)['id'] as String,
    ];
    expect(ids, contains('foundations-06'));
    final asksForCode = <String>[];
    final fails = <String>[];
    for (final id in ids) {
      final lesson = (await call('learn.show', {'id': id}))['lesson']! as Map;
      for (final e in (lesson['exercises'] as List).cast<Map>()) {
        final n = e['number'];
        if (e['changesCode'] != false) {
          // The Ohm's law and ohmmeter exercises are about the code.
          if (id == 'foundations-06') asksForCode.add('$id exercise $n');
          continue;
        }
        // As the app checks a code-free exercise: the lesson's own sketch.
        final r = await call('learn.verify', {
          'id': id,
          'exercise': n,
          'source': lesson['sketch'],
        });
        if ((r['result']! as Map)['passed'] != true) {
          fails.add('$id exercise $n');
        }
      }
    }
    expect(asksForCode, isEmpty);
    expect(fails, isEmpty);
  });

  test('foundations-06 exercise 1 moves a wire, not a word of code', () async {
    final lesson =
        (await call('learn.show', {'id': 'foundations-06'}))['lesson']! as Map;
    final ex = (lesson['exercises'] as List).cast<Map>().firstWhere(
      (e) => e['number'] == 1,
    );
    final task = '${ex['task']}';
    expect(task, isNot(contains('instead of HIGH')));
    expect(task, isNot(contains('Make pin 7 LOW')));
    expect(task, contains('GND'));
    expect(task, contains('The code stays as it is'));
    // Its own circuit has the divider's top on GND and nothing on pin 7.
    final wiring = await call('learn.wiring', {
      'id': 'foundations-06',
      'exercise': 1,
    });
    final text = jsonEncode(wiring);
    expect(text, isNot(contains('D7')));
    final r = await call('learn.verify', {
      'id': 'foundations-06',
      'exercise': 1,
      'source': lesson['sketch'],
    });
    expect((r['result']! as Map)['passed'], isTrue, reason: '$r');
  });
}
