import 'dart:io';

import 'package:omniden_engine/src/learn/built_in_lessons.g.dart';
import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:omniden_engine/src/learn/lesson_validate.dart';
import 'package:omniden_sim/omniden_sim.dart' show partKindById;
import 'package:test/test.dart';

/// The shipped lessons: each one valid, each check passing in the
/// simulator against the lesson's own compiled program, and each exercise
/// answer passing its exercise's check.
void main() {
  final set = builtInLessons;

  group('the shipped lessons', () {
    test('match the lessons folder they are generated from', () {
      final onDisk = lessonFilesIn(Directory('../../lessons'));
      expect(
        {
          for (final e in onDisk.entries)
            e.key: e.value.replaceAll('\r\n', '\n'),
        },
        builtInLessonFiles,
        reason: 'run dart run tool/embed_lessons.dart',
      );
    });

    test('every lesson validates, with its compiled programs', () {
      expect(validateLessons(set), isEmpty);
    });

    test('are the Foundations track of 9 and the Uno track of 21', () {
      expect(set.tracks.map((t) => t.id), ['foundations', 'uno']);
      expect(set.track('uno')!.after, ['foundations']);
      final foundations = set.lessons.where((l) => l.track == 'foundations');
      final uno = set.lessons.where((l) => l.track == 'uno');
      expect(foundations.map((l) => l.number), List.generate(9, (i) => i + 1));
      expect(uno.map((l) => l.number), List.generate(21, (i) => i + 1));
      expect(set.lessons.first.id, 'foundations-01');
      expect(set.lessons.last.id, 'uno-21');
    });

    test('keep the learning plan numbers, so lessons done stay done', () {
      // The learner's plan lessons 01 to 16 are the Uno track's 01 to 16.
      for (var n = 1; n <= 16; n++) {
        final l = set.lessons.where((l) => l.plan == n).single;
        expect(l.id, 'uno-${n.toString().padLeft(2, '0')}');
      }
      expect(set.find('uno-01')!.title, contains('built-in LED'));
      expect(set.find('uno 2')!.title, contains('pin 9'));
      expect(set.find('uno/03')!.title, contains('pin 4'));
      expect(set.find('uno-04')!.title, contains('pin 5'));
      // A bare number is in both tracks, so it names neither.
      expect(set.find('5'), isNull);
      expect(set.find('17')!.id, 'uno-17');
    });

    test('list under needs only parts the simulator lacks', () {
      final needing = {
        for (final l in set.lessons)
          if (l.needs.isNotEmpty) l.id: l.needs,
      };
      expect(needing, {
        'uno-10': ['pir'],
        'uno-12': ['npn_transistor'],
        'uno-14': ['relay_module'],
        'uno-15': ['hc05'],
        'uno-16': ['pir'],
        'uno-20': ['shift_register_74hc595'],
      });
      for (final kinds in needing.values) {
        for (final k in kinds) {
          expect(partKindById.containsKey(k), isFalse, reason: k);
        }
      }
    });

    test('have the seven sections in order and a three-question quiz', () {
      for (final l in set.lessons) {
        expect(l.sections.keys, lessonSections, reason: l.id);
        expect(l.quiz, hasLength(3), reason: l.id);
        expect(l.exercises.length, inInclusiveRange(2, 3), reason: l.id);
      }
    });

    test(
      'mains safety is a manual check, before the lesson on building well',
      () {
        final mains = set.find('foundations-08')!;
        expect(mains.check.kind, 'manual');
        expect(mains.safety, isNotNull);
        // The only manual lesson check: every other lesson proves itself.
        expect(
          set.lessons.where((l) => l.check.kind == 'manual').map((l) => l.id),
          ['foundations-08'],
        );
        expect(
          set.find('foundations-09')!.title,
          'Build and check a circuit well',
        );
      },
    );

    test('teach good practice in front, in the Learn section', () {
      final withBlock = [
        for (final l in set.lessons)
          if (l.sections['Learn']!.contains('### Good practice')) l.id,
      ];
      for (final id in [
        'foundations-02',
        'foundations-09',
        'uno-01',
        'uno-06',
        'uno-08',
        'uno-13',
        'uno-21',
      ]) {
        expect(withBlock, contains(id));
      }
      // The block comes before the part that stays collapsed.
      for (final l in set.lessons) {
        final learn = l.sections['Learn']!;
        final good = learn.indexOf('### Good practice');
        final deeper = learn.indexOf('### The deeper idea');
        if (good >= 0 && deeper >= 0) {
          expect(good, lessThan(deeper), reason: l.id);
        }
      }
    });

    test('use no names of other products in their text', () {
      final names = RegExp(
        r'\b(Wokwi|Tinkercad|Fritzing|Adafruit|SparkFun|Digi-?Key|Amazon|'
        r'Google|Apple|Microsoft|Arduino IDE|PlatformIO|YouTube)\b',
        caseSensitive: false,
      );
      for (final e in builtInLessonFiles.entries) {
        if (!e.key.endsWith('.md') && !e.key.endsWith('.yaml')) continue;
        expect(names.hasMatch(e.value), isFalse, reason: e.key);
      }
    });
  });

  group('each check passes in the simulator', () {
    for (final l in set.lessons) {
      if (!l.simulates || l.check.kind == 'manual') continue;
      test('${l.id} ${l.title}', () {
        final r = runCheckInSimulator(l.check, circuit: l.circuit, hex: l.hex!);
        expect(r.passed, isTrue, reason: _why(r));
      });
    }
  });

  group('each exercise answer passes its check', () {
    for (final l in set.lessons) {
      if (!l.simulates) continue;
      for (final e in l.exercises) {
        if (e.check.kind == 'manual') continue;
        test('${l.id} exercise ${e.number}, ${e.title}', () {
          final r = runCheckInSimulator(
            e.check,
            circuit: e.circuit ?? l.circuit,
            hex: e.answerHex!,
          );
          expect(r.passed, isTrue, reason: _why(r));
        });
      }
    }
  });

  group('the checks tell a right program from a wrong one', () {
    test('the lesson sketch fails an exercise that asks for a change', () {
      final l = set.find('uno-06')!;
      final e = l.exercises.first;
      final r = runCheckInSimulator(e.check, circuit: l.circuit, hex: l.hex!);
      expect(r.passed, isFalse);
      expect(r.lines.where((x) => !x.ok), isNotEmpty);
    });

    test('a wiring danger fails a check that otherwise holds', () {
      final l = set.find('uno-06')!;
      // The resistor taken out: the LED sits straight on pin 9.
      final bare = l.circuit
          .replaceAll('[board.D9, r1.a]', '[board.D9, led1.anode]')
          .replaceAll('  - [r1.b, led1.anode]\n', '');
      final r = runCheckInSimulator(
        l.check,
        circuit: bare.replaceFirst(
          RegExp(r'  - id: r1\n(    .*\n)+?(?=  - id: led1)'),
          '',
        ),
        hex: l.hex!,
      );
      expect(r.passed, isFalse);
      expect(r.lines.where((x) => x.want == 'no wiring dangers'), isNotEmpty);
      expect(r.problems.map((p) => p.code), contains('led_overcurrent'));
    });

    test('a reset step keeps EEPROM and the serial text from before it', () {
      final l = set.find('uno-19')!;
      expect(l.check.steps.map((s) => s.action), contains('reset'));
      final r = runCheckInSimulator(l.check, circuit: l.circuit, hex: l.hex!);
      expect(r.serial, contains('Boot count: 1'));
      expect(r.serial, contains('Boot count: 2'));
    });
  });

  group('a check on the real board', () {
    final serial = set.find('uno-05')!.exercises[1].check;

    test('reads the lines the board printed', () {
      final ok = checkOnBoard(
        serial,
        serial: 'Type on or off.\r\nLED is off\r\nLED on\r\nLED is on\r\n',
      );
      expect(ok.passed, isTrue);
      expect(ok.where, 'board');
      final missing = checkOnBoard(serial, serial: 'Type on or off.\r\n');
      expect(missing.passed, isFalse);
      expect(missing.lines.where((l) => !l.ok), hasLength(3));
    });

    test('takes the meter reading the learner gives', () {
      final meter = set.find('foundations-01')!.check;
      expect(checkOnBoard(meter).passed, isNull);
      expect(checkOnBoard(meter).todo.single, contains('Read the current'));
      expect(checkOnBoard(meter, reading: 9.1).passed, isTrue);
      expect(checkOnBoard(meter, reading: 30).passed, isFalse);
    });

    test('asks whether the learner saw a pin check', () {
      final pin = set.find('uno-06')!.check;
      expect(checkOnBoard(pin).passed, isNull);
      expect(checkOnBoard(pin, seen: true).passed, isTrue);
      expect(checkOnBoard(pin, seen: false).passed, isFalse);
    });
  });

  group('the validator', () {
    final base = {
      for (final e in builtInLessonFiles.entries)
        if (e.key == 'tracks.yaml' || e.key.startsWith('uno/06-button-led/'))
          e.key: e.value,
    };
    const md = 'uno/06-button-led/lesson.md';

    List<String> issuesWith(String path, String Function(String) change) {
      final files = {...base, path: change(base[path]!)};
      return [
        for (final i in validateLessons(LessonSet.read(files))) i.toString(),
      ];
    }

    test('passes the lesson as it is', () {
      expect(validateLessons(LessonSet.read(base)), isEmpty);
    });

    test('wants the seven sections in order', () {
      final issues = issuesWith(
        md,
        (t) => t.replaceFirst('## Wire', '## Wiring'),
      );
      expect(issues.single, contains('The sections must be Learn, Wire'));
      final swapped = issuesWith(md, (t) {
        final code = t.indexOf('## Code');
        final sim = t.indexOf('## Simulate');
        return t.substring(0, code) +
            t.substring(sim, t.indexOf('## Build')) +
            t.substring(code, sim) +
            t.substring(t.indexOf('## Build'));
      });
      expect(swapped.single, contains('in that order'));
    });

    test('wants the circuit valid and on the lesson\'s board', () {
      expect(
        issuesWith(
          'uno/06-button-led/circuit.yaml',
          (t) => t.replaceFirst('kind: button', 'kind: pir'),
        ).join('\n'),
        contains('Unknown kind "pir"'),
      );
      expect(
        issuesWith(
          'uno/06-button-led/circuit.yaml',
          (t) => t.replaceFirst('board: uno', 'board: nano'),
        ).join('\n'),
        contains('the lesson is for uno'),
      );
      expect(
        issuesWith(md, (t) => t.replaceFirst('board: uno', 'board: esp32')),
        anyElement(contains('track is for uno and nano')),
      );
    });

    test('wants a well formed check that names real parts and pins', () {
      expect(
        issuesWith(md, (t) => t.replaceFirst('kind: pin', 'kind: lcd')),
        anyElement(contains('Must be one of serial, plot, meter, pin, manual')),
      );
      expect(
        issuesWith(md, (t) => t.replaceFirst('press: btn', 'press: knob1')),
        anyElement(contains('no part is called knob1')),
      );
      expect(
        issuesWith(
          md,
          (t) => t.replaceFirst('pin: D9, at_ms: 400', 'pin: D22, at_ms: 400'),
        ),
        anyElement(contains('has no pin D22')),
      );
      expect(
        issuesWith(md, (t) => t.replaceFirst(RegExp(r'  prompt: .*\n'), '')),
        anyElement(contains('Says what to look for on the real board')),
      );
      expect(
        issuesWith(
          md,
          (t) => t.replaceFirst('at_ms: 1000, release', 'at_ms: 5000, release'),
        ),
        anyElement(contains('after run_ms')),
      );
    });

    test('wants three questions and answers that are choices', () {
      expect(
        issuesWith(
          md,
          (t) => t.replaceFirst('    answer: 0\n', '    answer: 7\n'),
        ),
        anyElement(contains('Is the index of a choice')),
      );
      expect(
        issuesWith(
          md,
          (t) => t.replaceFirst(
            RegExp(r'  - question: The internal[\s\S]*?(?=---)'),
            '',
          ),
        ),
        anyElement(contains('Has 2 questions, not 3')),
      );
    });

    test('wants the id from the folder and the programs compiled', () {
      expect(
        issuesWith(md, (t) => t.replaceFirst('id: uno-06', 'id: uno-6')),
        anyElement(contains('Must be uno-06, from the folder')),
      );
      final noHex = {...base}..remove('uno/06-button-led/sketch/sketch.hex');
      expect(
        validateLessons(LessonSet.read(noHex)).join('\n'),
        contains('There is no sketch.hex'),
      );
      expect(
        validateLessons(LessonSet.read(noHex), requireHex: false),
        isEmpty,
      );
    });

    test('refuses a pin left unconnected unless the exercise means it', () {
      const ex = 'uno/06-button-led/exercises/3-both-buttons';
      String open(String t) =>
          t.replaceFirst('[btn.b, btn2.b, board.GND]', '[btn.b, board.GND]');
      final circuit = base['$ex/circuit.yaml']!;
      expect(open(circuit), isNot(circuit), reason: 'the test edits a net');
      expect(
        issuesWith('$ex/circuit.yaml', open),
        anyElement(contains('not connected')),
      );
      final files = {
        ...base,
        '$ex/circuit.yaml': open(circuit),
        '$ex/exercise.yaml': base['$ex/exercise.yaml']!.replaceFirst(
          'check:\n',
          'check:\n  allow_problems: [open_pin]\n',
        ),
      };
      expect([
        for (final i in validateLessons(LessonSet.read(files)))
          if (i.path.contains('3-both-buttons')) i.toString(),
      ], isEmpty);
    });

    test('refuses a needs entry for a part the simulator models', () {
      expect(
        issuesWith(
          md,
          (t) =>
              t.replaceFirst('board: uno\n', 'board: uno\nneeds: [button]\n'),
        ),
        anyElement(contains('which the simulator does model')),
      );
    });
  });
}

String _why(CheckResult r) => [
  for (final l in r.lines) '${l.ok ? 'ok' : 'NO'} ${l.want}: ${l.got}',
  for (final p in r.problems) '${p.severity.name} ${p.code}: ${p.message}',
].join('\n');
