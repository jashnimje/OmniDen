import 'dart:convert';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import 'api_verb.dart';
import 'omni_command_runner.dart';
import 'one_shot.dart';

/// The verbs for what Home and the widgets show, Undo for a scene, drafts,
/// the automations offered after an add, and putting one device in
/// another's place. Each sends one core API command, as the app does.

typedef _Build = Map<String, Object?> Function(ArgResults a);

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
    final args = _build(argResults!);
    final omni = runner! as OmniCommandRunner;
    final engine = await omni.connect();
    try {
      final result = await engine.handle(apiCommand, args);
      omni.out.writeln(const JsonEncoder.withIndent('  ').convert(result));
      return result['ok'] == true ? 0 : 1;
    } finally {
      await closeOneShot(engine);
    }
  }
}

String _one(ArgResults a, String what) {
  if (a.rest.length != 1) throw UsageException('needs $what', '');
  return a.rest.single;
}

void _none(ArgResults a) {
  if (a.rest.isNotEmpty) throw UsageException('takes no words', '');
}

List<String>? _list(ArgResults a, String option) {
  final raw = a.option(option);
  if (raw == null) return null;
  return [
    for (final s in raw.split(','))
      if (s.trim().isNotEmpty) s.trim(),
  ];
}

void _house(ArgParser p) => p.addOption('house', help: 'The house to use.');

/// `omni favourite tiles|toggle|suggestion|not-now`.
List<Command<int>> favouriteViewVerbs() => [
  _Verb(
    'tiles',
    'Home\'s favourites with their states, as the widgets show them: '
        'omni favourite tiles --ids lamp,tv',
    'favourite.tiles',
    (a) {
      _none(a);
      return {'ids': ?_list(a, 'ids'), 'house': ?a.option('house')};
    },
    usageLine: '[--ids ID,ID]',
    options: (p) {
      p.addOption('ids', help: 'These devices in this order, not Favourites.');
      _house(p);
    },
  ),
  _Verb(
    'toggle',
    'Switch a favourite as a widget does: omni favourite toggle lamp --on',
    'favourite.toggle',
    (a) {
      if (a.flag('on') && a.flag('off')) {
        throw UsageException('give --on or --off, not both', '');
      }
      return {
        'id': _one(a, 'ID'),
        if (a.flag('on')) 'on': true,
        if (a.flag('off')) 'on': false,
        if (a.flag('unlocked')) 'unlocked': true,
      };
    },
    usageLine: 'ID [--on|--off] [--unlocked]',
    options: (p) => p
      ..addFlag('on', negatable: false, help: 'Turn it on.')
      ..addFlag('off', negatable: false, help: 'Turn it off.')
      ..addFlag(
        'unlocked',
        negatable: false,
        help: 'For a lock or a door: you have unlocked this computer.',
      ),
  ),
  _Verb(
    'suggestion',
    'A device used most days that is not a favourite, if there is one.',
    'favourite.suggestion',
    (a) {
      _none(a);
      return {'house': ?a.option('house')};
    },
    options: _house,
  ),
  _Verb(
    'not-now',
    'Stop suggesting this device as a favourite: omni favourite not-now tv',
    'favourite.suggestion.dismiss',
    (a) => {'id': _one(a, 'ID')},
    usageLine: 'ID',
  ),
];

/// `omni scene undo ID`.
Command<int> sceneUndoVerb() => _Verb(
  'undo',
  'Put back the devices a scene\'s last run changed, as they were just '
      'before it, unless they changed again: omni scene undo movie_time',
  'scene.undo',
  (a) => {'id': _one(a, 'ID')},
  usageLine: 'ID',
);

