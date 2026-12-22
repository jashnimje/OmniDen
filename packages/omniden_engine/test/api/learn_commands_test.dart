import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A board on a USB port running the serial LED lesson's status exercise:
/// a greeting once open, and a reply to each command typed.
class _LessonBoard implements SerialLink {
  _LessonBoard() {
    Timer(const Duration(milliseconds: 50), () => say('Type on or off.\r\n'));
  }

  var _led = false;
  final _out = StreamController<List<int>>();
  final written = <String>[];

  void say(String text) {
    if (!_out.isClosed) _out.add(utf8.encode(text));
  }

  @override
  Stream<List<int>> get input => _out.stream;

  @override
  Future<void> write(List<int> bytes) async {
    final text = utf8.decode(bytes);
    written.add(text);
    final reply = switch (text.trim()) {
      'on' => (_led = true) ? 'LED on' : '',
      'off' => (_led = false) ? '' : 'LED off',
      'status' => _led ? 'LED is on' : 'LED is off',
      _ => null,
    };
    if (reply != null) say('$reply\r\n');
  }

  @override
  Future<void> setLines({bool? dtr, bool? rts}) async {}

  @override
  Future<void> setBaud(int baud) async {}

  @override
  Future<void> close() async {
    if (!_out.isClosed) await _out.close();
  }
}

class _Links implements SerialLinks {
  final opened = <_LessonBoard>[];

  @override
  Future<List<String>> ports() async => ['usb:2341:0043'];

  @override
  Future<SerialLink> open(String path, int baud) async {
    final board = _LessonBoard();
    opened.add(board);
    return board;
  }
}

