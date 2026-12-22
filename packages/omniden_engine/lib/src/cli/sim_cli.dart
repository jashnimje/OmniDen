import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:omniden_sim/omniden_sim.dart' show circuitTextFormat, parseSi;

import 'api_verb.dart';
import 'omni_command_runner.dart';
import 'one_shot.dart';

typedef _Build = Future<Map<String, Object?>> Function(ArgResults a);

const _json = JsonEncoder.withIndent('  ');

/// One `omni sim` verb: builds the command's args, sends it, prints the
/// reply. An edit's reply drops the document itself unless `--full` is
/// given, so the nets and pin states stay readable.
class _Verb extends Command<int> with SendsApiCommand {
  _Verb(
    this.name,
    this.description,
    this.apiCommand,
    this._build, {
    this.usageLine = '',
    this.brief = false,
    this.after,
    void Function(ArgParser)? options,
  }) {
    options?.call(argParser);
    if (brief) {
      argParser.addFlag(
        'full',
        negatable: false,
        help: 'Print the whole document too.',
      );
    }
  }

  @override
  final String name;
  @override
  final String description;
  @override
  final String apiCommand;
  final _Build _build;
  final String usageLine;
  final bool brief;

  /// Works on a reply before it prints, such as writing a file. Returns
  /// what to print.
  final Future<Object?> Function(ArgResults a, Map<String, Object?> r)? after;

  @override
  String get invocation =>
      '${super.invocation.replaceFirst(' [arguments]', '')} $usageLine'
          .trimRight();

  @override
  Future<int> run() async {
    final a = argResults!;
    final args = await _build(a);
    final omni = runner! as OmniCommandRunner;
    final engine = await omni.connect();
    try {
      final result = await engine.handle(apiCommand, args);
      Object? shown = result;
      if (result['ok'] == true && after != null) {
        shown = await after!(a, result);
      } else if (brief && !a.flag('full')) {
        shown = _brief(result);
      }
      omni.out.writeln(shown is String ? shown : _json.convert(shown));
      return result['ok'] == true ? 0 : 1;
    } finally {
      await closeOneShot(engine);
    }
  }
}

