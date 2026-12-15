import 'dart:async';
import 'dart:convert';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import 'api_verb.dart';
import 'omni_command_runner.dart';
import 'one_shot.dart';

const _remoteUsage = '''
omni remote ID info                   (its keys, and which route it takes)
omni remote ID state                  (power, the app on screen, the volume)
omni remote ID key KEY [--long]       (up, ok, back, home, volume_up, ...)
omni remote ID text TEXT [--enter]    (types into the box in focus)
omni remote ID apps
omni remote ID launch APP
omni remote ID link URL
omni remote ID inputs
omni remote ID input INPUT
omni remote ID power on|off
omni remote ID pair                   (reads the code the TV shows from stdin)
omni remote ID adb [--port N]         (an Android TV paired with its code
                                       also takes ADB: Allow on the TV)''';

/// `omni remote ID VERB ...`: one remote for every TV, whatever it speaks.
/// Each verb sends one `remote.*` command, and the engine picks the route.
class RemoteCommand extends Command<int> implements ApiVerb {
  @override
  Iterable<String> get apiCommands => const [
    'remote.info',
    'remote.state',
    'remote.key',
    'remote.text',
    'remote.apps',
    'remote.launch',
    'remote.inputs',
    'remote.input',
    'remote.power',
    'remote.pair',
    'remote.adb',
  ];

  @override
  String get name => 'remote';

  @override
  String get description =>
      'Drive a TV like its remote: keys, typing, apps, inputs, power and '
      'state, pairing with the code on screen, and adding ADB to an Android '
      'TV paired that way: omni remote lounge_tv key home';

  @override
  String get invocation => _remoteUsage;

  @override
  final ArgParser argParser = ArgParser.allowAnything();

  OmniCommandRunner get omni => runner! as OmniCommandRunner;

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length < 2) throw UsageException('needs ID and a verb', usage);
    final id = rest[0];
    final verb = rest[1];
    final words = rest.sublist(2);
    if (verb == 'pair') {
      if (words.isNotEmpty) throw UsageException('pair takes no words', usage);
      return _pair(id);
    }
    final (command, args) = _request(id, verb, words);
    return _send(command, args);
  }

  (String, Map<String, Object?>) _request(
    String id,
    String verb,
    List<String> words,
  ) {
    final flags = {
      for (final w in words)
        if (w.startsWith('--')) w,
    };
    final plain = [
      for (final w in words)
        if (!w.startsWith('--')) w,
    ];
    String one(String what) {
      if (plain.length != 1) throw UsageException('needs $what', usage);
      return plain.single;
    }

    void only(Set<String> allowed) {
      final unknown = flags.difference(allowed);
      if (unknown.isNotEmpty) {
        throw UsageException(
          '$verb does not take ${unknown.join(', ')}',
          usage,
        );
      }
    }

    switch (verb) {
      case 'info' || 'state' || 'apps' || 'inputs':
        only(const {});
        if (plain.isNotEmpty) throw UsageException('takes no words', usage);
        return ('remote.$verb', {'id': id});
      case 'key':
        only(const {'--long'});
        return (
          'remote.key',
          {
            'id': id,
            'key': one('KEY'),
            if (flags.contains('--long')) 'longPress': true,
          },
        );
      case 'text':
        only(const {'--enter'});
        if (plain.isEmpty) throw UsageException('needs TEXT', usage);
        return (
          'remote.text',
          {
            'id': id,
            'text': plain.join(' '),
            if (flags.contains('--enter')) 'enter': true,
          },
        );
      case 'launch':
        only(const {});
        return ('remote.launch', {'id': id, 'app': one('APP')});
      case 'link':
        only(const {});
        return ('remote.launch', {'id': id, 'link': one('URL')});
      case 'input':
        only(const {});
        return ('remote.input', {'id': id, 'input': one('INPUT')});
      case 'power':
        only(const {});
        final how = one('on or off');
        if (how != 'on' && how != 'off') {
          throw UsageException('power is on or off', usage);
        }
        return ('remote.power', {'id': id, 'on': how == 'on'});
      case 'adb':
        return ('remote.adb', {'id': id, ..._port(words)});
      default:
        throw UsageException('unknown verb $verb', usage);
    }
  }

  Map<String, Object?> _port(List<String> words) {
    if (words.isEmpty) return const {};
    final port = words.length == 2 && words.first == '--port'
        ? int.tryParse(words[1])
        : null;
    if (port == null) throw UsageException('adb takes only --port N', usage);
    return {'port': port};
  }

  /// Makes the TV show its code, then reads the code from stdin, so it
  /// never sits in the shell history or the process list.
  Future<int> _pair(String id) async {
    final engine = await omni.connect();
    try {
      final started = await engine.handle('remote.pair', {'id': id});
      if (started['ok'] != true || started['needsCode'] != true) {
        omni.out.writeln(const JsonEncoder.withIndent('  ').convert(started));
        return started['ok'] == true ? 0 : 1;
      }
      omni.out.write('Code the TV shows: ');
      final String code;
      try {
        code =
            (await const LineSplitter()
                    .bind(utf8.decoder.bind(omni.input))
                    .first)
                .trim();
      } on StateError {
        throw UsageException('no pairing code on stdin', usage);
      }
      omni.out.writeln();
      final result = await engine.handle('remote.pair', {
        'id': id,
        'code': code,
      });
      omni.out.writeln(const JsonEncoder.withIndent('  ').convert(result));
      return result['ok'] == true ? 0 : 1;
    } finally {
      await closeOneShot(engine);
    }
  }

  Future<int> _send(String command, Map<String, Object?> args) async {
    final engine = await omni.connect();
    try {
      final result = await engine.handle(command, args);
      omni.out.writeln(const JsonEncoder.withIndent('  ').convert(result));
      return result['ok'] == true ? 0 : 1;
    } finally {
      await closeOneShot(engine);
    }
  }
}