void main() {
  late Directory home;
  late OmniEngine engine;
  late _Links links;

  Future<OmniEngine> open(String dir) => OmniEngine.open(
    home: Directory('${home.path}/$dir'),
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    serialLinks: links,
  );

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_learn');
    links = _Links();
    engine = await open('engine');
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

  group('learn.list and learn.show', () {
    test('list the tracks in order, with each lesson new', () async {
      final r = await call('learn.list');
      final tracks = (r['tracks'] as List).cast<Map>();
      expect(tracks.map((t) => t['id']), [
        'foundations',
        'uno',
        'esp32',
        'esp32_s3_c3',
      ]);
      expect(tracks.map((t) => t['of']), [9, 21, 14, 6]);
      expect(tracks.first['done'], 0);
      final uno = (tracks[1]['lessons'] as List).cast<Map>();
      expect(uno.first['id'], 'uno-01');
      expect(uno.first['state'], 'new');
      expect(uno.firstWhere((l) => l['id'] == 'uno-10')['needs'], isNull);
      expect(r['next'], 'foundations-01');
      final only = await call('learn.list', {'track': 'uno'});
      expect((only['tracks'] as List).single['id'], 'uno');
      expect(only['next'], 'uno-01');
      expect(
        (await error('learn.list', {'track': 'esp'}))['type'],
        'not_found',
      );
    });

    test('show a whole lesson, with the answers only when asked', () async {
      final r = await call('learn.show', {'id': 'uno 6'});
      final l = r['lesson']! as Map;
      expect(l['id'], 'uno-06');
      expect((l['sections'] as List).map((s) => (s as Map)['title']), [
        'Learn',
        'Wire',
        'Code',
        'Simulate',
        'Build',
        'Try it',
        'Done',
      ]);
      expect(l['sketch'], contains('INPUT_PULLUP'));
      expect(l['circuit'], contains('board: uno'));
      final quiz = (l['quiz'] as List).cast<Map>();
      expect(quiz, hasLength(3));
      expect(quiz.first.containsKey('answer'), isFalse);
      final exercise = (l['exercises'] as List).cast<Map>().first;
      expect(exercise.containsKey('answer'), isFalse);
      expect(exercise['hint'], isNotEmpty);
      expect((r['track'] as Map)['id'], 'uno');
      expect((r['progress'] as Map)['state'], 'new');

      final withAnswers = await call('learn.show', {
        'id': 'uno-06',
        'answers': true,
      });
      final shown = withAnswers['lesson']! as Map;
      expect((shown['quiz'] as List).cast<Map>().first['answer'], 1);
      expect(
        (shown['exercises'] as List).cast<Map>().first['answer'],
        contains('void loop'),
      );
      expect(
        (await error('learn.show', {'id': 'uno-99'}))['type'],
        'not_found',
      );
    });

    test('mark each part as had or missing from the kit', () async {
      Future<List<Map>> parts() async =>
          (((await call('learn.show', {'id': 'uno-06'}))['lesson']!
                      as Map)['parts']
                  as List)
              .cast<Map>();
      expect((await parts()).map((p) => p['have']), [false, false, false]);
      expect((await call('learn.kit'))['have'], isEmpty);
      final r = await call('learn.kit', {
        'have': ['led', 'button'],
      });
      expect(r['have'], ['button', 'led']);
      expect((await parts()).map((p) => p['have']), [true, true, false]);
      await call('learn.kit', {
        'missing': ['button'],
      });
      expect((await parts()).map((p) => p['have']), [false, true, false]);
      expect(
        (await error('learn.kit', {
          'have': ['flux_capacitor'],
        }))['type'],
        'not_found',
      );
      // The kit is not a lesson, so the lessons' progress never lists it.
      final listed = await call('learn.list');
      expect(listed['next'], 'foundations-01');
    });

    test('wiring gives each connection in plain words', () async {
      final r = await call('learn.wiring', {'id': 'uno-06'});
      expect(r['board'], 'uno');
      expect(r['connections'], contains('pin D9 -> r1 (220 Ohm) a'));
      expect(r['connections'], contains('led1 (Red LED) cathode -> pin GND'));
      expect(r['problems'], isEmpty);
      final steps = (r['steps'] as List).cast<Map>();
      expect(steps.map((s) => s['line']), [
        'pin 2 -> Button -> GND',
        'pin 9 -> 220 Ohm resistor -> Red LED long leg',
        'Red LED short leg -> GND',
      ]);
      expect(steps[1]['pins'], ['board.D9', 'r1.a', 'r1.b', 'led1.anode']);
      final third = await call('learn.wiring', {'id': 'uno-06', 'exercise': 3});
      expect(third['connections'], contains('pin D3 -> btn2 (Button 2) a'));
      expect(
        (await error('learn.wiring', {'id': 'uno-06', 'exercise': 9}))['type'],
        'not_found',
      );
    });
  });

  group('learn.verify in the simulator', () {
    test('runs the lesson check and saves the pass', () async {
      final r = await call('learn.verify', {'id': 'uno-06'});
      final result = r['result']! as Map;
      expect(result['passed'], isTrue);
      expect(result['where'], 'simulator');
      expect(result['kind'], 'pin');
      expect((r['progress'] as Map)['state'], 'checked');
      final listed = await call('learn.list', {'track': 'uno'});
      final lessons =
          ((listed['tracks'] as List).single as Map)['lessons'] as List;
      expect(
        lessons.cast<Map>().firstWhere((l) => l['id'] == 'uno-06')['state'],
        'checked',
      );
    });

    test('runs an exercise check against its answer, and saves no pass '
        'without the learner\'s own code', () async {
      final r = await call('learn.verify', {'id': 'uno-06', 'exercise': 2});
      expect((r['result'] as Map)['passed'], isTrue);
      expect((r['progress'] as Map)['exercises'], isNull);
      expect((r['progress'] as Map)['simPassed'], isNull);
      expect('${r['note']}', contains('your own code'));
      final shown = await call('learn.show', {'id': 'uno-06', 'answers': true});
      expect((shown['progress'] as Map)['exercises'], isNull);
      // The same answer handed in as the learner's code passes it.
      final answer = ((shown['lesson'] as Map)['exercises'] as List)
          .cast<Map>()
          .firstWhere((e) => e['number'] == 2)['answer'];
      final mine = await call('learn.verify', {
        'id': 'uno-06',
        'exercise': 2,
        'source': answer,
      });
      expect((mine['progress'] as Map)['exercises'], {'2': isA<String>()});
      expect(mine.containsKey('note'), isFalse);
    });

    test('record: false runs the check and saves nothing', () async {
      final r = await call('learn.verify', {'id': 'uno-06', 'record': false});
      expect((r['result'] as Map)['passed'], isTrue);
      expect(r['recorded'], isFalse);
      final shown = await call('learn.show', {'id': 'uno-06'});
      expect((shown['progress'] as Map)['state'], 'new');
    });

    test('runs an edited program, and a wrong one fails', () async {
      final shown = await call('learn.show', {'id': 'uno-06'});
      expect(shown, isNotEmpty);
      // The lesson's own program, run against the exercise's check.
      final lessonHex = File(
        '../../lessons/uno/06-button-led/sketch/sketch.hex',
      ).readAsStringSync();
      final r = await call('learn.verify', {
        'id': 'uno-06',
        'exercise': 1,
        'hex': lessonHex,
      });
      final result = r['result']! as Map;
      expect(result['passed'], isFalse);
      expect(
        (result['expect'] as List).cast<Map>().where((e) => e['ok'] == false),
        isNotEmpty,
      );
      expect((r['progress'] as Map)['exercises'], isNull);
      expect(
        (await error('learn.verify', {
          'id': 'uno-06',
          'hex': 'not a program',
        }))['type'],
        'invalid',
      );
    });

    test('runs an edited sketch on the interpreter, with no compiler', () async {
      final lesson =
          (await call('learn.show', {'id': 'uno-06'}))['lesson']! as Map;
      final sketch = lesson['sketch']! as String;
      // The lesson's own sketch fails exercise 1, and the swapped line passes.
      final same = await call('learn.verify', {
        'id': 'uno-06',
        'exercise': 1,
        'source': sketch,
      });
      expect((same['result'] as Map)['passed'], isFalse);
      expect((same['progress'] as Map)['exercises'], isNull);
      final swapped = sketch.replaceFirst(
        'pressed ? HIGH : LOW',
        'pressed ? LOW : HIGH',
      );
      expect(swapped, isNot(sketch));
      final r = await call('learn.verify', {
        'id': 'uno-06',
        'exercise': 1,
        'source': swapped,
      });
      expect((r['result'] as Map)['passed'], isTrue);
      expect((r['progress'] as Map)['exercises'], {'1': isA<String>()});
      // An edited lesson sketch that passes does not stand for the lesson's
      // own check.
      final own = await call('learn.verify', {
        'id': 'uno-06',
        'source': 'int spare = 0;\n$sketch',
      });
      expect((own['result'] as Map)['passed'], isTrue);
      expect((own['progress'] as Map)['simPassed'], isNull);
    });

    test('runs the shipped code as compiled when the learner hands it back '
        'unchanged, even where the interpreter cannot run it', () async {
      final shown = await call('learn.show', {'id': 'uno-19', 'answers': true});
      final lesson = shown['lesson']! as Map;
      final answer = (lesson['exercises'] as List).cast<Map>().firstWhere(
        (e) => e['number'] == 3,
      )['answer'];
      // The free-RAM function casts a pointer, which the interpreter
      // refuses; the compiled answer runs.
      final r = await call('learn.verify', {
        'id': 'uno-19',
        'exercise': 3,
        'source': '// my copy\n$answer',
      });
      expect(((r['result'] as Map)['passed']), isTrue, reason: '$r');
      final sketch = await call('learn.verify', {
        'id': 'uno-19',
        'source': lesson['sketch'],
      });
      expect((sketch['result'] as Map)['passed'], isTrue);
      expect((sketch['progress'] as Map)['simPassed'], isNotNull);
    });

    test('a learner\'s own servo sketch turns the servo on the interpreter, '
        'pulse for pulse as the library does', () async {
      final shown = await call('learn.show', {'id': 'uno-21', 'answers': true});
      final answer = ((shown['lesson'] as Map)['exercises'] as List)
          .cast<Map>()
          .first['answer'];
      final r = await call('learn.verify', {
        'id': 'uno-21',
        'exercise': 1,
        // A change the compiled answer does not have, so it runs on the
        // interpreter.
        'source': 'int spare = 0;\n$answer',
      });
      expect((r['result'] as Map)['passed'], isTrue, reason: '$r');
    });

    test('says which exercises change the code, and runs a lesson whose '
        'part the simulator now has', () async {
      final shown = await call('learn.show', {'id': 'foundations-04'});
      final exercises = ((shown['lesson'] as Map)['exercises'] as List)
          .cast<Map>();
      expect(
        [for (final e in exercises) e['changesCode']],
        [false, false, true],
      );
      final pir = await call('learn.show', {'id': 'uno-10'});
      expect((pir['lesson'] as Map)['lacks'], isNull);
      final r = await call('learn.verify', {'id': 'uno-12'});
      expect((r['result'] as Map)['passed'], isTrue, reason: '$r');
    });

    test('says where an edited sketch does not compile', () async {
      final r = await call('learn.verify', {
        'id': 'uno-06',
        'source': 'void setup() {\n  pinMode(9, OUTPUT)\n}\nvoid loop() {}\n',
      });
      final result = r['result']! as Map;
      expect(result['passed'], isFalse);
      final e = result['sketchError']! as Map;
      expect(e['line'], greaterThan(0));
      expect(e['column'], greaterThan(0));
      expect(e['describe'], startsWith('Line '));
    });

    test('runs the relay module lesson in the simulator', () async {
      final r = await call('learn.verify', {'id': 'uno-14'});
      final result = r['result']! as Map;
      expect(result['passed'], isTrue, reason: '$r');
      expect(result['skipped'], isNull);
    });

    test('a manual check waits for the learner', () async {
      final r = await call('learn.verify', {'id': 'foundations-08'});
      final result = r['result']! as Map;
      expect(result['passed'], isNull);
      expect(result['todo'], isNotEmpty);
    });
  });

  group('learn.verify on the real board', () {
    test(
      'reads the board and types the check\'s commands at their times',
      () async {
        final r = await call('learn.verify', {
          'id': 'uno-05',
          'exercise': 2,
          'port': 'usb:2341:0043',
        });
        final result = r['result']! as Map;
        expect(result['where'], 'board');
        expect(result['passed'], isTrue, reason: jsonEncode(result));
        expect(links.opened.single.written, ['status\n', 'on\n', 'status\n']);
        expect((r['progress'] as Map)['exercises'], {'2': isA<String>()});
      },
    );

    test('takes a meter reading, and what was seen', () async {
      final low = await call('learn.verify', {
        'id': 'foundations-01',
        'reading': 2,
      });
      expect((low['result'] as Map)['passed'], isFalse);
      final ok = await call('learn.verify', {
        'id': 'foundations-01',
        'reading': 9.1,
      });
      expect((ok['result'] as Map)['passed'], isTrue);
      expect((ok['progress'] as Map)['boardPassed'], isA<String>());
      // A pin check on a lesson whose part the simulator lacks.
      final seen = await call('learn.verify', {'id': 'uno-14', 'seen': true});
      expect((seen['result'] as Map)['passed'], isTrue);
      // A serial check needs the port: what the learner saw is not enough.
      final told = await call('learn.verify', {'id': 'uno-10', 'seen': true});
      expect((told['result'] as Map)['passed'], isFalse);
    });
  });

  group('progress', () {
    test('done scores the quiz, and next moves on', () async {
      expect((await call('learn.next'))['next'], 'foundations-01');
      final r = await call('learn.done', {
        'id': 'foundations-01',
        'quiz': [1, 1, 0],
      });
      final quiz = r['quiz']! as Map;
      expect(quiz['of'], 3);
      expect((quiz['marks'] as List).cast<Map>().first['why'], isNotEmpty);
      expect((r['progress'] as Map)['state'], 'done');
      expect(r['next'], 'foundations-02');
      expect(r['note'], 'Marked done without its check passing');
      expect((await call('learn.next'))['next'], 'foundations-02');
      expect((await call('learn.next', {'track': 'uno'}))['next'], 'uno-01');
      expect(
        (await error('learn.done', {
          'id': 'uno-01',
          'quiz': [1],
        }))['type'],
        'invalid',
      );
    });

    test('Next goes on from the lesson just done, not back to the first '
        'lesson not done', () async {
      final r = await call('learn.done', {'id': 'uno-06'});
      expect(r['next'], 'uno-07');
      final shown = await call('learn.show', {'id': 'uno-06'});
      expect(shown['after'], 'uno-07');
      // A done lesson after it is passed over.
      await call('learn.done', {'id': 'uno-08'});
      expect((await call('learn.show', {'id': 'uno-07'}))['after'], 'uno-09');
      // The Uno track's last lesson goes on to the next track.
      final unoLast = await call('learn.done', {'id': 'uno-21'});
      expect(unoLast['next'], 'esp32-01');
      // The last lesson goes back to the first one not done.
      final last = await call('learn.done', {'id': 'esp32_s3_c3-06'});
      expect(last['next'], 'foundations-01');
    });

    test('keeps the learner\'s own copy of the code until they put the '
        'lesson\'s back', () async {
      const mine = 'void setup() {}\nvoid loop() {}\n';
      final r = await call('learn.sketch', {'id': 'uno-06', 'source': mine});
      expect(r['source'], mine);
      await call('learn.sketch', {
        'id': 'uno-06',
        'exercise': 2,
        'source': '$mine// two\n',
      });
      final shown = await call('learn.show', {'id': 'uno-06'});
      final progress = shown['progress']! as Map;
      expect(progress['sketches'], {'2': '$mine// two\n', 'lesson': mine});
      expect(progress['state'], 'started');
      final cleared = await call('learn.sketch', {'id': 'uno-06'});
      expect(cleared['source'], isNull);
      final after = (await call('learn.show', {'id': 'uno-06'}))['progress']!;
      expect((after as Map)['sketches'], {'2': '$mine// two\n'});
      expect(
        (await error('learn.sketch', {'id': 'uno-06', 'exercise': 9}))['type'],
        'not_found',
      );
    });

    test(
      'import marks the plan lessons whose sketch folders are there',
      () async {
        final sketches = Directory('${home.path}/arduino')..createSync();
        for (final name in [
          '01_blink',
          '02_led_blink_fade_pin9',
          '04_led_on_off_pin5',
          '99_far_ahead',
          'tools',
        ]) {
          Directory('${sketches.path}/$name').createSync();
          if (name != 'tools') {
            File('${sketches.path}/$name/$name.ino')
                .writeAsStringSync('// $name');
          }
        }
        final dry = await call('learn.import', {
          'from': sketches.path,
          'dryRun': true,
        });
        expect((dry['imported'] as List).length, 3);
        expect((await call('learn.list'))['next'], 'foundations-01');

        final r = await call('learn.import', {'from': sketches.path});
        expect((r['imported'] as List).cast<Map>().map((i) => i['lesson']), [
          'uno-01',
          'uno-02',
          'uno-04',
        ]);
        expect(r['unmatched'], ['99_far_ahead']);
        final again = await call('learn.import', {'from': sketches.path});
        expect(again['imported'], isEmpty);
        expect((again['alreadyDone'] as List).length, 3);
        final shown = await call('learn.show', {'id': 'uno-04'});
        expect((shown['progress'] as Map)['how'], 'import');
        expect((await call('learn.next', {'track': 'uno'}))['next'], 'uno-03');
      },
    );

    test('export writes a new numbered folder and never over one', () async {
      final to = Directory('${home.path}/out')..createSync();
      final r = await call('learn.export', {'id': 'uno-05', 'to': to.path});
      expect(r['folder'], '${to.path}/05_serial_led');
      final file = File('${to.path}/05_serial_led/05_serial_led.ino');
      expect(file.readAsStringSync(), contains('Serial'));
      file.writeAsStringSync('// my own changes');
      expect(
        (await error('learn.export', {'id': 'uno-05', 'to': to.path}))['type'],
        'exists',
      );
      expect(file.readAsStringSync(), '// my own changes');
      final f = await call('learn.export', {
        'id': 'foundations-03',
        'to': to.path,
      });
      expect(f['folder'], '${to.path}/foundations_03_ohms_law');
      final e = await call('learn.export', {
        'id': 'uno-06',
        'to': to.path,
        'exercise': 1,
      });
      expect(e['folder'], '${to.path}/06_button_led_exercise_1');
    });

    test('doctor says the lessons are ready', () async {
      final r = await call('learn.doctor');
      final checks = (r['checks'] as List).cast<Map>();
      expect(checks.firstWhere((c) => c['name'] == 'lessons')['ok'], isTrue);
      expect(
        checks.firstWhere((c) => c['name'] == 'simulator')['detail'],
        'every lesson runs in the simulator',
      );
      expect(r['ok'], isTrue);
    });
  });

  group('agents', () {
    Future<Map<String, Object?>> asAgent(
      String command, [
      Map<String, Object?> args = const {},
    ]) => engine.handle('agent.call', {'command': command, 'args': args});

    test('read and run lessons in the simulator, and no more', () async {
      expect((await asAgent('learn.list'))['ok'], isTrue);
      final checked = await asAgent('learn.verify', {'id': 'uno-06'});
      expect(checked['ok'], isTrue);
      // A check at read level saves no progress.
      expect(checked['recorded'], isFalse);
      expect(
        ((await call('learn.show', {'id': 'uno-06'}))['progress']
            as Map)['state'],
        'new',
      );
      for (final (command, args) in [
        ('learn.verify', {'id': 'uno-06', 'port': 'usb:2341:0043'}),
        ('learn.verify', {'id': 'foundations-01', 'reading': 9.1}),
        ('learn.verify', {'id': 'uno-06', 'seen': true}),
        ('learn.flash', {'id': 'uno-06', 'port': 'usb:2341:0043'}),
        ('learn.export', {'id': 'uno-06', 'to': home.path}),
        ('learn.import', {'from': home.path}),
        ('learn.done', {'id': 'uno-06'}),
      ]) {
        final r = await asAgent(command, args);
        expect(r['ok'], isFalse, reason: command);
        expect((r['error'] as Map)['type'], 'needs_user', reason: command);
      }
      expect(links.opened, isEmpty);
    });

    test('save a check\'s pass only once the user allows setup', () async {
      await call('agent.access.set', {'access': 'setup'});
      final r = await asAgent('learn.verify', {'id': 'uno-06'});
      expect(r['recorded'], isTrue);
      expect((r['progress'] as Map)['simPassed'], isNotNull);
    });
  });

  group('backups', () {
    test('carry the progress and put it back', () async {
      await call('learn.verify', {'id': 'uno-06'});
      await call('learn.done', {
        'id': 'uno-06',
        'quiz': [1, 1, 0],
      });
      await call('learn.done', {'id': 'foundations-08'});
      final backup = (await call('config.export'))['backup']! as Map;
      final progress = (backup['lessons'] as Map)['progress'] as Map;
      expect(progress.keys, unorderedEquals(['uno-06', 'foundations-08']));
      expect((progress['uno-06'] as Map)['quiz'], {'right': 3, 'of': 3});
      expect((progress['uno-06'] as Map).containsKey('state'), isFalse);

      // Into a new home.
      final other = await open('other');
      addTearDown(other.close);
      await other.handle('learn.done', {'id': 'uno-01'});
      final dry = await other.handle('config.import', {
        'backup': backup,
        'dryRun': true,
      });
      expect(dry['ok'], isTrue, reason: jsonEncode(dry));
      Future<Map> listed() async => {
        for (final t
            in ((await other.handle('learn.list', const {}))['tracks'] as List)
                .cast<Map>())
          for (final l in (t['lessons'] as List).cast<Map>())
            if (l['state'] != 'new') l['id']: l['state'],
      };
      expect(await listed(), {'uno-01': 'done'});

      final merged = await other.handle('config.import', {'backup': backup});
      expect(merged['ok'], isTrue, reason: jsonEncode(merged));
      expect(await listed(), {
        'uno-01': 'done',
        'uno-06': 'done',
        'foundations-08': 'done',
      });
      final shown = await other.handle('learn.show', {'id': 'uno-06'});
      final p = shown['progress']! as Map;
      expect(p['simPassed'], isA<String>());
      expect(p['quiz'], {'right': 3, 'of': 3});

      final replaced = await other.handle('config.import', {
        'backup': backup,
        'mode': 'replace',
      });
      expect(replaced['ok'], isTrue, reason: jsonEncode(replaced));
      expect(await listed(), {'uno-06': 'done', 'foundations-08': 'done'});
    });

    test('from before lessons leave the progress alone', () async {
      await call('learn.done', {'id': 'uno-02'});
      final backup = Map<String, Object?>.from(
        (await call('config.export'))['backup']! as Map,
      )..remove('lessons');
      await call('config.import', {'backup': backup, 'mode': 'replace'});
      final shown = await call('learn.show', {'id': 'uno-02'});
      expect((shown['progress'] as Map)['state'], 'done');
    });

    test('with a damaged lessons section change nothing', () async {
      await call('learn.done', {'id': 'uno-02'});
      final backup = Map<String, Object?>.from(
        (await call('config.export'))['backup']! as Map,
      )..['lessons'] = {'progress': 'lots'};
      final e = await error('config.import', {
        'backup': backup,
        'mode': 'replace',
      });
      expect(e['type'], 'invalid');
      expect(e['message'], contains('lessons'));
      final shown = await call('learn.show', {'id': 'uno-02'});
      expect((shown['progress'] as Map)['state'], 'done');
    });
  });
}
