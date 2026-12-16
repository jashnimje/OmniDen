import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_engine/omniden_engine.dart';

/// The app's half of the command contract, read from its own sources: every
/// command it names is one the engine's command table has, and every event
/// it listens for is one the engine sends. A command renamed or removed in
/// the engine fails here, not on a phone.
///
/// The names are read as text, the way the CLI parity guard reads them, so
/// the check sees every screen and not only the calls classes.

/// A dotted name in a `const`, such as `static const deviceList =
/// 'device.list'`, with the constant's own name.
final _constant = RegExp(
  r"""(?:static\s+)?const\s+(\w+)\s*=\s*'([a-z][\w]*(?:\.\w+)+)'\s*;""",
);

/// A dotted name passed straight to a call, such as `_call('link.options',
/// ...)` or `callEngine(ref, 'sim.list', ...)`.
final _literalCall = RegExp(
  r"""(?:\bcall|\b_call|\bcallEngine\(\s*ref\s*,|\b_send|\bedit|\b_run)\(\s*'([a-z][\w]*(?:\.\w+)+)'""",
);

/// Dotted constants that are not engine commands, each with what it is.
/// An event the app listens for is checked against the engine's events
/// instead.
const _notCommands = {
  // The app's own names, never sent to the engine.
  'app.hub.link': 'the hub link status a phone asks its own hub client',
  'app.hub.reconnect': 'the phone telling its own hub client to reconnect',
  'link.packets': 'the packet tap between the app and its engine service',
  'omniden.automation': 'the kind written into a shared automation file',
  'omniden.template': 'the kind written into a shared template file',
  'samples.json': 'a file name',
  'wiz_share.json': 'a file name',
};

/// Events the app raises for itself, so the engine never sends them.
const _appEvents = {
  'hub.link': 'the phone\'s hub client says whether the hub answers',
  'service.stopped': 'the engine service says it stopped, from Android',
};

List<File> _dartFiles(String dir) => [
  for (final f in Directory(dir).listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart')) f,
];

/// Every dotted name the engine's sources quote, which holds every event
/// it sends: an event is a literal or a constant there.
Set<String> _engineQuoted() {
  final quoted = RegExp(r"""'([a-z][\w]*(?:\.\w+)+)'""");
  return {
    for (final f in _dartFiles('../omniden_engine/lib'))
      for (final m in quoted.allMatches(f.readAsStringSync())) m.group(1)!,
  };
}

void main() {
  late Set<String> engineCommands;

  setUpAll(() async {
    final home = Directory.systemTemp.createTempSync('omni_contract');
    final engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
    );
    engineCommands = engine.commandNames.toSet();
    await engine.close();
    home.deleteSync(recursive: true);
  });

  ({Map<String, Set<String>> constants, Map<String, Set<String>> literals})
  appNames() {
    final constants = <String, Set<String>>{};
    final literals = <String, Set<String>>{};
    for (final f in _dartFiles('lib')) {
      final text = f.readAsStringSync();
      final path = f.path.substring('lib/'.length);
      for (final m in _constant.allMatches(text)) {
        (constants[m.group(2)!] ??= {}).add('$path ${m.group(1)}');
      }
      for (final m in _literalCall.allMatches(text)) {
        (literals[m.group(1)!] ??= {}).add(path);
      }
    }
    return (constants: constants, literals: literals);
  }

  test('every command the app calls by name is in the engine', () {
    final literals = appNames().literals;
    expect(literals.length, greaterThan(10), reason: 'the sources were read');
    expect({
      for (final e in literals.entries)
        if (!engineCommands.contains(e.key)) e.key: e.value,
    }, isEmpty);
  });

  test('every dotted constant is an engine command, an event the engine '
      'sends, or named here', () {
    final constants = appNames().constants;
    expect(constants.length, greaterThan(300), reason: 'the sources were read');
    final quoted = _engineQuoted();
    final unknown = <String, Set<String>>{};
    for (final MapEntry(key: name, value: where) in constants.entries) {
      if (engineCommands.contains(name) || _notCommands.containsKey(name)) {
        continue;
      }
      if (_appEvents.containsKey(name)) continue;
      // Not a command: then an event, which the engine must send.
      if (!quoted.contains(name)) unknown[name] = where;
    }
    expect(
      unknown,
      isEmpty,
      reason:
          'each is neither a command the engine has nor an event it sends. '
          'Rename it to match the engine, or list it with what it is',
    );
  });

  test('the names listed here are still used, and are not commands', () {
    final constants = appNames().constants;
    for (final name in {..._notCommands.keys, ..._appEvents.keys}) {
      expect(constants, contains(name), reason: '$name is not named any more');
      expect(engineCommands, isNot(contains(name)), reason: name);
    }
  });

  test('a renamed command is caught', () {
    // The check above is only as good as its reading of the sources.
    const line = "static const deviceList = 'device.listed';";
    final m = _constant.firstMatch(line)!;
    expect(m.group(2), 'device.listed');
    expect(engineCommands, isNot(contains(m.group(2))));
    expect(engineCommands, contains('device.list'));
    final call = _literalCall.firstMatch(
      "await _call('link.options', {'id': id});",
    )!;
    expect(call.group(1), 'link.options');
  });
}
