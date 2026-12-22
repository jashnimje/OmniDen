import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import '../api/local_client.dart';
import 'api_verb.dart';
import 'omni_command_runner.dart';
import 'one_shot.dart';

typedef _Build = Future<Map<String, Object?>> Function(ArgResults a);

const _json = JsonEncoder.withIndent('  ');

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
      omni.out.writeln(_json.convert(result));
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

String _one(ArgResults a, String what) {
  if (a.rest.length != 1) throw UsageException('needs $what', '');
  return a.rest.single;
}

int? _int(String? text, String name) {
  if (text == null) return null;
  final n = int.tryParse(text.trim());
  if (n == null) throw UsageException('--$name takes a whole number', '');
  return n;
}

void _exerciseOption(ArgParser p) => p.addOption(
  'exercise',
  abbr: 'e',
  help: 'An exercise of the lesson, by number: its answer, or its check.',
);

/// `omni learn`: the lessons, their wiring, writing them to a board,
/// checking them in the simulator or on the board, and progress.
Command<int> learnCommand() => _Group(
  'learn',
  'Learn electronics: lessons with a simulator, wiring, checks and '
      'progress.',
  [
    _Verb(
      'list',
      'Every track and lesson, with what is done: omni learn list, or '
          'omni learn list --track uno.',
      'learn.list',
      (a) async => {'track': ?a.option('track')},
      usageLine: '[--track ID]',
      options: (p) => p.addOption('track', help: 'Only this track.'),
    ),
    _LearnShow(),
    _Verb(
      'wiring',
      'A lesson\'s wiring, one connection per line, and any wiring danger: '
          'omni learn wiring uno-06.',
      'learn.wiring',
      (a) async => {
        'id': _one(a, 'a lesson, such as uno-06'),
        'exercise': ?_int(a.option('exercise'), 'exercise'),
      },
      usageLine: 'LESSON [--exercise N]',
      options: _exerciseOption,
    ),
    _Verb(
      'flash',
      'Write a lesson\'s program to the board on PORT, with the engine\'s '
          'flasher: omni learn flash uno-06 --port /dev/cu.usbmodem1101.',
      'learn.flash',
      (a) async {
        final port = a.option('port');
        if (port == null) throw UsageException('needs --port', '');
        return {
          'id': _one(a, 'a lesson, such as uno-06'),
          'port': port,
          'exercise': ?_int(a.option('exercise'), 'exercise'),
        };
      },
      usageLine: 'LESSON --port PORT [--exercise N]',
      options: (p) {
        p.addOption('port', help: 'The board\'s USB serial port.');
        _exerciseOption(p);
      },
    ),
    _LearnVerify(),
    _Verb(
      'done',
      'Mark a lesson done, with your quiz answers by choice number from 0: '
          'omni learn done uno-06 --quiz 1,1,0.',
      'learn.done',
      (a) async {
        final quiz = a.option('quiz');
        return {
          'id': _one(a, 'a lesson, such as uno-06'),
          if (quiz != null)
            'quiz': [
              for (final q in quiz.split(','))
                int.tryParse(q.trim()) ??
                    (throw UsageException(
                      '--quiz is choice numbers, such as 1,0,2',
                      '',
                    )),
            ],
        };
      },
      usageLine: 'LESSON [--quiz A,B,C]',
      options: (p) =>
          p.addOption('quiz', help: 'Your answer to each question.'),
    ),
    _Verb(
      'kit',
      'The parts you have, which each lesson marks as had or missing: omni '
          'learn kit --have led,button, or omni learn kit to see them.',
      'learn.kit',
      (a) async {
        List<String>? kinds(String name) => switch (a.option(name)) {
          null => null,
          final t => [
            for (final k in t.split(','))
              if (k.trim().isNotEmpty) k.trim(),
          ],
        };
        return {'have': ?kinds('have'), 'missing': ?kinds('missing')};
      },
      usageLine: '[--have KIND,KIND] [--missing KIND,KIND]',
      options: (p) => p
        ..addOption('have', help: 'Part kinds you have, such as led,button.')
        ..addOption('missing', help: 'Part kinds you no longer have.'),
    ),
    _Verb(
      'sketch',
      'Keep your own copy of a lesson\'s code, or an exercise\'s, for when '
          'you come back: omni learn sketch uno-06 --file mine.ino, or '
          '--clear to put the lesson\'s back.',
      'learn.sketch',
      (a) async {
        final file = a.option('file');
        final clear = a.flag('clear');
        if ((file == null) == !clear) {
          throw UsageException('give --file FILE or --clear', '');
        }
        String? source;
        if (file != null) {
          final f = File(file);
          if (!f.existsSync()) throw UsageException('no file $file', '');
          source = f.readAsStringSync();
        }
        return {
          'id': _one(a, 'a lesson, such as uno-06'),
          'exercise': ?_int(a.option('exercise'), 'exercise'),
          'source': ?source,
        };
      },
      usageLine: 'LESSON (--file FILE | --clear) [--exercise N]',
      options: (p) {
        p
          ..addOption('file', help: 'The .ino file with your code.')
          ..addFlag(
            'clear',
            negatable: false,
            help: 'Forget your copy and use the lesson\'s code again.',
          );
        _exerciseOption(p);
      },
    ),
    _Verb(
      'next',
      'The first lesson not done yet.',
      'learn.next',
      (a) async => {'track': ?a.option('track')},
      usageLine: '[--track ID]',
      options: (p) => p.addOption('track', help: 'Only this track.'),
    ),
    _Verb(
      'export',
      'Write a lesson\'s sketch as a new numbered folder in DIR, never over '
          'one that is there: omni learn export uno-05 --to ~/arduino.',
      'learn.export',
      (a) async {
        final to = a.option('to');
        if (to == null) throw UsageException('needs --to DIR', '');
        return {
          'id': _one(a, 'a lesson, such as uno-05'),
          'to': Directory(to).absolute.path,
          'exercise': ?_int(a.option('exercise'), 'exercise'),
        };
      },
      usageLine: 'LESSON --to DIR [--exercise N]',
      options: (p) {
        p.addOption('to', help: 'The folder to write the sketch folder in.');
        _exerciseOption(p);
      },
    ),
    _Verb(
      'import',
      'Mark done the lessons whose numbered sketch folders are already in '
          'DIR, such as 05_serial_led: omni learn import ~/arduino.',
      'learn.import',
      (a) async => {
        'from': Directory(_one(a, 'a folder of sketches')).absolute.path,
        if (a.flag('dry-run')) 'dryRun': true,
      },
      usageLine: 'DIR [--dry-run]',
      options: (p) => p.addFlag(
        'dry-run',
        negatable: false,
        help: 'Say what would be marked, and mark nothing.',
      ),
    ),
    _Verb(
      'doctor',
      'Whether lessons work here: the lessons, the compiler for edited '
          'code, serial ports and progress.',
      'learn.doctor',
      (_) async => const {},
    ),
    _Verb(
      'scene',
      'The drawn scenes: every kind with its parameters (omni learn scene), '
          'the scenes a lesson places (omni learn scene --lesson uno-06), or '
          'what one shows: omni learn scene divider r1=10k r2=4k7.',
      'learn.scene',
      (a) async {
        final lesson = a.option('lesson');
        if (lesson != null) return {'id': lesson};
        if (a.rest.isEmpty) return const {};
        final values = <String, Object?>{};
        for (final kv in a.rest.skip(1)) {
          final eq = kv.indexOf('=');
          if (eq <= 0) throw UsageException('write values as name=value', '');
          values[kv.substring(0, eq)] = kv.substring(eq + 1);
        }
        return {
          'kind': a.rest.first,
          'args': values,
          'board': ?a.option('board'),
        };
      },
      usageLine: '[KIND [NAME=VALUE ...] [--board ID] | --lesson LESSON]',
      options: (p) => p
        ..addOption('lesson', help: 'The scenes this lesson places.')
        ..addOption('board', help: 'The board to draw for: uno, esp32, ...'),
    ),
    _Verb(
      'trace',
      'The level changes on board pins while a lesson runs the way its '
          'check does, from the simulator\'s pin history: omni learn trace '
          'uno-02 --pins D9 --to 3000.',
      'learn.trace',
      (a) async {
        final pins = a.option('pins');
        final ble = a.flag('ble'), frames = a.flag('frames');
        if (pins == null && !ble && !frames) {
          throw UsageException('needs --pins', '');
        }
        return {
          'id': _one(a, 'a lesson, such as uno-02'),
          'pins': [
            for (final p in (pins ?? '').split(','))
              if (p.trim().isNotEmpty) p.trim(),
          ],
          'exercise': ?_int(a.option('exercise'), 'exercise'),
          'from_ms': ?_int(a.option('from'), 'from'),
          'to_ms': ?_int(a.option('to'), 'to'),
          'from_us': ?_int(a.option('from-us'), 'from-us'),
          'to_us': ?_int(a.option('to-us'), 'to-us'),
          'spi': ?_int(a.option('spi'), 'spi'),
          if (frames) 'frames': true,
          if (ble) 'ble': true,
        };
      },
      usageLine:
          'LESSON --pins D9[,D10] [--from MS] [--to MS] [--from-us US '
          '--to-us US] [--spi N] [--frames] [--ble] [--exercise N]',
      options: (p) {
        _exerciseOption(p);
        p
          ..addOption('pins', help: 'Board pins, with commas between.')
          ..addOption('from', help: 'Start of the window, in ms.')
          ..addOption('to', help: 'End of the window, in ms. Default 2000.')
          ..addOption(
            'from-us',
            help: 'Start of a window under a millisecond, in us.',
          )
          ..addOption('to-us', help: 'End of that window, in us.')
          ..addOption(
            'spi',
            help:
                'Zoom on this byte the SPI hardware sends from --from on, '
                '1 for the first.',
          )
          ..addFlag(
            'frames',
            negatable: false,
            help: 'Also list the frames of LED colours sent.',
          )
          ..addFlag(
            'ble',
            negatable: false,
            help: 'Also give the board\'s Bluetooth LE name and GATT table.',
          );
      },
    ),
  ],
);

