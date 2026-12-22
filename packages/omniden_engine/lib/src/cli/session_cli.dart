import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import '../api/local_client.dart';
import '../maker/session/session_commands.dart';
import '../maker/session/session_event.dart';
import 'api_verb.dart';
import 'house_view.dart' show withoutHouseView;
import 'omni_command_runner.dart';
import 'one_shot.dart';
import 'sim_cli.dart' show value;

const _json = JsonEncoder.withIndent('  ');

typedef _Build = Future<Map<String, Object?>> Function(ArgResults a);

/// Said beside a session opened with no hub running: the engine the
/// command opened closes with it, and the session with the engine.
const _noHubNote =
    'No omni hub runs, so this session closed when the command ended. Run '
    'omni hub to keep sessions open, or run one headless with omni session '
    'run SOURCE --for 2s';

/// One `omni session` verb: builds the command's args, sends it, prints
/// the reply.
class _Verb extends Command<int> with SendsApiCommand {
  _Verb(
    this.name,
    this.description,
    this.apiCommand,
    this._build, {
    this.usageLine = '',
    void Function(ArgParser)? options,
  }) {
    options?.call(argParser);
  }

  @override
  final String name;
  @override
  final String description;
  @override
  final String apiCommand;
  final _Build _build;
  final String usageLine;

  @override
  String get invocation =>
      '${super.invocation.replaceFirst(' [arguments]', '')} $usageLine'
          .trimRight();

  @override
  Future<int> run() async {
    final args = await _build(argResults!);
    final omni = runner! as OmniCommandRunner;
    final engine = await omni.connect();
    try {
      final result = await engine.handle(apiCommand, args);
      final shown = {
        ...result,
        if (apiCommand == SessionCommand.open &&
            result['ok'] == true &&
            withoutHouseView(engine) is InProcessConnection)
          'note': _noHubNote,
      };
      omni.out.writeln(_json.convert(shown));
      return result['ok'] == true ? 0 : 1;
    } finally {
      await closeOneShot(engine);
    }
  }
}

class _Group extends Command<int> {
  _Group(this.name, this.description, List<Command<int>> verbs) {
    verbs.forEach(addSubcommand);
  }

  @override
  final String name;
  @override
  final String description;
}

List<String> _words(ArgResults a, int count, String what) {
  if (a.rest.length != count) throw UsageException('needs $what', '');
  return a.rest;
}

/// What to run, as a session command takes it: a circuit file's text, a
/// stored circuit's id (`c3`) or a lesson's id (`uno-06`).
Future<Map<String, Object?>> sourceArgs(String source, ArgResults a) async {
  final file = File(source);
  final Map<String, Object?> what = await file.exists()
      ? {'circuit': await file.readAsString()}
      : RegExp(r'^c\d+$').hasMatch(source)
      ? {'id': source}
      : {'lesson': source};
  if (a.options.contains('exercise') && a['exercise'] != null) {
    final n = int.tryParse(a['exercise'] as String);
    if (n == null) throw UsageException('--exercise is a number', '');
    what['exercise'] = n;
  }
  if (a.options.contains('target') && a['target'] != null) {
    what['target'] = a['target'];
  }
  for (final k in ['hex', 'sketch']) {
    if (a.options.contains(k) && a[k] != null) {
      final f = File(a[k] as String);
      if (!await f.exists()) throw UsageException('no $k file ${f.path}', '');
      what[k] = await f.readAsString();
    }
  }
  return what;
}

void _sourceOptions(ArgParser p) => p
  ..addOption(
    'target',
    help:
        'Where it runs: sim.chip (the chip model) or sim.interp (the '
        'interpreter). Defaults to the most exact one the board has.',
  )
  ..addOption('exercise', help: 'A lesson exercise, by number.')
  ..addOption('hex', help: 'A compiled program: an Intel HEX file.')
  ..addOption('sketch', help: 'A sketch (.ino) for the interpreter.');

/// A session id such as `s3`.
bool _isSession(String word) => RegExp(r'^s\d+$').hasMatch(word);

/// `2s`, `500ms`, `1.5s` or a bare number of milliseconds, in
/// milliseconds.
int durationMs(String text) {
  final m = RegExp(r'^(\d+(?:\.\d+)?)\s*(ms|s)?$').firstMatch(text.trim());
  if (m == null) throw UsageException('$text is not a time, such as 2s', '');
  final n = double.parse(m[1]!);
  return (m[2] == 's' ? n * 1000 : n).round();
}

Map<String, Object?> _session(ArgResults a) => {
  'session': _words(a, 1, 'a session id, such as s1').single,
};

