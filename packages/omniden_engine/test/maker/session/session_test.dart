@Timeout(Duration(seconds: 120))
library;

import 'dart:async';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/learn/lesson_files.dart';
import 'package:test/test.dart';

/// An LED straight from a pin to ground, with nothing to limit its current.
const _noResistor = '''
format: 1
board: uno
parts:
  - {id: led1, kind: led}
nets:
  - [board.D9, led1.anode]
  - [led1.cathode, board.GND]
''';

const _blink = '''
void setup() { pinMode(13, OUTPUT); Serial.begin(9600); Serial.println("hi"); }
void loop() { digitalWrite(13, HIGH); delay(50); digitalWrite(13, LOW); delay(50); }
''';

/// Sessions on [runner], with every event they send kept in order.
class _Bench {
  _Bench(SessionRunnerFactory runner, {Duration? idle})
    : sessions = SessionCommands(
        emit: (e) => events.add(e),
        runner: runner,
        agentIdle: idle ?? agentSessionIdle,
      );

  static final events = <Map<String, Object?>>[];
  final SessionCommands sessions;

  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) => sessions.commands[command]!(args);

  Future<String> open(Map<String, Object?> args) async {
    final r = await call(SessionCommand.open, args);
    return '${(r['session'] as Map)['id']}';
  }

  Iterable<Map<String, Object?>> of(String id, [String? kind]) => events.where(
    (e) =>
        e['event'] == sessionEventName &&
        e['session'] == id &&
        (kind == null || e['kind'] == kind),
  );

  /// Waits until an event of [kind] on [id] passes [test].
  Future<Map<String, Object?>> until(
    String id,
    String kind, [
    bool Function(Map<String, Object?> data)? test,
  ]) async {
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 20)) {
      for (final e in of(id, kind)) {
        if (test == null || test((e['data'] as Map).cast())) return e;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('no $kind event on $id that passes');
  }
}

String _state(Map<String, Object?> e) => '${(e['data'] as Map)['state']}';