/// `omni learn show LESSON [--answers] [--markdown]`: a whole lesson, as
/// JSON, or as markdown to read.
class _LearnShow extends Command<int> with SendsApiCommand {
  _LearnShow() {
    argParser
      ..addFlag(
        'answers',
        negatable: false,
        help: 'Also show the exercise and quiz answers.',
      )
      ..addFlag(
        'markdown',
        negatable: false,
        help: 'Print the lesson as markdown to read, not JSON.',
      );
  }

  @override
  String get name => 'show';

  @override
  String get description =>
      'A whole lesson: its sections, circuit, sketch, exercises and quiz. '
      'omni learn show uno-06 --markdown';

  @override
  String get invocation => 'omni learn show LESSON [--answers] [--markdown]';

  @override
  String get apiCommand => 'learn.show';

  @override
  Future<int> run() async {
    final omni = runner! as OmniCommandRunner;
    final a = argResults!;
    final id = _one(a, 'a lesson, such as uno-06');
    final engine = await omni.connect();
    try {
      final r = await engine.handle('learn.show', {
        'id': id,
        if (a.flag('answers')) 'answers': true,
      });
      if (r['ok'] != true || !a.flag('markdown')) {
        omni.out.writeln(_json.convert(r));
        return r['ok'] == true ? 0 : 1;
      }
      omni.out.write(lessonMarkdown(r));
      return 0;
    } finally {
      await closeOneShot(engine);
    }
  }
}

