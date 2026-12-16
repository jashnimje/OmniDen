import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

void main() {
  late Directory home;
  late OmniEngine engine;
  final others = <(OmniEngine, Directory)>[];

  Future<OmniEngine> open(String name) async {
    final dir = await Directory.systemTemp.createTemp('omni_round2_$name');
    final e = await OmniEngine.open(
      home: dir,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
    others.add((e, dir));
    return e;
  }

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_round2');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
    for (final (e, d) in others) {
      await e.close();
      await d.delete(recursive: true);
    }
    others.clear();
  });

  Future<Map<String, Object?>> on(
    OmniEngine e,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await e.handle(command, args);
    expect(r['ok'], isTrue, reason: jsonEncode(r));
    return r;
  }

  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) => on(engine, command, args);

  Future<Map<String, Object?>> progressOf(OmniEngine e, String id) async =>
      ((await on(e, 'learn.show', {'id': id}))['progress']! as Map)
          .cast<String, Object?>();

  String idOf(Map<String, Object?> r) => '${(r['circuit']! as Map)['id']}';

  group('learn.restore in merge mode', () {
    test('keeps the steps done only here and adds the backup\'s', () async {
      // The backup: uno-06 done with a quiz, and its lesson check passed.
      await call('learn.verify', {'id': 'uno-06'});
      await call('learn.done', {
        'id': 'uno-06',
        'quiz': [1, 1, 0],
      });
      final backup = (await call('config.export'))['backup']! as Map;

      // Another home: an exercise passed and the learner's own code, but
      // not the lesson's check or the quiz.
      final other = await open('other');
      final shown = await on(other, 'learn.show', {
        'id': 'uno-06',
        'answers': true,
      });
      final answer = ((shown['lesson']! as Map)['exercises'] as List)
          .cast<Map>()
          .firstWhere((e) => e['number'] == 2)['answer'];
      await on(other, 'learn.verify', {
        'id': 'uno-06',
        'exercise': 2,
        'source': answer,
      });
      await on(other, 'learn.sketch', {
        'id': 'uno-06',
        'source': 'int mine = 1;\nvoid setup() {}\nvoid loop() {}\n',
      });
      final before = await progressOf(other, 'uno-06');

      final r = await other.handle('config.import', {'backup': backup});
      expect(r['ok'], isTrue, reason: jsonEncode(r));
      final after = await progressOf(other, 'uno-06');
      expect(after['exercises'], before['exercises']);
      expect(after['sketches'], before['sketches']);
      expect(after['simPassed'], isNotNull);
      expect(after['done'], isNotNull);
      expect(after['quiz'], {'right': 3, 'of': 3});
      expect(after['state'], 'done');
      // The earlier of the two start times is kept.
      final starts = [before['started'] as String, after['started'] as String];
      expect(after['started'], (starts..sort()).first);
    });

    test('replace mode still makes it exactly the backup\'s', () async {
      await call('learn.done', {'id': 'uno-01'});
      final backup = (await call('config.export'))['backup']! as Map;
      final other = await open('replace');
      await on(other, 'learn.sketch', {
        'id': 'uno-01',
        'source': 'void setup() {}\nvoid loop() {}\n',
      });
      final r = await other.handle('config.import', {
        'backup': backup,
        'mode': 'replace',
      });
      expect(r['ok'], isTrue, reason: jsonEncode(r));
      expect((await progressOf(other, 'uno-01'))['sketches'], isNull);
    });
  });

  group('workbench circuit ids', () {
    test('a removed circuit\'s id is never given to another', () async {
      final a = idOf(await call('sim.new', {'name': 'A'}));
      final b = idOf(await call('sim.new', {'name': 'B'}));
      await call('sim.remove', {'id': b});
      final c = idOf(await call('sim.new', {'name': 'C'}));
      expect(c, isNot(b));
      await call('sim.remove', {'id': a});
      final d = idOf(await call('sim.new', {'name': 'D'}));
      expect(d, isNot(a));
      expect(d, isNot(c));
      // The old ids find nothing, not someone else's circuit.
      for (final old in [a, b]) {
        final r = await engine.handle('sim.show', {'id': old});
        expect((r['error']! as Map)['type'], 'not_found');
      }
      final names = [
        for (final x in (await call('sim.list'))['circuits']! as List)
          (x as Map)['name'],
      ];
      expect(names, unorderedEquals(['C', 'D']));
    });

    test('a merge restore keeps a different circuit here that has the same '
        'id, and puts the backup\'s beside it', () async {
      idOf(await call('sim.new', {'name': 'Blink'}));
      final backup = (await call('config.export'))['backup']! as Map;
      final other = await open('circuits');
      // Made later, in another home, so its id is the same c1.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      final fan = idOf(await on(other, 'sim.new', {'name': 'Fan'}));
      final r = await other.handle('config.import', {'backup': backup});
      expect(r['ok'], isTrue, reason: jsonEncode(r));
      final listed = (await on(other, 'sim.list'))['circuits']! as List;
      final byName = {for (final x in listed.cast<Map>()) x['name']: x['id']};
      expect(byName.keys, unorderedEquals(['Blink', 'Fan']));
      expect(byName['Fan'], fan);
      expect(byName['Blink'], isNot(fan));

      // The same home's own backup still restores over its circuit.
      final again = await call('config.import', {'backup': backup});
      expect(again['ok'], isTrue);
      expect((await call('sim.list'))['circuits'], hasLength(1));
    });
  });

  group('sim.rename', () {
    test('undoing an edit made before the rename keeps the new title in the '
        'file', () async {
      final id = idOf(await call('sim.new', {'name': 'First'}));
      await call('sim.set', {
        'id': id,
        'part': 'board',
        'name': 'breadboard',
        'value': 'full',
      });
      await call('sim.rename', {'id': id, 'name': 'Second'});
      await call('sim.undo', {'id': id});
      final saved = await call('sim.save', {'id': id});
      final file = jsonDecode(saved['text']! as String) as Map;
      expect(file['title'], 'Second');
      expect(
        ((await call('sim.show', {'id': id}))['circuit']! as Map)['name'],
        'Second',
      );
    });
  });

  group('the Foundations exercises', () {
    test('foundations-07 exercise 2 asks for no code, and the lesson\'s own '
        'sketch passes it', () async {
      final shown = await call('learn.show', {'id': 'foundations-07'});
      final lesson = shown['lesson']! as Map;
      final ex = (lesson['exercises'] as List).cast<Map>().firstWhere(
        (e) => e['number'] == 2,
      );
      expect(ex['changesCode'], isFalse);
      expect('${ex['task']}', isNot(contains('pinMode')));
      expect('${ex['task']}', isNot(contains('digitalWrite')));
      // As the app checks it: with the learner's code, the lesson's sketch.
      final r = await call('learn.verify', {
        'id': 'foundations-07',
        'exercise': 2,
        'source': lesson['sketch'],
      });
      expect((r['result']! as Map)['passed'], isTrue, reason: '$r');
      expect((r['progress']! as Map)['exercises'], {'2': isA<String>()});
      // The check names the part as the learner sees it, not by its id.
      final want =
          '${(((r['result']! as Map)['expect'] as List).single as Map)['want']}';
      expect(want, contains('the Blue LED'));
      expect(want, isNot(contains('led1')));
    });

    test('every exercise measured with the meter keeps the lesson\'s code, '
        'so the app never offers to edit code for a wiring exercise', () async {
      final listed = await call('learn.list', {'track': 'foundations'});
      final ids = [
        for (final l
            in ((listed['tracks']! as List).single as Map)['lessons'] as List)
          (l as Map)['id'] as String,
      ];
      final offenders = <String>[];
      for (final id in ids) {
        final lesson = (await call('learn.show', {'id': id}))['lesson']! as Map;
        for (final e in (lesson['exercises'] as List).cast<Map>()) {
          final kind = (e['check'] as Map)['kind'];
          if (kind == 'meter' && e['changesCode'] != false) {
            offenders.add('$id exercise ${e['number']}');
          }
        }
      }
      expect(offenders, isEmpty);
    });
  });
}