/// `omni session run`: runs a session live, or headless with `--for`.
class _Run extends Command<int> implements ApiVerb {
  _Run() {
    argParser
      ..addOption('speed', help: 'Times real time, 0.25 to 10.')
      ..addOption(
        'for',
        help:
            'Run headless for this long of simulated time (2s, 500ms) and '
            'print what it printed, its problems and its pins.',
      )
      ..addFlag(
        'watch',
        negatable: false,
        help: 'With --for, also print each session event as a JSON line.',
      );
    _sourceOptions(argParser);
  }

  @override
  String get name => 'run';

  @override
  String get description =>
      'Run a session: omni session run S [--speed 2]. With --for 2s it runs '
      'headless for that long, on session S or on a SOURCE (a circuit file, '
      'a circuit id or a lesson id), and prints what happened.';

  @override
  String get invocation => 'omni session run S|SOURCE [--for 2s]';

  @override
  Iterable<String> get apiCommands => const [
    SessionCommand.run,
    SessionCommand.runFor,
  ];

  @override
  Future<int> run() async {
    final a = argResults!;
    final word = _words(a, 1, 'a session id or a SOURCE').single;
    final omni = runner! as OmniCommandRunner;
    final forText = a['for'] as String?;
    final speed = a['speed'] == null
        ? null
        : num.tryParse(a['speed'] as String) ??
              (throw UsageException('--speed is a number', ''));
    if (forText == null && !_isSession(word)) {
      throw UsageException('run a SOURCE with --for, or name a session', '');
    }
    final ms = forText == null ? 0 : durationMs(forText);
    final engine = await omni.connect();
    try {
      if (forText == null) {
        final r = await engine.handle(SessionCommand.run, {
          'session': word,
          'speed': ?speed,
        });
        omni.out.writeln(_json.convert(r));
        return r['ok'] == true ? 0 : 1;
      }
      if (!a.flag('watch')) {
        final r = await engine.handle(SessionCommand.runFor, {
          if (_isSession(word))
            'session': word
          else
            ...await sourceArgs(word, a),
          'ms': ms,
        });
        omni.out.writeln(_json.convert(r));
        return r['ok'] == true ? 0 : 1;
      }
      return await _watchRun(omni, engine, word, ms, a);
    } finally {
      await closeOneShot(engine);
    }
  }

  /// Opens [word] when it is a SOURCE, runs it headless for [ms] while
  /// printing its events, then closes what it opened.
  Future<int> _watchRun(
    OmniCommandRunner omni,
    EngineConnection engine,
    String word,
    int ms,
    ArgResults a,
  ) async {
    var session = word;
    final events = await engine.events();
    final printed = <Map<String, Object?>>[];
    final sub = events.listen((e) {
      if (e['event'] == sessionEventName && e['session'] == session) {
        printed.add(e);
        omni.out.writeln(jsonEncode(e));
      }
    });
    final opened = !_isSession(word);
    try {
      if (opened) {
        final o = await engine.handle(
          SessionCommand.open,
          await sourceArgs(word, a),
        );
        if (o['ok'] != true) {
          omni.out.writeln(_json.convert(o));
          return 1;
        }
        session = '${(o['session'] as Map)['id']}';
      }
      final r = await engine.handle(SessionCommand.runFor, {
        'session': session,
        'ms': ms,
      });
      // The events the run sent come a moment after its answer.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      omni.out.writeln(_json.convert(r));
      return r['ok'] == true ? 0 : 1;
    } finally {
      if (opened && session != word) {
        await engine.handle(SessionCommand.close, {'session': session});
      }
      await sub.cancel();
    }
  }
}

/// `omni session watch S`: prints a session's events as JSON lines.
class _Watch extends Command<int> implements ApiVerb {
  _Watch() {
    argParser
      ..addOption(
        'frames',
        help: 'Frames a second to take as well, 0 to 60. Default: none.',
      )
      ..addOption(
        'pins',
        help: 'Board pins whose changes to print, such as D13,D2.',
      )
      ..addOption(
        'seconds',
        help: 'Stop after this many seconds. Default: until it closes.',
      );
  }

  @override
  String get name => 'watch';

  @override
  String get description =>
      'Print a session\'s events as JSON lines: its state, serial text, '
      'problems, pins, parts and network, and frames with --frames. Needs '
      'omni hub, which keeps the session open.';

  @override
  String get invocation => 'omni session watch S [--frames 10] [--pins D13]';

  @override
  Iterable<String> get apiCommands => const [SessionCommand.watch];