/// A `learn.show` reply as markdown to read on a terminal.
String lessonMarkdown(Map<String, Object?> reply) {
  final l = reply['lesson']! as Map;
  final out = StringBuffer()
    ..writeln('# ${l['title']}')
    ..writeln()
    ..writeln('${l['id']}, ${l['board']}. ${l['goal']}')
    ..writeln();
  if (l['safety'] case final String safety) {
    out
      ..writeln('**Safety:** $safety')
      ..writeln();
  }
  final parts = l['parts'] as List? ?? const [];
  if (parts.isNotEmpty) {
    out.writeln('Parts:');
    for (final p in parts.cast<Map>()) {
      out.writeln('- ${p['count']} x ${p['name']}');
    }
    out.writeln();
  }
  for (final s in (l['sections'] as List).cast<Map>()) {
    out
      ..writeln('## ${s['title']}')
      ..writeln()
      ..writeln(s['markdown'])
      ..writeln();
    if (s['title'] == 'Code') {
      out
        ..writeln('```cpp')
        ..write(l['sketch'])
        ..writeln('```')
        ..writeln();
    }
    if (s['title'] == 'Try it') {
      for (final e in (l['exercises'] as List).cast<Map>()) {
        out
          ..writeln('${e['number']}. **${e['title']}:** ${e['task']}')
          ..writeln('   Hint: ${e['hint']}');
      }
      out.writeln();
    }
    if (s['title'] == 'Done') {
      for (final (i, q) in (l['quiz'] as List).cast<Map>().indexed) {
        out.writeln('${i + 1}. ${q['question']}');
        for (final (j, c) in (q['choices'] as List).indexed) {
          out.writeln('   $j. $c');
        }
      }
    }
  }
  return out.toString();
}

