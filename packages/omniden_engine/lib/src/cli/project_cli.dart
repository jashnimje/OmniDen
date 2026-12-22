import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import 'api_verb.dart';
import 'omni_command_runner.dart';
import 'one_shot.dart';
import '../projects/photos.dart' show isHeifPhoto;

typedef _Build = Future<Map<String, Object?>> Function(ArgResults a);

/// What a verb prints of a reply that was ok, when not the reply itself.
typedef _Present = String? Function(Map<String, Object?> reply, ArgResults a);

const _json = JsonEncoder.withIndent('  ');

class _Verb extends Command<int> with SendsApiCommand {
  _Verb(
    this.name,
    this.description,
    this.apiCommand,
    this._build, {
    this.usageLine = '',
    this.present,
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
  final _Present? present;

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
      final shown = result['ok'] == true
          ? present?.call(result, argResults!)
          : null;
      omni.out.writeln(shown ?? _json.convert(result));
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

/// The words after the verb: exactly [what].
List<String> _args(ArgResults a, List<String> what) {
  if (a.rest.length != what.length) {
    throw UsageException('needs ${what.join(' and ')}', '');
  }
  return a.rest;
}

String _one(ArgResults a, String what) => _args(a, [what]).single;

int? _int(String? text, String name) {
  if (text == null) return null;
  final n = int.tryParse(text.trim());
  if (n == null) throw UsageException('--$name takes a whole number', '');
  return n;
}

num? _num(String? text, String name) {
  if (text == null) return null;
  final n = num.tryParse(text.trim());
  if (n == null) throw UsageException('--$name takes a number', '');
  return n;
}

List<String>? _list(String? text) => text == null
    ? null
    : [
        for (final t in text.split(','))
          if (t.trim().isNotEmpty) t.trim(),
      ];

/// Stops a HEIC or HEIF photo before it is sent, with how to convert it:
/// the engine reads JPEG, PNG, WebP and GIF, and the app converts a
/// phone's HEIC itself.
void _notHeif(String path) {
  final f = File(path);
  if (!f.existsSync()) throw UsageException('no file $path', '');
  final raf = f.openSync();
  final head = raf.readSync(12);
  raf.closeSync();
  if (isHeifPhoto(head)) {
    throw UsageException(
      '$path is a HEIC or HEIF photo, and Omni Den reads JPEG, PNG, WebP '
          'and GIF. Convert it first, then add the JPEG (on a Mac: sips -s '
          'format jpeg photo.heic --out photo.jpg). The app converts a '
          "phone's HEIC photos as they are added.",
      '',
    );
  }
}

String _read(String path) {
  final f = File(path);
  if (!f.existsSync()) throw UsageException('no file $path', '');
  return f.readAsStringSync();
}

/// A check given as a JSON file or inline JSON.
Map<String, Object?> _check(String text) {
  final raw = File(text).existsSync() ? File(text).readAsStringSync() : text;
  try {
    final v = jsonDecode(raw);
    if (v is Map) return v.cast<String, Object?>();
  } on FormatException {
    // Said below.
  }
  throw UsageException(
    '--check is a JSON file or JSON, in the lesson check format: '
        '{"kind": "serial", "lines": ["ready"]}',
    '',
  );
}

void _partOptions(ArgParser p) => p
  ..addOption('name', help: 'A part of your own, by its name.')
  ..addOption('price', help: 'The price of one.')
  ..addOption('supplier', help: 'Where it comes from.')
  ..addOption('part-number', help: 'The supplier\'s part number.')
  ..addOption('note', help: 'A note.');

Map<String, Object?> _partArgs(ArgResults a, String? kind) => {
  'kind': ?kind,
  'name': ?a.option('name'),
  'price': ?_num(a.option('price'), 'price'),
  'supplier': ?a.option('supplier'),
  'supplierPart': ?a.option('part-number'),
  'note': ?a.option('note'),
};

/// `omni project`: the maker's projects, each one circuit with its goal,
/// requirements and tests, parts, code versions, tasks, build log and the
/// device it becomes in the home.
Command<int> projectCommand() => _Group(
  'project',
  'Projects: a circuit with its goal, requirements and tests, parts, code '
      'versions, tasks, build log and photos.',
  [
    _Verb(
      'list',
      'Every project, the one touched last first, with its stage and next '
          'step.',
      'project.list',
      (_) async => const {},
    ),
    _Verb(
      'show',
      'One project in full: omni project show p1.',
      'project.show',
      (a) async => {'id': _one(a, 'a project, such as p1')},
      usageLine: 'PROJECT',
    ),
    _Verb(
      'new',
      'Start a project: blank on a board, from a lesson (--lesson uno-10), '
          'from a workbench circuit (--circuit c3), from a circuit file or '
          'diagram.json (--file), or from a sample (--sample ID --file '
          'circuit.json --sketch sketch.ino).',
      'project.new',
      (a) async {
        final file = a.option('file');
        final sketch = a.option('sketch');
        return {
          'name': ?a.option('name'),
          'goal': ?a.option('goal'),
          'board': ?a.option('board'),
          'lesson': ?a.option('lesson'),
          'circuit': ?a.option('circuit'),
          'sample': ?a.option('sample'),
          if (file != null) 'text': _read(file),
          if (sketch != null) 'sketch': _read(sketch),
        };
      },
      usageLine:
          '[--name NAME] [--goal TEXT] [--board ID | --lesson L | --circuit C '
          '| --file FILE [--sample ID --sketch FILE]]',
      options: (p) => p
        ..addOption('name', help: 'What to call it.')
        ..addOption('goal', help: 'What it is for, in one sentence.')
        ..addOption('board', help: 'The board of a blank project.')
        ..addOption('lesson', help: 'Start from this lesson.')
        ..addOption('circuit', help: 'Move this workbench circuit into it.')
        ..addOption('file', help: 'A circuit file or diagram.json.')
        ..addOption('sample', help: 'The sample the file is from.')
        ..addOption('sketch', help: 'The sample\'s .ino file.'),
    ),
    _Verb(
      'set',
      'Change a project\'s name, goal, boards, targets or licence: omni '
          'project set p1 --goal "Light the porch when someone comes".',
      'project.update',
      (a) async {
        final licence = a.option('licence');
        return {
          'id': _one(a, 'a project'),
          'name': ?a.option('name'),
          'goal': ?a.option('goal'),
          'boards': ?_list(a.option('boards')),
          'targets': ?_list(a.option('targets')),
          if (licence != null) 'licence': licence == 'none' ? null : licence,
        };
      },
      usageLine:
          'PROJECT [--name N] [--goal T] [--boards B,B] [--targets T,T] '
          '[--licence L]',
      options: (p) => p
        ..addOption('name', help: 'A new name.')
        ..addOption('goal', help: 'What it is for.')
        ..addOption('boards', help: 'The boards, such as uno.')
        ..addOption(
          'targets',
          help: 'Where the code runs: sim.chip, sim.interp or board:PORT.',
        )
        ..addOption(
          'licence',
          help: 'open_hardware, share_alike, public_domain, or none.',
        ),
    ),
    _Verb(
      'remove',
      'Remove a project with its code versions, log and photos. Its '
          'circuit goes back to the workbench\'s list.',
      'project.remove',
      (a) async => {'id': _one(a, 'a project')},
      usageLine: 'PROJECT',
    ),
    _Verb(
      'trust',
      'Let a project from a file or an agent run its checks and go on a '
          'board.',
      'project.trust',
      (a) async => {'id': _one(a, 'a project')},
      usageLine: 'PROJECT',
    ),
    _Group('require', 'What a project must do, each with its check.', [
      _Verb(
        'add',
        'Add a requirement, with a check in the lesson check format: omni '
            'project require add p1 "It says ready" --check '
            '\'{"kind":"serial","lines":["ready"]}\'.',
        'project.require.add',
        (a) async {
          final [id, text] = _args(a, ['a project', 'the requirement']);
          final check = a.option('check');
          return {
            'id': id,
            'text': text,
            if (check != null) 'check': _check(check),
          };
        },
        usageLine: 'PROJECT TEXT [--check JSON|FILE]',
        options: (p) =>
            p.addOption('check', help: 'The check, as JSON or a JSON file.'),
      ),
      _Verb(
        'set',
        'Change a requirement\'s words or its check, or clear the check.',
        'project.require.set',
        (a) async {
          final [id, req] = _args(a, [
            'a project',
            'a requirement, such as r1',
          ]);
          final check = a.option('check');
          return {
            'id': id,
            'req': req,
            'text': ?a.option('text'),
            if (check != null) 'check': _check(check),
            if (a.flag('clear-check')) 'check': null,
          };
        },
        usageLine: 'PROJECT REQ [--text T] [--check JSON|FILE | --clear-check]',
        options: (p) => p
          ..addOption('text', help: 'New words.')
          ..addOption('check', help: 'A new check, as JSON or a JSON file.')
          ..addFlag(
            'clear-check',
            negatable: false,
            help: 'Leave it not checked.',
          ),
      ),
      _Verb(
        'remove',
        'Remove a requirement and its results.',
        'project.require.remove',
        (a) async {
          final [id, req] = _args(a, ['a project', 'a requirement']);
          return {'id': id, 'req': req};
        },
        usageLine: 'PROJECT REQ',
      ),
    ]),
    _Verb(
      'test',
      'Run the checks in the simulator, on the latest code version or '
          '--version N, or on the real board with --port, --reading or '
          '--seen.',
      'project.test',
      (a) async {
        final seen = a.option('seen');
        return {
          'id': _one(a, 'a project'),
          'req': ?a.option('req'),
          'version': ?_int(a.option('version'), 'version'),
          'port': ?a.option('port'),
          'baud': ?_int(a.option('baud'), 'baud'),
          'seconds': ?_num(a.option('seconds'), 'seconds'),
          'reading': ?_num(a.option('reading'), 'reading'),
          if (seen != null) 'seen': seen == 'yes',
        };
      },
      usageLine:
          'PROJECT [--req R] [--version N] [--port P | --reading X | --seen '
          'yes|no]',
      options: (p) => p
        ..addOption('req', help: 'Only this requirement.')
        ..addOption('version', help: 'The code version to run.')
        ..addOption('port', help: 'The real board\'s USB serial port.')
        ..addOption('baud', help: 'Its serial speed.')
        ..addOption('seconds', help: 'How long to listen to it.')
        ..addOption('reading', help: 'What the meter read.')
        ..addOption(
          'seen',
          allowed: ['yes', 'no'],
          help: 'Whether you saw it.',
        ),
    ),
    _Group('part', 'The parts a project lists by hand.', [
      _Verb(
        'set',
        'List a part on a project, or set its count, price or supplier: omni '
            'project part set p1 led --count 3 --price 0.1.',
        'project.part.set',
        (a) async {
          if (a.rest.isEmpty || a.rest.length > 2) {
            throw UsageException(
              'needs a project and a part kind or --name',
              '',
            );
          }
          return {
            'id': a.rest.first,
            ..._partArgs(a, a.rest.length == 2 ? a.rest[1] : null),
            'count': ?_int(a.option('count'), 'count'),
          };
        },
        usageLine: 'PROJECT (KIND | --name NAME) [--count N] [--price X] ...',
        options: (p) {
          p.addOption('count', help: 'How many it needs.');
          _partOptions(p);
        },
      ),
      _Verb(
        'remove',
        'Take a part listed by hand off a project.',
        'project.part.remove',
        (a) async {
          final [id, kind] = _args(a, ['a project', 'a part kind']);
          return {'id': id, 'kind': kind};
        },
        usageLine: 'PROJECT KIND',
      ),
    ]),
    _Verb(
      'parts',
      'Every part a project uses, marked Have or Need from My parts, with '
          'the cost.',
      'project.parts',
      (a) async => {'id': _one(a, 'a project')},
      usageLine: 'PROJECT',
    ),
    _Verb(
      'order',
      'What is still needed, by supplier. --csv prints the order list as CSV '
          'for a cart.',
      'project.order',
      (a) async => {
        'id': _one(a, 'a project'),
        'supplier': ?a.option('supplier'),
      },
      present: (r, a) => a.flag('csv') ? '${r['csv']}'.trimRight() : null,
      usageLine: 'PROJECT [--supplier S] [--csv]',
      options: (p) => p
        ..addOption('supplier', help: 'Only this supplier.')
        ..addFlag('csv', negatable: false, help: 'Print the CSV only.'),
    ),
    _Verb(
      'bought',
      'Mark what a project still needs as bought, onto My parts.',
      'project.bought',
      (a) async => {
        'id': _one(a, 'a project'),
        'kinds': ?_list(a.option('kinds')),
      },
      usageLine: 'PROJECT [--kinds K,K]',
      options: (p) => p.addOption('kinds', help: 'Only these part kinds.'),
    ),
    _Group('code', 'A project\'s numbered code versions.', [
      _Verb(
        'list',
        'Every code version, and the source of one (the latest by default).',
        'project.code',
        (a) async => {
          'id': _one(a, 'a project'),
          'version': ?_int(a.option('version'), 'version'),
        },
        present: (r, a) => a.flag('source')
            ? '${(r['version'] as Map?)?['source'] ?? ''}'
            : null,
        usageLine: 'PROJECT [--version N] [--source]',
        options: (p) => p
          ..addOption('version', help: 'The version to show.')
          ..addFlag('source', negatable: false, help: 'Print its code only.'),
      ),
      _Verb(
        'save',
        'Save the next code version, from a file or from the bench. No '
            'version is ever written over.',
        'project.code.save',
        (a) async {
          final file = a.option('file');
          return {
            'id': _one(a, 'a project'),
            if (file != null) 'source': _read(file),
            'label': ?a.option('label'),
            'note': ?a.option('note'),
          };
        },
        usageLine: 'PROJECT [--file FILE] [--label L] [--note N]',
        options: (p) => p
          ..addOption(
            'file',
            help: 'The .ino file. The bench\'s code if left out.',
          )
          ..addOption('label', help: 'A short name.')
          ..addOption('note', help: 'What changed.'),
      ),
      _Verb(
        'use',
        'Put a code version on the project\'s circuit, so the bench runs it.',
        'project.code.use',
        (a) async {
          final [id, n] = _args(a, ['a project', 'a version number']);
          return {'id': id, 'version': _int(n, 'version')};
        },
        usageLine: 'PROJECT N',
      ),
    ]),
    _Verb(
      'flash',
      'Write a code version to the board on PORT and mark it as the one on '
          'the board.',
      'project.flash',
      (a) async {
        final port = a.option('port');
        if (port == null) throw UsageException('needs --port', '');
        final hex = a.option('hex');
        return {
          'id': _one(a, 'a project'),
          'port': port,
          'version': ?_int(a.option('version'), 'version'),
          if (hex != null) 'hex': _read(hex),
        };
      },
      usageLine: 'PROJECT --port PORT [--version N] [--hex FILE]',
      options: (p) => p
        ..addOption('port', help: 'The board\'s USB serial port.')
        ..addOption('version', help: 'The code version, the latest by default.')
        ..addOption('hex', help: 'The compiled program, as Intel HEX.'),
    ),
    _Group('task', 'A project\'s checklist.', [
      _Verb(
        'add',
        'Add a task of your own at a stage: plan, breadboard, code, '
            'simulate, board, final or done.',
        'project.task.add',
        (a) async {
          final [id, text] = _args(a, ['a project', 'the task']);
          return {'id': id, 'text': text, 'stage': ?a.option('stage')};
        },
        usageLine: 'PROJECT TEXT [--stage S]',
        options: (p) => p.addOption('stage', help: 'The stage it belongs to.'),
      ),
      _Verb(
        'done',
        'Tick a task, or untick it with --undo.',
        'project.task.set',
        (a) async {
          final [id, task] = _args(a, ['a project', 'a task, such as t3']);
          return {'id': id, 'task': task, 'done': !a.flag('undo')};
        },
        usageLine: 'PROJECT TASK [--undo]',
        options: (p) => p.addFlag('undo', negatable: false, help: 'Untick it.'),
      ),
      _Verb(
        'set',
        'Change a task\'s words or stage.',
        'project.task.set',
        (a) async {
          final [id, task] = _args(a, ['a project', 'a task']);
          return {
            'id': id,
            'task': task,
            'text': ?a.option('text'),
            'stage': ?a.option('stage'),
          };
        },
        usageLine: 'PROJECT TASK [--text T] [--stage S]',
        options: (p) => p
          ..addOption('text', help: 'New words.')
          ..addOption('stage', help: 'Another stage.'),
      ),
      _Verb(
        'remove',
        'Remove a task from the checklist.',
        'project.task.remove',
        (a) async {
          final [id, task] = _args(a, ['a project', 'a task']);
          return {'id': id, 'task': task};
        },
        usageLine: 'PROJECT TASK',
      ),
    ]),
    _Group('log', 'A project\'s build log.', [
      _Verb('add', 'Add a dated note to the build log.', 'project.log.add', (
        a,
      ) async {
        final [id, text] = _args(a, ['a project', 'the note']);
        return {'id': id, 'text': text};
      }, usageLine: 'PROJECT TEXT'),
      _Verb('set', 'Change a log entry\'s words.', 'project.log.set', (
        a,
      ) async {
        final [id, entry, text] = _args(a, [
          'a project',
          'an entry, such as l2',
          'the words',
        ]);
        return {'id': id, 'entry': entry, 'text': text};
      }, usageLine: 'PROJECT ENTRY TEXT'),
      _Verb(
        'remove',
        'Remove a log entry and its photos.',
        'project.log.remove',
        (a) async {
          final [id, entry] = _args(a, ['a project', 'an entry']);
          return {'id': id, 'entry': entry};
        },
        usageLine: 'PROJECT ENTRY',
      ),
    ]),
    _Group('photo', 'The photos of a project\'s build log.', [
      _Verb(
        'add',
        'Add a photo to a log entry. It stays on this computer and in the '
            'home\'s backup.',
        'project.photo.add',
        (a) async {
          final [id, entry, file] = _args(a, [
            'a project',
            'an entry',
            'a photo file',
          ]);
          _notHeif(file);
          return {
            'id': id,
            'entry': entry,
            'path': File(file).absolute.path,
            'caption': ?a.option('caption'),
          };
        },
        usageLine: 'PROJECT ENTRY FILE [--caption T]',
        options: (p) => p.addOption('caption', help: 'What it shows.'),
      ),
      _Verb(
        'get',
        'Where a photo is kept, or with --out a copy of it.',
        'project.photo',
        (a) async {
          final [id, photo] = _args(a, ['a project', 'a photo, such as ph1']);
          return {'id': id, 'photo': photo, 'data': a.option('out') != null};
        },
        present: (r, a) {
          final out = a.option('out');
          if (out == null) return null;
          File(out).writeAsBytesSync(base64Decode('${r['data']}'));
          return 'Wrote $out';
        },
        usageLine: 'PROJECT PHOTO [--out FILE]',
        options: (p) => p.addOption('out', help: 'Write a copy here.'),
      ),
      _Verb('remove', 'Remove a photo for good.', 'project.photo.remove', (
        a,
      ) async {
        final [id, photo] = _args(a, ['a project', 'a photo']);
        return {'id': id, 'photo': photo};
      }, usageLine: 'PROJECT PHOTO'),
    ]),
    _Group('circuit', 'Named versions of a project\'s circuit.', [
      _Verb(
        'save',
        'Keep a named copy of the circuit as it is now.',
        'project.circuit.save',
        (a) async {
          final [id, name] = _args(a, ['a project', 'a name']);
          return {'id': id, 'name': name, 'note': ?a.option('note')};
        },
        usageLine: 'PROJECT NAME [--note N]',
        options: (p) => p.addOption('note', help: 'What it is.'),
      ),
      _Verb(
        'restore',
        'Go back to a circuit version. The circuit as it is now is kept as a '
            'version first.',
        'project.circuit.restore',
        (a) async {
          final [id, n] = _args(a, ['a project', 'a version number']);
          return {'id': id, 'version': _int(n, 'version')};
        },
        usageLine: 'PROJECT N',
      ),
    ]),
    _Group('home', 'How a finished project joins the home.', [
      _Verb(
        'plan',
        'The parts the Omni Den firmware sets up from the circuit, on the '
            'pins it uses, and what it leaves.',
        'project.home',
        (a) async => {'id': _one(a, 'a project')},
        usageLine: 'PROJECT',
      ),
      _Verb(
        'link',
        'Record the board in the home the project became.',
        'project.home.link',
        (a) async {
          final [id, device] = _args(a, ['a project', 'a board in the home']);
          return {'id': id, 'device': device};
        },
        usageLine: 'PROJECT DEVICE',
      ),
      _Verb(
        'apply',
        'Set a board in the home up with the circuit\'s parts on their pins.',
        'project.home.apply',
        (a) async {
          final [id, device] = _args(a, ['a project', 'a board in the home']);
          return {'id': id, 'device': device};
        },
        usageLine: 'PROJECT DEVICE',
      ),
    ]),
    _Verb(
      'export',
      'Write a project as one zip into DIR (here by default), never over a '
          'file there.',
      'project.export',
      (a) async => {
        'id': _one(a, 'a project'),
        'to': Directory(a.option('to') ?? '.').absolute.path,
      },
      usageLine: 'PROJECT [--to DIR]',
      options: (p) => p.addOption('to', help: 'The folder to write it in.'),
    ),
    _Verb(
      'import',
      'Open a project zip as a new project. It stays untrusted until you '
          'trust it.',
      'project.import',
      (a) async => {'path': File(_one(a, 'a project zip')).absolute.path},
      usageLine: 'FILE',
    ),
  ],
);

/// `omni parts`: My parts, the parts the home has on hand.
Command<int> partsCommand() => _Group(
  'parts',
  'My parts: what the home has on hand, with counts, prices and suppliers. '
      'Lessons and projects read it.',
  [
    _Verb(
      'list',
      'Every part on hand, with its count, price and supplier.',
      'parts.list',
      (_) async => const {},
    ),
    _Verb(
      'kinds',
      'Every part kind a list can name: the simulator\'s parts and the '
          'boards.',
      'parts.kinds',
      (_) async => const {},
    ),
    _Verb(
      'set',
      'Set how many of a part you have (--count) or add some (--add, below '
          'zero takes away), and its price and supplier: omni parts set led '
          '--count 20 --price 0.05.',
      'parts.set',
      (a) async {
        if (a.rest.length > 1) throw UsageException('needs one part kind', '');
        if (a.rest.isEmpty && a.option('name') == null) {
          throw UsageException('needs a part kind or --name', '');
        }
        return {
          ..._partArgs(a, a.rest.firstOrNull),
          'count': ?_int(a.option('count'), 'count'),
          'add': ?_int(a.option('add'), 'add'),
        };
      },
      usageLine: '(KIND | --name NAME) [--count N | --add N] [--price X] ...',
      options: (p) {
        p
          ..addOption('count', help: 'How many you have.')
          ..addOption('add', help: 'How many to add.');
        _partOptions(p);
      },
    ),
    _Verb(
      'remove',
      'Take a part, with its price and supplier, off the list.',
      'parts.remove',
      (a) async => {'kind': _one(a, 'a part kind')},
      usageLine: 'KIND',
    ),
  ],
);