/// `omni home kinds|all-off|layout|layout-set|find-all|found`.
List<Command<int>> homeViewVerbs() => [
  _Verb(
    'kinds',
    'Home\'s row of kinds: lights on, doors open, the temperature and '
        'today\'s energy.',
    'home.kinds',
    (a) {
      _none(a);
      return {'house': ?a.option('house')};
    },
    options: _house,
  ),
  _Verb(
    'all-off',
    'Turn every light off: omni home all-off lights',
    'home.allOff',
    (a) => {'kind': _one(a, 'KIND'), 'house': ?a.option('house')},
    usageLine: 'lights',
    options: _house,
  ),
  _Verb(
    'layout',
    'Home\'s sections in order and the tiles shown wide.',
    'home.layout',
    (a) {
      _none(a);
      return {'house': ?a.option('house')};
    },
    options: _house,
  ),
  _Verb(
    'layout-set',
    'Order Home\'s sections and pick wide tiles: omni home layout-set '
        '--sections rooms,favourites,scenes,energy,activity --wide tv',
    'home.layout.set',
    (a) {
      _none(a);
      final args = <String, Object?>{
        'sections': ?_list(a, 'sections'),
        'wide': ?_list(a, 'wide'),
        'house': ?a.option('house'),
      };
      if (!args.containsKey('sections') && !args.containsKey('wide')) {
        throw UsageException('needs --sections or --wide', '');
      }
      return args;
    },
    usageLine: '[--sections S,S,...] [--wide ID,ID]',
    options: (p) {
      p
        ..addOption('sections', help: 'Every section, each once, in order.')
        ..addOption('wide', help: 'The device tiles to show wide.');
      _house(p);
    },
  ),
  _Verb(
    'find-all',
    'Look again for every device that is not answering, and say which came '
        'back.',
    'device.findAll',
    (a) {
      _none(a);
      return {'house': ?a.option('house')};
    },
    options: _house,
  ),
  _Verb(
    'found',
    'What the last look on the network found that is not in the home '
        'yet: omni home found --scan',
    'thing.found',
    (a) {
      _none(a);
      return {if (a.flag('scan')) 'scan': true};
    },
    usageLine: '[--scan]',
    options: (p) => p.addFlag(
      'scan',
      negatable: false,
      help: 'Look on the network again first.',
    ),
  ),
];

/// `omni automation drafts|draft-save|draft-remove|ideas`.
List<Command<int>> automationDraftVerbs() => [
  _Verb(
    'drafts',
    'The automations kept as drafts, newest first.',
    'automation.draft.list',
    (a) {
      _none(a);
      return {'house': ?a.option('house')};
    },
    options: _house,
  ),
  _Verb(
    'draft-save',
    'Keep an unfinished automation as a draft that never runs: '
        'omni automation draft-save \'{"name": "Hall light", "when": []}\'',
    'automation.draft.save',
    (a) {
      final spec = jsonDecode(_one(a, 'SPEC'));
      if (spec is! Map) throw UsageException('SPEC must be a JSON object', '');
      return {
        'spec': spec,
        'form': ?a.option('form'),
        'id': ?a.option('id'),
        'editing': ?a.option('editing'),
      };
    },
    usageLine: 'SPEC [--form rule] [--id draft_ID] [--editing ID]',
    options: (p) => p
      ..addOption('form', allowed: ['rule', 'link', 'graph', 'scene'])
      ..addOption('id', help: 'The draft to save over.')
      ..addOption('editing', help: 'The saved automation it changes.'),
  ),
  _Verb(
    'draft-remove',
    'Drop a draft.',
    'automation.draft.remove',
    (a) => {'id': _one(a, 'ID')},
    usageLine: 'ID',
  ),
  _Verb(
    'ideas',
    'Two filled-in automations for a device just added: '
        'omni automation ideas hall_sensor',
    'automation.ideas',
    (a) => {'device': _one(a, 'DEVICE')},
    usageLine: 'DEVICE',
  ),
];

/// `omni device replace FROM TO` and `omni device stand-in ID`.
List<Command<int>> deviceReplaceVerbs() => [
  _Verb(
    'replace',
    'Use one device in another\'s place in every automation and scene: '
        'omni device replace old_lamp new_lamp --dry-run',
    'device.replace',
    (a) {
      if (a.rest.length != 2) throw UsageException('needs FROM and TO', '');
      return {
        'from': a.rest[0],
        'to': a.rest[1],
        if (a.flag('dry-run')) 'dryRun': true,
      };
    },
    usageLine: 'FROM TO [--dry-run]',
    options: (p) => p.addFlag(
      'dry-run',
      negatable: false,
      help: 'Only say which automations would change.',
    ),
  ),
  _Verb(
    'stand-in',
    'The devices a new one could stand in for, each with the automations '
        'that would change: omni device stand-in new_lamp',
    'device.replace.offers',
    (a) => {'id': _one(a, 'ID')},
    usageLine: 'ID',
  ),
];