/// `omni learn verify LESSON [--exercise N] [--board [--port PORT]]`: runs
/// the check in the simulator, or on the real board. On the board it prints
/// what to do first, reads the serial port for a serial or plot check, and
/// asks for the meter reading or whether you saw it when the check needs
/// you.
class _LearnVerify extends Command<int> implements ApiVerb {
  _LearnVerify() {
    _exerciseOption(argParser);
    argParser
      ..addFlag(
        'board',
        negatable: false,
        help: 'Check it on the real board instead of the simulator.',
      )
      ..addOption(
        'port',
        help:
            'The board\'s serial port, for a check that reads what it prints. '
            'The only one plugged in when left out.',
      )
      ..addOption('baud', help: 'The serial speed. The lesson\'s by default.')
      ..addOption(
        'seconds',
        help: 'How long to read the board. The check\'s run time by default.',
      )
      ..addOption('reading', help: 'Your meter reading, for a meter check.')
      ..addFlag(
        'seen',
        defaultsTo: null,
        help:
            'You saw what the check describes (--no-seen: you did not). '
            'Asked when left out.',
      )
      ..addOption(
        'hex',
        help:
            'Run your own compiled program (an Intel HEX file) in the '
            'simulator instead of the lesson\'s.',
      )
      ..addOption(
        'sketch',
        help:
            'Run your own sketch (an .ino file) on the offline interpreter '
            'in the simulator, with no compiler.',
      );
  }

  @override
  String get name => 'verify';

  @override
  String get description =>
      'Run a lesson\'s check in the simulator, or on the real board with '
      '--board: omni learn verify uno-06, omni learn verify uno-06 --board.';

  @override
  String get invocation =>
      'omni learn verify LESSON [--exercise N] [--board [--port PORT] '
      '[--reading R] [--seen]] [--hex FILE | --sketch FILE]';

  @override
  Iterable<String> get apiCommands => const [
    'learn.verify',
    'learn.show',
    'serial.ports',
  ];

  @override
  Future<int> run() async {
    final omni = runner! as OmniCommandRunner;
    final a = argResults!;
    final id = _one(a, 'a lesson, such as uno-06');
    final exercise = _int(a.option('exercise'), 'exercise');
    final hexPath = a.option('hex');
    final sketchPath = a.option('sketch');
    final onBoard = a.flag('board');
    if ((hexPath != null || sketchPath != null) && onBoard) {
      throw UsageException(
        '--hex and --sketch run in the simulator, not with --board',
        usage,
      );
    }
    if (hexPath != null && sketchPath != null) {
      throw UsageException('give --hex or --sketch, not both', usage);
    }
    final reading = a.option('reading');
    final readingValue = reading == null ? null : num.tryParse(reading);
    if (reading != null && readingValue == null) {
      throw UsageException('--reading is a number, such as 3.31', usage);
    }
    final engine = await omni.connect();
    try {
      final args = <String, Object?>{'id': id, 'exercise': ?exercise};
      if (hexPath != null) {
        final file = File(hexPath);
        if (!file.existsSync()) {
          throw UsageException('no file $hexPath', usage);
        }
        args['hex'] = file.readAsStringSync();
      }
      if (sketchPath != null) {
        final file = File(sketchPath);
        if (!file.existsSync()) {
          throw UsageException('no file $sketchPath', usage);
        }
        args['source'] = file.readAsStringSync();
      }
      if (onBoard) {
        final ok = await _board(omni, engine, a, args, readingValue);
        if (!ok) return 1;
      }
      final r = await engine.handle('learn.verify', args);
      omni.out.writeln(_json.convert(r));
      final result = r['result'];
      return r['ok'] == true && result is Map && result['passed'] == true
          ? 0
          : 1;
    } finally {
      await closeOneShot(engine);
    }
  }