Map<String, Object?> _brief(Map<String, Object?> r) {
  final c = r['circuit'];
  if (c is! Map) return r;
  return {
    ...r,
    'circuit': {
      for (final k in [
        'id',
        'name',
        'board',
        'nets',
        'pins',
        'canUndo',
        'canRedo',
        'program',
      ])
        if (c.containsKey(k)) k: c[k],
    },
  };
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

/// The positional words of [a], exactly [count] of them, or a usage error
/// naming [what].
List<String> _words(ArgResults a, int count, String what) {
  if (a.rest.length != count) throw UsageException('needs $what', '');
  return a.rest;
}

/// The positional words of [a], [count] or more, or a usage error naming
/// [what].
List<String> _atLeast(ArgResults a, int count, String what) {
  if (a.rest.length < count) throw UsageException('needs $what', '');
  return a.rest;
}

/// `X,Y` as `[x, y]`.
List<int> _point(String text, String flag) {
  final parts = text.split(',');
  final xy = [for (final p in parts) int.tryParse(p.trim())];
  if (xy.length != 2 || xy.contains(null)) {
    throw UsageException('--$flag is X,Y in whole grid steps', '');
  }
  return [xy[0]!, xy[1]!];
}

/// A value as typed: true or false, a number with an SI prefix (4k7,
/// 100n), or text.
Object? value(String text) {
  if (text == 'true') return true;
  if (text == 'false') return false;
  if (text == 'default' || text == 'none') return null;
  return parseSi(text) ?? text;
}

Future<String> _file(String path, String what) async {
  final f = File(path);
  if (!await f.exists()) throw UsageException('no $what file $path', '');
  return f.readAsString();
}

void _programOptions(ArgParser p) => p
  ..addOption('hex', help: 'A compiled program: an Intel HEX file.')
  ..addOption('sketch', help: 'A sketch (.ino) for the offline interpreter.');

/// `omni sim`: build, check and run a circuit on the workbench, the same
/// way the app's workbench does.
Command<int> simCommand() => _Group(
  'sim',
  'The workbench: build a circuit part by part and wire by wire, '
      'check it and run it.',
  [
    _Verb(
      'list',
      'Every saved circuit, the newest first.',
      'sim.list',
      (_) async => const {},
    ),
    _Verb(
      'new',
      'A new circuit, empty, from a circuit file, or copied from a lesson: '
          'omni sim new --name Blink, omni sim new --lesson uno-06.',
      'sim.new',
      (a) async => {
        'name': ?a.option('name'),
        'board': ?a.option('board'),
        'breadboard': ?a.option('breadboard'),
        'lesson': ?a.option('lesson'),
        if (a.option('exercise') case final e?)
          'exercise':
              int.tryParse(e) ??
              (throw UsageException('--exercise is a number', '')),
        if (a.option('file') case final f?)
          'circuit': await _file(f, 'circuit'),
      },
      brief: true,
      usageLine:
          '[--name N] [--board uno] [--breadboard half] [--lesson ID '
          '[--exercise N]] [--file CIRCUIT]',
      options: (p) => p
        ..addOption('name', help: 'What to call it.')
        ..addOption('board', help: 'The board, uno by default.')
        ..addOption(
          'breadboard',
          help: 'none, mini, half (the default) or full.',
        )
        ..addOption('lesson', help: 'Copy this lesson\'s circuit and program.')
        ..addOption('exercise', help: 'With --lesson: that exercise\'s.')
        ..addOption('file', help: 'Start from this circuit file.'),
    ),
    _Verb(
      'open',
      'Open a circuit to edit, which starts a fresh undo history.',
      'sim.open',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      brief: true,
      usageLine: 'ID',
    ),
    _Verb(
      'show',
      'A circuit: its document, nets, pins and program.',
      'sim.show',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      usageLine: 'ID',
    ),
    _Verb(
      'save',
      'The circuit as a file: printed, or written to --out.',
      'sim.save',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      usageLine: 'ID [--out FILE]',
      options: (p) => p.addOption('out', help: 'Write the file here.'),
      after: (a, r) async {
        final text = '${r['text']}';
        final out = a.option('out');
        if (out == null) return text;
        await File(out).writeAsString('$text\n', flush: true);
        return {'ok': true, 'written': File(out).absolute.path};
      },
    ),
    _Verb(
      'import',
      'A new circuit from a file: diagram.json, the format online '
          'simulators use, or a circuit file. The format is told from the '
          'file. Prints what could not be carried over exactly: omni sim '
          'import diagram.json.',
      'sim.import',
      (a) async {
        final path = _words(a, 1, 'a file')[0];
        final text = await _file(path, 'circuit');
        final format = a.option('format') ?? circuitTextFormat(text);
        if (format == null) {
          throw UsageException(
            '$path is neither diagram.json nor a circuit file',
            '',
          );
        }
        return {'text': text, 'format': format, 'name': ?a.option('name')};
      },
      brief: true,
      usageLine: 'FILE [--name N] [--format diagram|circuit]',
      options: (p) => p
        ..addOption('name', help: 'What to call it.')
        ..addOption(
          'format',
          allowed: ['diagram', 'circuit'],
          help: 'The file\'s format, told from the file when not given.',
        ),
    ),
    _Verb(
      'export',
      'The circuit written as diagram.json (the default) or as a circuit '
          'file: printed, or written to --out, with what the format could '
          'not carry: omni sim export c1 --format diagram --out diagram.json.',
      'sim.export',
      (a) async => {
        'id': _words(a, 1, 'a circuit id')[0],
        'format': a.option('format') ?? 'diagram',
      },
      usageLine: 'ID [--format diagram|circuit] [--out FILE]',
      options: (p) => p
        ..addOption(
          'format',
          allowed: ['diagram', 'circuit'],
          help: 'diagram for diagram.json, or circuit.',
        )
        ..addOption('out', help: 'Write the file here.'),
      after: (a, r) async {
        final text = '${r['text']}';
        final warnings = [
          for (final w in (r['warnings'] as List? ?? const []))
            '${(w as Map)['message']}',
        ];
        final out = a.option('out');
        if (out == null) {
          return [text, ...warnings.map((w) => '# $w')].join('\n');
        }
        await File(out).writeAsString('$text\n', flush: true);
        return {
          'ok': true,
          'written': File(out).absolute.path,
          'warnings': warnings,
        };
      },
    ),
    _Verb(
      'rename',
      'Rename a circuit.',
      'sim.rename',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a name');
        return {'id': w[0], 'name': w[1]};
      },
      brief: true,
      usageLine: 'ID NAME',
    ),
    _Verb(
      'remove',
      'Delete a circuit.',
      'sim.remove',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      usageLine: 'ID',
    ),
    _Verb(
      'place',
      'Put a part on the bench: in a hole, at a grid point, or in the next '
          'free strips: omni sim place c1 led --hole e14.',
      'sim.place',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a part kind');
        final props = <String, Object?>{};
        for (final p in a.multiOption('prop')) {
          final eq = p.indexOf('=');
          if (eq <= 0) throw UsageException('--prop is NAME=VALUE', '');
          props[p.substring(0, eq)] = value(p.substring(eq + 1));
        }
        return {
          'id': w[0],
          'kind': w[1],
          'part': ?a.option('part'),
          'hole': ?a.option('hole'),
          'orient': ?a.option('orient'),
          if (a.option('at') case final at?) 'at': _point(at, 'at'),
          if (a.option('rot') case final r?)
            'rot':
                int.tryParse(r) ??
                (throw UsageException('--rot is 0, 90, 180 or 270', '')),
          if (props.isNotEmpty) 'props': props,
          'label': ?a.option('label'),
        };
      },
      brief: true,
      usageLine:
          'ID KIND [--part P] [--hole e12] [--orient right] [--at X,Y] '
          '[--rot 90] [--prop NAME=VALUE ...] [--label L]',
      options: (p) => p
        ..addOption('part', help: 'Its id; led1, r1 and so on by default.')
        ..addOption('hole', help: 'The hole its first pin goes in.')
        ..addOption(
          'orient',
          help: 'From --hole, the way its pins run: right, down, left, up.',
        )
        ..addOption('at', help: 'Its first pin at grid point X,Y.')
        ..addOption('rot', help: 'With --at, its turn in degrees.')
        ..addMultiOption(
          'prop',
          splitCommas: false,
          help: 'A property, such as ohms=4k7.',
        )
        ..addOption('label', help: 'Text shown beside it.'),
    ),
    _Verb(
      'move',
      'Move a part, or board, by steps, to a grid point, or with its first '
          'pin to a hole: omni sim move c1 led1 --hole e20.',
      'sim.move',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a part');
        final by = a.option('by'), to = a.option('to'), hole = a.option('hole');
        if ([by, to, hole].whereType<String>().length != 1) {
          throw UsageException('give one of --by, --to or --hole', '');
        }
        final d = by == null ? null : _point(by, 'by');
        return {
          'id': w[0],
          'part': w[1],
          if (d != null) ...{'dx': d[0], 'dy': d[1]},
          if (to != null) 'to': _point(to, 'to'),
          'hole': ?hole,
        };
      },
      brief: true,
      usageLine: 'ID PART (--by DX,DY | --to X,Y | --hole e12)',
      options: (p) => p
        ..addOption('by', help: 'Move by DX,DY grid steps.')
        ..addOption('to', help: 'Put its first pin at grid point X,Y.')
        ..addOption('hole', help: 'Put its first pin in this hole.'),
    ),
    _Verb(
      'rotate',
      'Turn a part about its first pin, 90 degrees unless --by says.',
      'sim.rotate',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a part');
        return {
          'id': w[0],
          'part': w[1],
          if (a.option('by') case final b?)
            'by':
                int.tryParse(b) ??
                (throw UsageException('--by is 90, 180 or 270', '')),
        };
      },
      brief: true,
      usageLine: 'ID PART [--by 90]',
      options: (p) => p.addOption('by', help: 'Degrees clockwise.'),
    ),
    _Verb(
      'flip',
      'Mirror a part\'s pins along their row, so its ends swap holes.',
      'sim.flip',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a part');
        return {'id': w[0], 'part': w[1]};
      },
      brief: true,
      usageLine: 'ID PART',
    ),
    _Verb(
      'delete',
      'Delete parts, with every wire on them, and wires: omni sim delete c1 '
          'led1 w3.',
      'sim.delete',
      (a) async {
        if (a.rest.length < 2) {
          throw UsageException('needs a circuit id and a part or wire', '');
        }
        final names = a.rest.skip(1).toList();
        final wires = [
          for (final n in names)
            if (RegExp(r'^w\d+$').hasMatch(n) ||
                a.multiOption('wire').contains(n))
              n,
        ];
        return {
          'id': a.rest[0],
          'parts': [
            for (final n in names)
              if (!wires.contains(n)) n,
          ],
          'wires': wires,
        };
      },
      brief: true,
      usageLine: 'ID PART|WIRE ...',
      options: (p) => p.addMultiOption(
        'wire',
        help: 'Treat this name as a wire, when it is not w and a number.',
      ),
    ),
    _Verb(
      'wire',
      'A wire from one pin or hole to another: omni sim wire c1 board.D9 '
          'a14 --bend=-3,13.',
      'sim.wire',
      (a) async {
        final w = _words(a, 3, 'a circuit id and two ends');
        return {
          'id': w[0],
          'from': w[1],
          'to': w[2],
          if (a.multiOption('bend').isNotEmpty)
            'bends': [for (final b in a.multiOption('bend')) _point(b, 'bend')],
          'color': ?a.option('color'),
        };
      },
      brief: true,
      usageLine: 'ID FROM TO [--bend X,Y ...] [--color C]',
      options: (p) => p
        ..addMultiOption(
          'bend',
          splitCommas: false,
          help: 'A bend at grid point X,Y, in order.',
        )
        ..addOption('color', help: 'Its colour, chosen for you otherwise.'),
    ),
    _Verb(
      'hide',
      'Draw parts, wires, the board or the breadboard faint: omni sim hide c1 w2 r1. A group name stands for its members.',
      'sim.hide',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'items': w.sublist(1)};
      },
      brief: true,
      usageLine: 'ID ITEM ...',
    ),
    _Verb(
      'unhide',
      'Draw hidden items as usual again: omni sim unhide c1 w2.',
      'sim.unhide',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'items': w.sublist(1)};
      },
      brief: true,
      usageLine: 'ID ITEM ...',
    ),
    _Verb(
      'lock',
      'Lock items so they cannot be moved or rewired by accident: omni sim lock c1 board.',
      'sim.lock',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'items': w.sublist(1)};
      },
      brief: true,
      usageLine: 'ID ITEM ...',
    ),
    _Verb(
      'unlock',
      'Unlock items: omni sim unlock c1 board.',
      'sim.unlock',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'items': w.sublist(1)};
      },
      brief: true,
      usageLine: 'ID ITEM ...',
    ),
    _Verb(
      'disable',
      'Turn parts or wires off: they stay drawn but join nothing and take no part in the run: omni sim disable c1 r1.',
      'sim.disable',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'items': w.sublist(1)};
      },
      brief: true,
      usageLine: 'ID ITEM ...',
    ),
    _Verb(
      'enable',
      'Turn parts or wires back on: omni sim enable c1 r1.',
      'sim.enable',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'items': w.sublist(1)};
      },
      brief: true,
      usageLine: 'ID ITEM ...',
    ),
    _Verb(
      'ungroup',
      'Take items, or a whole group, out of their group: omni sim ungroup c1 group1.',
      'sim.ungroup',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'items': w.sublist(1)};
      },
      brief: true,
      usageLine: 'ID ITEM ...',
    ),
    _Verb(
      'group',
      'Group parts and wires so they move, hide, lock and turn off together: omni sim group c1 dht1 r2 --name sensor.',
      'sim.group',
      (a) async {
        final w = _atLeast(a, 2, 'a circuit id and the items');
        return {'id': w[0], 'items': w.sublist(1), 'name': ?a.option('name')};
      },
      brief: true,
      usageLine: 'ID ITEM ... [--name NAME]',
      options: (p) =>
          p.addOption('name', help: 'The group, a new one when not given.'),
    ),
    _Verb(
      'order',
      'Change where a part or a wire is in the drawing order: omni sim order c1 r1 --to front.',
      'sim.order',
      (a) async {
        final w = _words(a, 2, 'a circuit id and an item');
        return {'id': w[0], 'item': w[1], 'to': a.option('to') ?? 'front'};
      },
      brief: true,
      usageLine: 'ID ITEM [--to front|back|up|down|N]',
      options: (p) => p.addOption(
        'to',
        help: 'front (drawn on top), back, up, down or a place from 0.',
      ),
    ),
    _Verb(
      'rewire',
      'Move a wire\'s end, or the whole wire, in one edit: omni sim rewire '
          'c1 w2 --to a20.',
      'sim.wire',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a wire');
        return {
          'id': w[0],
          'wire': w[1],
          'from': ?a.option('from'),
          'to': ?a.option('to'),
          if (a.multiOption('bend').isNotEmpty)
            'bends': [for (final b in a.multiOption('bend')) _point(b, 'bend')],
        };
      },
      brief: true,
      usageLine: 'ID WIRE [--from END] [--to END] [--bend X,Y ...]',
      options: (p) => p
        ..addOption('from', help: 'Where its first end goes.')
        ..addOption('to', help: 'Where its second end goes.')
        ..addMultiOption(
          'bend',
          splitCommas: false,
          help: 'Its bends at grid points X,Y, in order, in place of the old.',
        ),
    ),
    _Verb(
      'unwire',
      'Remove a wire.',
      'sim.unwire',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a wire');
        return {'id': w[0], 'wire': w[1]};
      },
      brief: true,
      usageLine: 'ID WIRE',
    ),
    _Verb(
      'bend',
      'Set a wire\'s bends, or none: omni sim bend c1 w2 --at 4,9 --at 4,12.',
      'sim.bend',
      (a) async {
        final w = _words(a, 2, 'a circuit id and a wire');
        return {
          'id': w[0],
          'wire': w[1],
          'bends': [for (final b in a.multiOption('at')) _point(b, 'at')],
        };
      },
      brief: true,
      usageLine: 'ID WIRE [--at X,Y ...]',
      options: (p) => p.addMultiOption(
        'at',
        splitCommas: false,
        help: 'A bend at grid point X,Y, in order.',
      ),
    ),
    _Verb(
      'colour',
      'Colour a wire: omni sim colour c1 w2 yellow.',
      'sim.colour',
      (a) async {
        final w = _words(a, 3, 'a circuit id, a wire and a colour');
        return {'id': w[0], 'wire': w[1], 'color': w[2]};
      },
      brief: true,
      usageLine: 'ID WIRE COLOUR',
    ),
    _Verb(
      'set',
      'Set a part\'s property (4k7 and 100n read as numbers), its label or '
          'span, or the board\'s title, breadboard, rails or board: omni sim '
          'set c1 r1 ohms 4k7, omni sim set c1 board rails continuous.',
      'sim.set',
      (a) async {
        final w = _words(a, 4, 'a circuit id, a part, a name and a value');
        return {
          'id': w[0],
          'part': w[1],
          'name': w[2],
          'value':
              const {
                'label',
                'title',
                'board',
                'breadboard',
                'rails',
              }.contains(w[2])
              ? w[3]
              : value(w[3]),
        };
      },
      brief: true,
      usageLine: 'ID PART NAME VALUE',
    ),
    _Verb(
      'seat',
      'Seat a part with each pin in a hole: omni sim seat c1 led1 '
          'anode=e14 cathode=f14.',
      'sim.seat',
      (a) async {
        if (a.rest.length < 3) {
          throw UsageException('needs a circuit id, a part and pin=hole', '');
        }
        final pins = <String, String>{};
        for (final p in a.rest.skip(2)) {
          final eq = p.indexOf('=');
          if (eq <= 0) throw UsageException('each pin is PIN=HOLE', '');
          pins[p.substring(0, eq)] = p.substring(eq + 1);
        }
        return {'id': a.rest[0], 'part': a.rest[1], 'pins': pins};
      },
      brief: true,
      usageLine: 'ID PART PIN=HOLE ...',
    ),
    _Verb(
      'copy',
      'What copying parts carries, with the wires between them, to give to '
          'paste: omni sim copy c1 r1 led1 > clip.json.',
      'sim.copy',
      (a) async {
        if (a.rest.length < 2) {
          throw UsageException('needs a circuit id and parts', '');
        }
        return {'id': a.rest[0], 'parts': a.rest.skip(1).toList()};
      },
      usageLine: 'ID PART ...',
      after: (a, r) async => r['clip'],
    ),
    _Verb(
      'paste',
      'Paste a copy, moved by --by: omni sim paste c1 --clip clip.json.',
      'sim.paste',
      (a) async {
        final clip = a.option('clip');
        if (clip == null) throw UsageException('needs --clip FILE', '');
        final text = clip == '-'
            ? await stdin.transform(utf8.decoder).join()
            : await _file(clip, 'clip');
        final json = jsonDecode(text);
        final d = _point(a.option('by') ?? '2,2', 'by');
        return {
          'id': _words(a, 1, 'a circuit id')[0],
          'clip': json is Map && json['clip'] is Map ? json['clip'] : json,
          'dx': d[0],
          'dy': d[1],
        };
      },
      brief: true,
      usageLine: 'ID --clip FILE|- [--by DX,DY]',
      options: (p) => p
        ..addOption('clip', help: 'What omni sim copy printed, or - to read.')
        ..addOption('by', help: 'Move the copy by DX,DY, 2,2 by default.'),
    ),
    _Verb(
      'undo',
      'Undo the last edit.',
      'sim.undo',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      brief: true,
      usageLine: 'ID',
    ),
    _Verb(
      'redo',
      'Make the last undone edit again.',
      'sim.redo',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      brief: true,
      usageLine: 'ID',
    ),
    _Verb(
      'check',
      'The wiring checks: what would harm a part or the board, and what '
          'the drawing leaves loose.',
      'sim.check',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      usageLine: 'ID',
    ),
    _Verb(
      'nets',
      'What the drawing joins, one net per line.',
      'sim.nets',
      (a) async => {'id': _words(a, 1, 'a circuit id')[0]},
      usageLine: 'ID',
    ),
    _Verb(
      'program',
      'The program the circuit runs: a HEX file, a sketch, or a lesson\'s: '
          'omni sim program c1 --lesson uno-08.',
      'sim.program',
      (a) async {
        final id = _words(a, 1, 'a circuit id')[0];
        final hex = a.option('hex'), sketch = a.option('sketch');
        final lesson = a.option('lesson');
        if ([hex, sketch, lesson].whereType<String>().length != 1) {
          throw UsageException('give one of --hex, --sketch or --lesson', '');
        }
        return {
          'id': id,
          if (hex != null) 'hex': await _file(hex, 'HEX'),
          if (sketch != null) 'sketch': await _file(sketch, 'sketch'),
          'lesson': ?lesson,
          'label':
              a.option('label') ??
              (hex ?? sketch)?.split(Platform.pathSeparator).last,
        };
      },
      brief: true,
      usageLine: 'ID (--hex FILE | --sketch FILE | --lesson ID) [--label L]',
      options: (p) {
        _programOptions(p);
        p
          ..addOption('lesson', help: 'That lesson\'s program.')
          ..addOption('label', help: 'What to call the program.');
      },
    ),
    _Verb(
      'run',
      'Run the circuit for --ms of simulated time and print what it said, '
          'its problems and how each wired pin moved.',
      'sim.run',
      (a) async {
        final id = _words(a, 1, 'a circuit id')[0];
        return {
          'id': id,
          if (a.option('hex') case final h?) 'hex': await _file(h, 'HEX'),
          if (a.option('sketch') case final s?)
            'sketch': await _file(s, 'sketch'),
          if (a.option('ms') case final ms?)
            'ms':
                int.tryParse(ms) ??
                (throw UsageException('--ms is a whole number', '')),
          if (_runEvents(a) case final events when events.isNotEmpty)
            'events': events,
        };
      },
      usageLine:
          'ID [--hex FILE | --sketch FILE] [--ms 1000] [--serial MS:TEXT] '
          '[--fetch MS:URL] [--publish MS:TOPIC=PAYLOAD] '
          '[--ble MS:connect | MS:write:SERVICE/CHAR=VALUE]',
      options: (p) {
        _programOptions(p);
        p
          ..addOption('ms', help: 'Simulated milliseconds, 1000 by default.')
          ..addMultiOption(
            'serial',
            help: 'At MS, type TEXT into the serial monitor, with Enter.',
            splitCommas: false,
          )
          ..addMultiOption(
            'fetch',
            help: 'At MS, the browser opens URL, or a path on the board.',
            splitCommas: false,
          )
          ..addMultiOption(
            'publish',
            help: 'At MS, another device publishes PAYLOAD on TOPIC.',
            splitCommas: false,
          )
          ..addMultiOption(
            'ble',
            help:
                'At MS, the phone connects, disconnects, or writes VALUE to '
                'SERVICE/CHAR.',
            splitCommas: false,
          );
      },
    ),
  ],
);