void main() {
  final lessons = builtInLessons;
  setUp(_Bench.events.clear);

  for (final (name, runner) in [
    ('on an isolate', IsolateSessionRunner.new),
    ('on this isolate', LocalSessionRunner.new),
  ]) {
    group('a session $name', () {
      late _Bench b;
      setUp(() => b = _Bench(runner));
      tearDown(() => b.sessions.closeAll());

      test('opens paused, with its target and how exact it is', () async {
        final r = await b.call(SessionCommand.open, {'lesson': 'uno-01'});
        final s = r['session'] as Map;
        expect(s['state'], SessionState.paused);
        expect(s['target'], SessionTarget.chip);
        expect(s['fidelity'], 'cycle');
        expect(s['t'], 0);
        final caps = {
          for (final c in s['capabilities'] as List) (c as Map)['name']: c,
        };
        expect((caps['step_instruction'] as Map)['ok'], isTrue);
        expect((caps['pause'] as Map)['ok'], isTrue);
        expect(
          caps.keys,
          containsAll(['run', 'input_press', 'serial_monitor']),
        );
        final first = await b.until('${s['id']}', SessionKind.state);
        expect(_state(first), SessionState.paused);
      });

      test('runs, pauses, steps, resets, stops and closes', () async {
        final id = await b.open({'lesson': 'uno-01'});
        await b.call(SessionCommand.run, {'session': id});
        await b.until(id, SessionKind.state, (d) => d['state'] == 'running');
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final paused = await b.call(SessionCommand.pause, {'session': id});
        final at = (paused['session'] as Map)['t'] as int;
        expect(at, greaterThan(0), reason: 'time ran while it ran');
        expect((paused['session'] as Map)['state'], SessionState.paused);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final still = await b.call(SessionCommand.step, {
          'session': id,
          'count': 3,
        });
        // The chip model stops after the instruction that crosses the time.
        expect((still['session'] as Map)['t'], closeTo(at + 3 * 1000000, 2000));
        final before = (still['session'] as Map)['t'] as int;
        final instr = await b.call(SessionCommand.step, {
          'session': id,
          'by': 'instruction',
          'count': 10,
        });
        // Ten instructions at 16 MHz take about a microsecond, nowhere near
        // the millisecond a step by time moves.
        final moved = ((instr['session'] as Map)['t'] as int) - before;
        expect(moved, inInclusiveRange(1, 10000));
        final reset = await b.call(SessionCommand.reset, {'session': id});
        expect((reset['session'] as Map)['t'], 0);
        expect((reset['session'] as Map)['epoch'], 1);
        await b.until(
          id,
          SessionKind.state,
          (d) => d['why'] == 'reset' && d['epoch'] == 1,
        );
        await b.call(SessionCommand.stop, {'session': id});
        await expectLater(
          b.call(SessionCommand.run, {'session': id}),
          throwsA(
            isA<ApiError>().having((e) => e.message, 'm', contains('Reset')),
          ),
        );
        await b.call(SessionCommand.reset, {'session': id});
        final list = await b.call(SessionCommand.list);
        expect(
          [for (final s in list['sessions'] as List) (s as Map)['id']],
          [id],
        );
        await b.call(SessionCommand.close, {'session': id});
        await b.until(id, SessionKind.state, (d) => d['state'] == 'closed');
        expect((await b.call(SessionCommand.list))['sessions'], isEmpty);
        await expectLater(
          b.call(SessionCommand.run, {'session': id}),
          throwsA(isA<ApiError>().having((e) => e.type, 'type', 'not_found')),
        );
      });

      test('numbers every event in order, with no gaps', () async {
        final id = await b.open({'lesson': 'uno-01', 'frames': 20});
        await b.call(SessionCommand.run, {'session': id});
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await b.call(SessionCommand.close, {'session': id});
        await b.until(id, SessionKind.state, (d) => d['state'] == 'closed');
        final seqs = [for (final e in b.of(id)) e['seq'] as int];
        expect(seqs, List.generate(seqs.length, (i) => i));
      });

      test('sends serial, pin and part events, and takes serial in', () async {
        final id = await b.open({
          'lesson': 'uno-05',
          'pins': ['D9'],
        });
        await b.call(SessionCommand.run, {'session': id});
        final hello = await b.until(
          id,
          SessionKind.serial,
          (d) => '${d['text']}'.contains('Type on or off'),
        );
        expect((hello['data'] as Map)['port'], 'uart0');
        await b.call(SessionCommand.serialWrite, {
          'session': id,
          'text': 'on',
          'newline': true,
        });
        await b.until(
          id,
          SessionKind.serial,
          (d) => '${d['text']}'.contains('LED on'),
        );
        final pin = await b.until(
          id,
          SessionKind.pin,
          (d) => (d['levels'] as List).contains(1),
        );
        expect((pin['data'] as Map)['pin'], 'D9');
        expect((pin['data'] as Map)['gpio'], 9);
        final led = await b.until(
          id,
          SessionKind.part,
          (d) => d['part'] == 'led1' && (d['state'] as Map)['on'] == true,
        );
        expect((led['data'] as Map)['kind'], 'led');
      });

      test('a press goes through to the program', () async {
        final id = await b.open({'lesson': 'uno-06'});
        await b.call(SessionCommand.run, {'session': id});
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await b.call(SessionCommand.input, {
          'session': id,
          'part': 'btn',
          'action': 'press',
        });
        await b.until(
          id,
          SessionKind.part,
          (d) => d['part'] == 'led1' && (d['state'] as Map)['on'] == true,
        );
        await b.call(SessionCommand.input, {
          'session': id,
          'part': 'btn',
          'action': 'release',
        });
        await b.until(
          id,
          SessionKind.part,
          (d) => d['part'] == 'led1' && (d['state'] as Map)['on'] == false,
        );
        await expectLater(
          b.call(SessionCommand.input, {'session': id, 'part': 'nope'}),
          throwsA(isA<ApiError>().having((e) => e.type, 'type', 'not_found')),
        );
        final error = await b.until(id, SessionKind.error);
        expect((error['data'] as Map)['type'], 'not_found');
      });

      test('reports a wiring problem as a problem event', () async {
        final id = await b.open({
          'circuit': _noResistor,
          'sketch':
              'void setup() { pinMode(9, OUTPUT); '
              'digitalWrite(9, HIGH); }\nvoid loop() {}\n',
        });
        await b.call(SessionCommand.run, {'session': id});
        final p = await b.until(
          id,
          SessionKind.problem,
          (d) => (d['where'] as List).contains('led1'),
        );
        expect((p['data'] as Map)['where'], contains('led1'));
        expect((p['data'] as Map)['physics'], isNotEmpty);
      });

      test('frames come at the rate asked for, and only then', () async {
        final id = await b.open({'lesson': 'uno-01'});
        await b.call(SessionCommand.run, {'session': id});
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(b.of(id, SessionKind.frame), isEmpty);
        await b.call(SessionCommand.watch, {'session': id, 'frames': 10});
        final from = b.of(id, SessionKind.frame).length;
        await Future<void>.delayed(const Duration(milliseconds: 1000));
        final got = b.of(id, SessionKind.frame).length - from;
        expect(got, inInclusiveRange(5, 14));
        final last = b.of(id, SessionKind.frame).last;
        expect(last['t'], greaterThan(0));
        final f = last['data'] as Map;
        for (final k in ['parts', 'volts', 'pins', 'running', 'speed']) {
          expect(f, contains(k));
        }
      });

      test('the network tool reaches a board with a radio', () async {
        final id = await b.open({'lesson': 'esp32-07'});
        await b.call(SessionCommand.run, {'session': id});
        await b.until(
          id,
          SessionKind.net,
          (d) => '${d['network']}'.contains('ip'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final r = await b.call(SessionCommand.net, {
          'session': id,
          'action': 'fetch',
          'url': '/',
        });
        expect((r['session'] as Map)['done'], isTrue);
        await b.until(
          id,
          SessionKind.net,
          (d) => '${d['network']}'.contains('pages'),
        );
        await expectLater(
          b.call(SessionCommand.net, {'session': id, 'action': 'publish'}),
          throwsA(
            isA<ApiError>().having(
              (e) => e.message,
              'm',
              'publish needs topic',
            ),
          ),
        );
      });

      test('a check on a session sends its lines as check events', () async {
        final id = await b.open({'lesson': 'uno-01'});
        final r = await b.call(SessionCommand.runFor, {
          'session': id,
          'check': true,
        });
        expect((r['check'] as Map)['passed'], isTrue);
        final line = await b.until(id, SessionKind.check);
        expect((line['data'] as Map)['ok'], isTrue);
        expect((line['data'] as Map)['want'], isNotEmpty);
      });

      test('runFor on a session runs it on from where it is', () async {
        final id = await b.open({'circuit': _blinkCircuit, 'sketch': _blink});
        final first = await b.call(SessionCommand.runFor, {
          'session': id,
          'ms': 500,
        });
        final s = first['session'] as Map;
        expect(s['serial'], contains('hi'));
        final pins = s['pins'] as Map;
        expect((pins['D13'] as Map)['changes'], inInclusiveRange(8, 11));
        final again = await b.call(SessionCommand.runFor, {
          'session': id,
          'ms': 500,
        });
        expect((again['session'] as Map)['serial'], isNot(contains('hi')));
      });
    });
  }

  group('opening', () {
    late _Bench b;
    setUp(() => b = _Bench(IsolateSessionRunner.new));
    tearDown(() => b.sessions.closeAll());

    test('picks the interpreter for source alone, and says so', () async {
      final r = await b.call(SessionCommand.open, {
        'circuit': _blinkCircuit,
        'sketch': _blink,
      });
      final s = r['session'] as Map;
      expect(s['target'], SessionTarget.interp);
      expect(s['fidelity'], 'source');
      expect(s['runsOn'], interpNote);
    });

    test('refuses a target the board or the program cannot run', () async {
      final esp = lessons.find('esp32-01')!;
      await expectLater(
        b.call(SessionCommand.open, {
          'circuit': esp.circuit,
          'sketch': esp.sketch,
          'target': SessionTarget.chip,
        }),
        throwsA(isA<ApiError>().having((e) => e.type, 'type', 'unsupported')),
      );
      await expectLater(
        b.call(SessionCommand.open, {
          'circuit': _blinkCircuit,
          'sketch': _blink,
          'target': SessionTarget.chip,
        }),
        throwsA(isA<ApiError>().having((e) => e.message, 'm', contains('hex'))),
      );
      await expectLater(
        b.call(SessionCommand.open, {
          'lesson': 'uno-01',
          'target': 'board:/dev/ttyUSB0',
        }),
        throwsA(isA<ApiError>().having((e) => e.type, 'type', 'unsupported')),
      );
      await expectLater(
        b.call(SessionCommand.open, {'circuit': 'not: [a circuit'}),
        throwsA(isA<ApiError>().having((e) => e.type, 'type', 'invalid')),
      );
      expect((await b.call(SessionCommand.list))['sessions'], isEmpty);
    });

    test('a sketch that does not compile opens failed, with where', () async {
      final r = await b.call(SessionCommand.open, {
        'circuit': _blinkCircuit,
        'sketch': 'void setup() { while (1) }\n',
      });
      final s = r['session'] as Map;
      expect(s['state'], SessionState.failed);
      final id = '${s['id']}';
      final e = await b.until(id, SessionKind.state);
      expect('${(e['data'] as Map)['why']}', contains('Line'));
    });
  });

  group('agents', () {
    test('hold two sessions at most, and an idle one closes', () async {
      final b = _Bench(
        IsolateSessionRunner.new,
        idle: const Duration(seconds: 2),
      );
      addTearDown(b.sessions.closeAll);
      final one = await b.open({'lesson': 'uno-01', 'owner': sessionByAgent});
      final two = await b.open({'lesson': 'uno-01', 'owner': sessionByAgent});
      await expectLater(
        b.open({'lesson': 'uno-01', 'owner': sessionByAgent}),
        throwsA(isA<ApiError>().having((e) => e.message, 'm', contains('2'))),
      );
      // The user's own sessions are not counted.
      await b.open({'lesson': 'uno-01'});
      final closed = await b.until(
        one,
        SessionKind.state,
        (d) => d['state'] == 'closed',
      );
      expect((closed['data'] as Map)['why'], contains('idle'));
      await b.until(two, SessionKind.state, (d) => d['state'] == 'closed');
      final left = (await b.call(SessionCommand.list))['sessions'] as List;
      expect([for (final s in left) (s as Map)['owner']], ['user']);
    });
  });

  test('a batch run closes its session when it is done', () async {
    final b = _Bench(IsolateSessionRunner.new);
    final r = await b.call(SessionCommand.runFor, {
      'circuit': _blinkCircuit,
      'sketch': _blink,
      'ms': 1000,
    });
    expect(r['serial'], contains('hi'));
    expect(r['target'], SessionTarget.interp);
    expect(
      ((r['pins'] as Map)['D13'] as Map)['changes'],
      inInclusiveRange(18, 21),
    );
    expect((await b.call(SessionCommand.list))['sessions'], isEmpty);
    await expectLater(
      b.call(SessionCommand.runFor, {
        'circuit': _blinkCircuit,
        'sketch':
            'void setup() { pinMode(9, OUTPUT); }\n'
            'void loop() { digitalWrite(9, HIGH); digitalWrite(9, LOW); }\n',
        'ms': 60000,
        simWallArg: 200,
      }),
      throwsA(isA<ApiError>().having((e) => e.type, 'type', 'timeout')),
    );
  });
}

/// The Uno with an LED on D13, so the batch run reports the pin.
const _blinkCircuit = '''
format: 1
board: uno
parts:
  - {id: r1, kind: resistor, props: {ohms: 220}}
  - {id: led1, kind: led}
nets:
  - [board.D13, r1.a]
  - [r1.b, led1.anode]
  - [led1.cathode, board.GND]
''';