  @override
  Future<int> run() async {
    final a = argResults!;
    final session = _words(a, 1, 'a session id, such as s1').single;
    final seconds = a['seconds'] == null
        ? null
        : int.tryParse(a['seconds'] as String) ??
              (throw UsageException('--seconds is a number', ''));
    final omni = runner! as OmniCommandRunner;
    final engine = await omni.connect();
    try {
      final events = await engine.events();
      final done = Completer<void>();
      final sub = events.listen((e) {
        if (e['event'] != sessionEventName || e['session'] != session) return;
        omni.out.writeln(jsonEncode(e));
        final data = e['data'];
        if (e['kind'] == SessionKind.state &&
            data is Map &&
            data['state'] == 'closed' &&
            !done.isCompleted) {
          done.complete();
        }
      });
      final r = await engine.handle(SessionCommand.watch, {
        'session': session,
        if (a['frames'] != null) 'frames': int.tryParse(a['frames'] as String),
        if (a['pins'] != null) 'pins': (a['pins'] as String).split(','),
      });
      if (r['ok'] != true) {
        await sub.cancel();
        omni.out.writeln(_json.convert(r));
        return 1;
      }
      await (seconds == null
          ? done.future
          : done.future.timeout(Duration(seconds: seconds), onTimeout: () {}));
      await sub.cancel();
      return 0;
    } finally {
      await closeOneShot(engine);
    }
  }
}