  /// Fills [args] for a check on the real board: the port, and what only
  /// the learner can say. Returns false when it cannot go on.
  Future<bool> _board(
    OmniCommandRunner omni,
    EngineConnection engine,
    ArgResults a,
    Map<String, Object?> args,
    num? reading,
  ) async {
    final shown = await engine.handle('learn.show', {'id': args['id']});
    if (shown['ok'] != true) {
      omni.out.writeln(_json.convert(shown));
      return false;
    }
    final lesson = shown['lesson']! as Map;
    final n = args['exercise'];
    final check =
        (n == null
                ? lesson['checkDetail']
                : (lesson['exercises'] as List).cast<Map>().firstWhere(
                    (e) => e['number'] == n,
                    orElse: () => const {},
                  )['check'])
            as Map?;
    if (check == null) {
      omni.out.writeln('${args['id']} has no exercise $n');
      return false;
    }
    final kind = check['kind'];
    final lines = _Lines(omni.input);
    if (check['prompt'] case final String prompt) omni.out.writeln(prompt);
    for (final s in (check['steps'] as List? ?? const []).cast<Map>()) {
      if (s['action'] == 'send') continue;
      omni.out.writeln(
        'At about ${(s['at_ms'] as int) / 1000} s: ${_stepWords(s)}.',
      );
    }
    if (kind == 'serial' || kind == 'plot') {
      var port = a.option('port');
      if (port == null) {
        final ports = await engine.handle('serial.ports', const {});
        final usb = [
          for (final p in (ports['ports'] as List? ?? const []).cast<Map>())
            if (p['kind'] == 'usb') '${p['path']}',
        ];
        if (usb.length != 1) {
          omni.out.writeln(
            usb.isEmpty
                ? 'No board is plugged in. Plug it in, or give --port.'
                : 'More than one port: give --port, one of ${usb.join(', ')}.',
          );
          return false;
        }
        port = usb.single;
      }
      omni.out.writeln('Reading $port...');
      args['port'] = port;
      if (_int(a.option('baud'), 'baud') case final baud?) args['baud'] = baud;
      if (a.option('seconds') case final text?) {
        args['seconds'] =
            num.tryParse(text) ??
            (throw UsageException('--seconds takes a number', ''));
      }
    } else if (kind == 'meter') {
      var value = reading;
      while (value == null) {
        omni.out.write('Your reading: ');
        final line = await lines.next();
        if (line == null) return false;
        value = num.tryParse(line.trim());
      }
      args['reading'] = value;
    } else {
      var seen = a['seen'] as bool?;
      while (seen == null) {
        omni.out.write('Did you see it? (y/n) ');
        final line = await lines.next();
        if (line == null) return false;
        seen = switch (line.trim().toLowerCase()) {
          'y' || 'yes' => true,
          'n' || 'no' => false,
          _ => null,
        };
      }
      args['seen'] = seen;
    }
    await lines.cancel();
    return true;
  }

  static String _stepWords(Map s) => switch (s['action']) {
    'press' => 'press ${s['part']}',
    'release' => 'let go of ${s['part']}',
    'set' => 'set ${s['part']} ${s['control']} to ${s['value']}',
    _ => 'press the reset button',
  };
}

/// Lines typed on stdin, one at a time.
class _Lines {
  _Lines(Stream<List<int>> input) : _input = input;

  final Stream<List<int>> _input;
  StreamSubscription<String>? _sub;
  final _waiting = <Completer<String?>>[];
  final _ready = <String>[];
  var _done = false;

  Future<String?> next() {
    _sub ??= const LineSplitter()
        .bind(utf8.decoder.bind(_input))
        .listen(
          (line) => _waiting.isNotEmpty
              ? _waiting.removeAt(0).complete(line)
              : _ready.add(line),
          onDone: () {
            _done = true;
            for (final w in _waiting) {
              w.complete(null);
            }
            _waiting.clear();
          },
        );
    if (_ready.isNotEmpty) return Future.value(_ready.removeAt(0));
    if (_done) return Future.value(null);
    final c = Completer<String?>();
    _waiting.add(c);
    return c.future;
  }

  Future<void> cancel() async => _sub?.cancel();
}