/// The `--serial`, `--fetch`, `--publish` and `--ble` steps of `sim run`,
/// each `MS:WHAT`, as `sim.run` events.
List<Map<String, Object?>> _runEvents(ArgResults a) {
  (int, String) split(String option, String v) {
    final colon = v.indexOf(':');
    final at = colon < 0 ? null : int.tryParse(v.substring(0, colon));
    if (at == null) {
      throw UsageException('--$option is MS:..., such as 2000:$v', '');
    }
    return (at, v.substring(colon + 1));
  }

  (String, String) pair(String option, String v) {
    final eq = v.indexOf('=');
    if (eq <= 0) throw UsageException('--$option needs NAME=VALUE', '');
    return (v.substring(0, eq), v.substring(eq + 1));
  }

  return [
    for (final v in a.multiOption('serial'))
      if (split('serial', v) case (final at, final text))
        {'at': at, 'do': 'serial', 'text': text},
    for (final v in a.multiOption('fetch'))
      if (split('fetch', v) case (final at, final url))
        {'at': at, 'do': 'fetch', 'url': url},
    for (final v in a.multiOption('publish'))
      if (split('publish', v) case (final at, final rest))
        if (pair('publish', rest) case (final topic, final payload))
          {'at': at, 'do': 'publish', 'topic': topic, 'payload': payload},
    for (final v in a.multiOption('ble'))
      if (split('ble', v) case (final at, final rest)) _ble(at, rest, pair),
  ];
}

Map<String, Object?> _ble(
  int at,
  String rest,
  (String, String) Function(String option, String v) pair,
) {
  if (rest == 'connect' || rest == 'disconnect') return {'at': at, 'do': rest};
  if (!rest.startsWith('write:')) {
    throw UsageException(
      '--ble is MS:connect, MS:disconnect or MS:write:SERVICE/CHAR=VALUE',
      '',
    );
  }
  final (char, value) = pair('ble', rest.substring(6));
  return {'at': at, 'do': 'write', 'characteristic': char, 'value': value};
}
