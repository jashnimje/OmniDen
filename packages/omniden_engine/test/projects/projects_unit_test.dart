import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/projects/check_words.dart';
import 'package:omniden_engine/src/projects/home_plan.dart';
import 'package:omniden_engine/src/projects/home_rules.dart';
import 'package:omniden_engine/src/projects/my_parts.dart';
import 'package:omniden_engine/src/projects/project.dart';
import 'package:omniden_engine/src/projects/zip.dart';
import 'package:test/test.dart';

LessonCheck _check(Map<String, Object?> json) {
  final issues = <LessonIssue>[];
  final c = readCheck(json, 'check', issues);
  expect(issues, isEmpty);
  return c!;
}

void main() {
  group('zip', () {
    test(
      'reads back what it writes, stored and deflated, with UTF-8 names',
      () {
        final text = 'A line that repeats. ' * 200;
        final bytes = writeZip([
          ZipEntry.text('folder/long.txt', text),
          ZipEntry('folder/tiny.bin', [1, 2, 3]),
          ZipEntry.text('folder/Bühne.md', 'é'),
        ]);
        final back = readZip(bytes);
        expect(back.map((e) => e.path), [
          'folder/long.txt',
          'folder/tiny.bin',
          'folder/Bühne.md',
        ]);
        expect(back[0].text, text);
        expect(back[1].bytes, [1, 2, 3]);
        expect(back[2].text, 'é');
        // The long text was deflated: the zip is far smaller than it.
        expect(bytes.length, lessThan(text.length ~/ 4));
      },
    );

    test('the same files always give the same bytes', () {
      List<int> make() => writeZip([ZipEntry.text('a.txt', 'hello')]);
      expect(make(), make());
    });

    test('a damaged or foreign file is refused with the reason', () {
      expect(() => readZip([1, 2, 3]), throwsA(isA<ZipFormatException>()));
      final bytes = writeZip([ZipEntry.text('a.txt', 'hello world')]);
      // Flip a byte of the stored data: the CRC no longer matches.
      final broken = [...bytes];
      broken[30 + 'a.txt'.length] ^= 0xFF;
      expect(
        () => readZip(broken),
        throwsA(
          isA<ZipFormatException>().having(
            (e) => e.message,
            'message',
            contains('damaged'),
          ),
        ),
      );
      expect(
        () => writeZip([ZipEntry.text('a', ''), ZipEntry.text('a', '')]),
        throwsArgumentError,
      );
    });

    test('the system unzip reads our files', () async {
      final unzip = await Process.run('which', ['unzip']);
      if (unzip.exitCode != 0) return markTestSkipped('no unzip here');
      final dir = await Directory.systemTemp.createTemp('omni_zip');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/p.zip')
        ..writeAsBytesSync(
          writeZip([
            ZipEntry.text('p/a.txt', 'one ' * 100),
            ZipEntry('p/b.bin', [0, 1, 2]),
          ]),
        );
      final r = await Process.run('unzip', ['-t', file.path]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}', contains('No errors detected'));
    });

    test('crc32 matches the published check value', () {
      expect(crc32(utf8.encode('123456789')), 0xCBF43926);
    });
  });

  group('check words', () {
    test('each kind reads as one sentence', () {
      expect(
        checkWords(
          _check({
            'kind': 'serial',
            'lines': ['ready', 'go'],
          }),
        ),
        'It prints "ready", then "go"',
      );
      expect(
        checkWords(
          _check({
            'kind': 'pin',
            'run_ms': 2000,
            'steps': [
              {'at_ms': 500, 'press': 'btn'},
            ],
            'expect': [
              {'pin': 'D5', 'at_ms': 1000, 'level': 'high'},
            ],
            'prompt': 'Press it',
          }),
        ),
        'When you press btn at 500 ms, pin D5 is high at 1000 ms',
      );
      expect(
        checkWords(
          _check({
            'kind': 'meter',
            'measure': 'volts',
            'between': ['board.5V', 'board.GND'],
            'min': 4.5,
            'max': 5.5,
            'prompt': 'Measure it',
          }),
        ),
        'The meter reads 4.5 to 5.5 V between board.5V and board.GND',
      );
      expect(
        checkWords(_check({'kind': 'manual', 'prompt': 'It looks right'})),
        'It looks right',
      );
      // A duty is a share of the time, said as a percentage.
      expect(
        checkWords(
          _check({
            'kind': 'pin',
            'expect': [
              {
                'pin': 'D9',
                'from_ms': 1800,
                'to_ms': 2840,
                'duty': {'min': 0.4, 'max': 0.6},
              },
            ],
            'prompt': 'It glows',
          }),
        ),
        'Pin D9 is high 40 to 60 % of the time from 1800 to 2840 ms',
      );
      expect(
        checkWords(
          _check({
            'kind': 'plot',
            'value': 'volts',
            'min': 3,
            'max': 4,
            'samples': 5,
          }),
        ),
        'Volts stays 3 to 4 for 5 readings',
      );
    });
  });

  group('the project document', () {
    test('the stage is the first not done, and the next step follows stage '
        'order', () {
      final p = Project(id: 'p1', name: 'Clock', goal: 'Tell the time');
      for (final (stage, text, milestone) in projectStartTasks) {
        p.tasks.add(
          ProjectTask(
            id: p.nextId('t'),
            text: text,
            stage: stage,
            milestone: milestone,
          ),
        );
      }
      expect(p.stage, 'plan');
      p.tasks.add(
        ProjectTask(id: p.nextId('t'), text: 'Late plan', stage: 'plan'),
      );
      p.tasks[0].done = 'now';
      p.tasks[1].done = 'now';
      expect(p.nextStep()['text'], 'Next: Late plan');
      p.tasks.last.done = 'now';
      expect(p.stage, 'breadboard');
      // Round trip keeps every field.
      final back = Project.fromJson(p.toJson());
      expect(back.toJson(), p.toJson());
      expect(back.nextId('t'), 't11');
    });

    test('a failing check in the simulator is the next step there', () {
      final p = Project(id: 'p1', name: 'X', goal: 'y')
        ..tasks.add(ProjectTask(id: 't1', text: 'a', stage: 'simulate'))
        ..requirements.add(
          Requirement(
            id: 'r1',
            text: 'It blinks',
            check: const {'kind': 'manual', 'prompt': 'p'},
            sim: TestRun(passed: false, at: 'now'),
          ),
        );
      expect(
        p.nextStep()['text'],
        '0 of 1 checks pass in the simulator: see why "It blinks" fails',
      );
    });
  });

  group('home plan', () {
    Map<String, Object?> circuit(
      List<Map<String, Object?>> parts,
      List<List<String>> nets, {
      String board = 'uno',
    }) => {
      'board': board,
      'file': {'parts': parts},
      'nets': [
        for (final n in nets) {'pins': n},
      ],
    };

    test('parts on pins, across a resistor, and what it leaves', () {
      final plan = homePlanOf(
        circuit(
          [
            {'id': 'pir1', 'kind': 'pir', 'label': 'Hall motion'},
            {'id': 'r1', 'kind': 'resistor'},
            {'id': 'led1', 'kind': 'led'},
            {'id': 'btn', 'kind': 'button'},
            {'id': 'lcd', 'kind': 'lcd1602_i2c'},
            {'id': 'temp', 'kind': 'dht22'},
            {'id': 'led2', 'kind': 'led'},
          ],
          [
            ['board.D2', 'pir1.out'],
            ['board.D9', 'r1.a'],
            ['r1.b', 'led1.anode'],
            ['led1.cathode', 'board.GND'],
            ['btn.a', 'board.D4'],
            ['btn.b', 'board.GND'],
            ['temp.data', 'board.D7'],
          ],
        ),
      );
      expect(plan.pinsJson(), {
        'hall_motion': {'pin': 2, 'mode': 'in', 'kind': 'motion'},
        'led1': {'pin': 9, 'mode': 'out', 'kind': 'led'},
        'btn': {'pin': 4, 'mode': 'in_pullup', 'kind': 'button'},
      });
      expect(plan.peripherals, [
        {'part': 'temp', 'type': 'dht22', 'pin': 'D7', 'gpio': 7},
      ]);
      expect(plan.left.map((l) => l['part']), ['lcd', 'led2']);
      expect(plan.toJson()['firmware'], isTrue);
    });
  });

  group('a check kept on a requirement', () {
    test('reads back the same, steps of every action included', () {
      final check = _check({
        'kind': 'serial',
        'run_ms': 4000,
        'steps': [
          {'at_ms': 100, 'press': 'btn'},
          {'at_ms': 200, 'release': 'btn'},
          {'at_ms': 300, 'send': 'on\n'},
          {'at_ms': 400, 'set': 'pir', 'control': 'motion', 'value': true},
          {'at_ms': 500, 'reset': true},
        ],
        'lines': ['ready'],
      });
      final back = _check(checkSourceJson(check));
      expect(back.toJson(), check.toJson());
      expect(back.steps.map((s) => s.action), [
        'press',
        'release',
        'send',
        'set',
        'reset',
      ]);
    });
  });

  group('a behaviour requirement as a rule', () {
    final plan = homePlanOf({
      'board': 'uno',
      'file': {
        'parts': [
          {'id': 'btn', 'kind': 'button'},
          {'id': 'r1', 'kind': 'resistor'},
          {'id': 'led1', 'kind': 'led', 'label': 'Porch light'},
        ],
      },
      'nets': [
        {
          'pins': ['board.D4', 'btn.a'],
        },
        {
          'pins': ['btn.b', 'board.GND'],
        },
        {
          'pins': ['board.D9', 'r1.a'],
        },
        {
          'pins': ['r1.b', 'led1.anode'],
        },
      ],
    });

    test('a press then a level becomes when the input turns on, set the '
        'output', () {
      final rule = ruleOfCheck(
        _check({
          'kind': 'pin',
          'run_ms': 2000,
          'steps': [
            {'at_ms': 500, 'press': 'btn'},
          ],
          'expect': [
            {'pin': 'D9', 'at_ms': 400, 'level': 'low'},
            {'pin': 'D9', 'at_ms': 800, 'level': 'high'},
          ],
          'prompt': 'Press it',
        }),
        plan,
        'porch',
        name: 'The light comes on with the button',
      );
      expect(rule, {
        'name': 'The light comes on with the button',
        'when': [
          {
            'on': 'porch.btn',
            'change': {'to': true},
          },
        ],
        'then': [
          {
            'do': 'porch.porch_light',
            'params': {'value': true},
          },
        ],
      });
    });

    test('a check with no step, or no output after it, is no rule', () {
      expect(
        ruleOfCheck(
          _check({
            'kind': 'pin',
            'expect': [
              {'pin': 'D9', 'at_ms': 800, 'level': 'high'},
            ],
            'prompt': 'It is on',
          }),
          plan,
          'porch',
          name: 'x',
        ),
        isNull,
      );
      expect(
        ruleOfCheck(
          _check({
            'kind': 'pin',
            'run_ms': 2000,
            'steps': [
              {'at_ms': 1500, 'press': 'btn'},
            ],
            'expect': [
              {'pin': 'D9', 'at_ms': 800, 'level': 'high'},
            ],
            'prompt': 'It is on',
          }),
          plan,
          'porch',
          name: 'x',
        ),
        isNull,
      );
    });
  });

  group('My parts kinds', () {
    test('a part of your own gets a kind from its name', () {
      expect(customPartKind('  9 V Battery clip! '), 'item:9_v_battery_clip');
      expect(customPartKind('***'), 'item:part');
    });
  });
}