/// `omni session`: live runs of a program on a simulator target, the same
/// sessions the app's workbench, lessons and samples run.
Command<int> sessionCommand() => _Group(
  'session',
  'Run a program live on a simulator target: open, run, pause, step, press '
      'a button, type on serial and watch its events, as the app does.',
  [
    _Verb(
      'open',
      'Open a session, paused: omni session open SOURCE, where SOURCE is a '
          'circuit file, a circuit id (c3) or a lesson id (uno-06).',
      SessionCommand.open,
      (a) async => {
        ...await sourceArgs(_words(a, 1, 'a SOURCE').single, a),
        if (a['frames'] != null) 'frames': int.tryParse(a['frames'] as String),
      },
      usageLine: 'SOURCE [--target sim.chip|sim.interp]',
      options: (p) {
        _sourceOptions(p);
        p.addOption('frames', help: 'Frames a second to send, 0 to 60.');
      },
    ),
    _Verb(
      'list',
      'List the open sessions, with what each runs and where it is.',
      SessionCommand.list,
      (_) async => {},
    ),
    _Run(),
    _Verb(
      'pause',
      'Pause a session.',
      SessionCommand.pause,
      (a) async => _session(a),
      usageLine: 'S',
    ),
    _Verb(
      'step',
      'Step a paused session: by 1 ms of simulated time, or by instructions '
          'on the chip model.',
      SessionCommand.step,
      (a) async => {
        ..._session(a),
        'by': a['by'],
        'count':
            int.tryParse(a['count'] as String) ??
            (throw UsageException('--count is a number', '')),
      },
      usageLine: 'S [--by ms|instruction] [--count 1]',
      options: (p) => p
        ..addOption(
          'by',
          defaultsTo: 'ms',
          allowed: ['ms', 'instruction', 'line'],
          help: 'What one step moves.',
        )
        ..addOption('count', defaultsTo: '1', help: 'How many steps.'),
    ),
    _Verb(
      'reset',
      'Power a session\'s circuit off and on, paused at the start.',
      SessionCommand.reset,
      (a) async => _session(a),
      usageLine: 'S',
    ),
    _Verb(
      'stop',
      'Stop a session\'s program. A reset brings it back.',
      SessionCommand.stop,
      (a) async => _session(a),
      usageLine: 'S',
    ),
    _Verb(
      'close',
      'Close a session.',
      SessionCommand.close,
      (a) async => _session(a),
      usageLine: 'S',
    ),
    _Verb(
      'press',
      'Press a button: omni session press S PART.',
      SessionCommand.input,
      (a) async {
        final [s, part] = _words(a, 2, 'S PART');
        return {'session': s, 'part': part, 'action': 'press'};
      },
      usageLine: 'S PART',
    ),
    _Verb(
      'release',
      'Let go of a button: omni session release S PART.',
      SessionCommand.input,
      (a) async {
        final [s, part] = _words(a, 2, 'S PART');
        return {'session': s, 'part': part, 'action': 'release'};
      },
      usageLine: 'S PART',
    ),
    _Verb(
      'set',
      'Turn a knob or set a sensor: omni session set S PART NAME VALUE, such '
          'as omni session set s1 pot position 0.5.',
      SessionCommand.input,
      (a) async {
        final [s, part, name, v] = _words(a, 4, 'S PART NAME VALUE');
        return {
          'session': s,
          'part': part,
          'action': 'set',
          'name': name,
          'value': value(v),
        };
      },
      usageLine: 'S PART NAME VALUE',
    ),
    _Verb(
      'prop',
      'Change a part\'s property while it runs, such as a resistor\'s value. '
          'A property with no live path powers the circuit off and on.',
      SessionCommand.prop,
      (a) async {
        final [s, part, name, v] = _words(a, 4, 'S PART NAME VALUE');
        return {'session': s, 'part': part, 'name': name, 'value': value(v)};
      },
      usageLine: 'S PART NAME VALUE',
    ),
    _Verb(
      'send',
      'Type a line on a session\'s serial monitor.',
      SessionCommand.serialWrite,
      (a) async {
        final [s, text] = _words(a, 2, 'S TEXT');
        return {'session': s, 'text': text, 'newline': a.flag('newline')};
      },
      usageLine: 'S TEXT',
      options: (p) => p.addFlag(
        'newline',
        defaultsTo: true,
        help: 'End the text with a newline.',
      ),
    ),
    _Verb(
      'fetch',
      'The simulated browser fetches a page from the board: a path such as '
          '/led?on=1 or a full address.',
      SessionCommand.net,
      (a) async {
        final [s, url] = _words(a, 2, 'S URL');
        return {
          'session': s,
          'action': 'fetch',
          'url': url,
          'method': a['method'],
        };
      },
      usageLine: 'S URL',
      options: (p) => p.addOption('method', defaultsTo: 'GET'),
    ),
    _Verb(
      'publish',
      'Another device publishes a message to the simulated MQTT broker.',
      SessionCommand.net,
      (a) async {
        final [s, topic, payload] = _words(a, 3, 'S TOPIC PAYLOAD');
        return {
          'session': s,
          'action': 'publish',
          'topic': topic,
          'payload': payload,
        };
      },
      usageLine: 'S TOPIC PAYLOAD',
    ),
    _Verb(
      'ble',
      'The simulated phone and the board over Bluetooth LE: connect, '
          'disconnect, or write CHARACTERISTIC VALUE (service/char).',
      SessionCommand.net,
      (a) async {
        if (a.rest.length < 2) {
          throw UsageException('needs S connect|disconnect|write', '');
        }
        final [s, action, ...rest] = a.rest;
        return switch (action) {
          'connect' ||
          'disconnect' when rest.isEmpty => {'session': s, 'action': action},
          'write' when rest.length == 2 => {
            'session': s,
            'action': 'write',
            'characteristic': rest[0],
            'value': rest[1],
          },
          _ => throw UsageException(
            'ble takes connect, disconnect or write CHARACTERISTIC VALUE',
            '',
          ),
        };
      },
      usageLine: 'S connect|disconnect|write [CHARACTERISTIC VALUE]',
    ),
    _Verb(
      'speed',
      'Set how fast a session runs, 0.25 to 10 times real time, or measure '
          'how fast it can go with --measure.',
      SessionCommand.speed,
      (a) async {
        if (a.rest.isEmpty || a.rest.length > 2) {
          throw UsageException('needs S [TIMES]', '');
        }
        final times = a.rest.length == 2 ? num.tryParse(a.rest[1]) : null;
        if (a.rest.length == 2 && times == null) {
          throw UsageException('TIMES is a number', '');
        }
        return {
          'session': a.rest[0],
          'value': ?times,
          if (a.flag('measure')) 'measure': true,
        };
      },
      usageLine: 'S [TIMES] [--measure]',
      options: (p) => p.addFlag(
        'measure',
        negatable: false,
        help: 'Run a copy flat out for a second and say how fast it went.',
      ),
    ),
    _Watch(),
    _Verb(
      'check',
      'Run a lesson\'s check on a session, or on a lesson by id, and print '
          'each line it expects and whether it held.',
      SessionCommand.runFor,
      (a) async {
        final word = _words(a, 1, 'S or a lesson id').single;
        final session = _isSession(word);
        return {
          if (session) 'session': word,
          'lesson': ?(session ? a['lesson'] : word),
          if (a['exercise'] != null)
            'exercise':
                int.tryParse(a['exercise'] as String) ??
                (throw UsageException('--exercise is a number', '')),
          'check': true,
        };
      },
      usageLine: 'S|LESSON [--lesson L] [--exercise N]',
      options: (p) => p
        ..addOption('lesson', help: 'The lesson whose check runs.')
        ..addOption('exercise', help: 'A lesson exercise, by number.'),
    ),
  ],
);
