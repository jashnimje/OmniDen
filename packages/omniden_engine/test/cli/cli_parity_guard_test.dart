import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/cli/api_verb.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';
import '../support/fake_net.dart';

/// The commands the app sends that need no verb of their own, each with
/// why. Anything else the app sends must be a CLI verb, so everything the
/// app does can be done from the CLI. `omni call` still sends these.
const _exempt = {
  // The phone's engine service says it is up and counted as connected.
  'phone.ready': 'only the phone itself says it is connected',
  // The phone answers an action the engine asked it to run.
  'phone.actionDone': 'only the phone that was asked answers for itself',
  // The phone reports its own IR blaster when its engine service starts.
  'phone.ir': 'only the phone itself says what hardware it has',
  // The app copied the daily backup into a folder only it can write to.
  'backup.auto.copied': 'only the app knows whether its copy worked',
  // The search bar sends whatever command.interpret returns, which runs an
  // automation with flow.run. omni interpret reads the same words, and
  // omni flow run runs the automation through automation.run.
  'flow.run': 'the search bar runs what command.interpret returns',
};

/// The app's sources. Every Dart file is read, not only the calls classes,
/// because a screen can name a command itself (the TV mirror page keeps its
/// own command names).
const _appLib = '../omniden_app/lib';

/// A quoted dotted name, in single or double quotes.
final _quoted = RegExp(r'''(['"])([a-z][a-zA-Z0-9_]*(?:\.[a-zA-Z0-9_]+)+)\1''');

List<File> _appFiles() => [
  for (final f in Directory(_appLib).listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart')) f,
];

/// Every quoted name in the app's sources that is a command the engine
/// handles, such as a calls class's `static const deviceList =
/// 'device.list'` or an inline `_call('link.options', ...)`, with the file
/// it is in. The files are read as text, so the engine never depends on
/// the app, and an event the app listens to is no command.
Map<String, String> _appCommands(Set<String> engineCommands) => {
  for (final file in _appFiles())
    for (final m in _quoted.allMatches(file.readAsStringSync()))
      if (engineCommands.contains(m.group(2)))
        m.group(2)!: file.path.substring(_appLib.length + 1),
};

/// Every quoted command name in the CLI's own sources.
Set<String> _namedInCli() {
  final quoted = RegExp(r"'([a-z][a-zA-Z0-9_]*(?:\.[a-zA-Z0-9_]+)+)'");
  return {
    for (final file in Directory('lib/src/cli').listSync().whereType<File>())
      for (final m in quoted.allMatches(file.readAsStringSync())) m.group(1)!,
  };
}

void main() {
  late Directory home;
  late Set<String> engineCommands;
  final runner = OmniCommandRunner(out: StringBuffer());
  final verbs = runner.verbCommands;
  final sent = {for (final commands in verbs.values) ...commands};

  setUpAll(() async {
    home = await Directory.systemTemp.createTemp('omni_parity_guard');
    final engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      net: FakeNet(),
    );
    engineCommands = engine.commandNames.toSet();
    await engine.close();
  });

  tearDownAll(() => home.delete(recursive: true));

  test('every verb says which commands it sends', () {
    expect([
      for (final MapEntry(:key, :value) in leafVerbs(runner.commands).entries)
        if (value is! ApiVerb) key,
    ], isEmpty);
    expect(verbs['device invoke'], {'device.invoke'});
    expect(verbs['energy price'], {'energy.price', 'energy.price.set'});
    expect(verbs['call'], isEmpty, reason: 'it sends anything');
  });

  test('every command the app sends has a verb, or is exempt', () {
    final app = _appCommands(engineCommands);
    expect(app.length, greaterThan(300), reason: 'the app sources were read');
    final missing = {
      for (final MapEntry(:key, :value) in app.entries)
        if (!sent.contains(key) && !_exempt.containsKey(key)) key: value,
    };
    expect(missing, isEmpty, reason: 'add a verb, or exempt it with why');
  });

  test('the app is read in full, in both quote styles', () {
    final app = _appCommands(engineCommands);
    // Named outside lib/api, by the TV mirror page.
    expect(app['tv.mirror.status'], 'ui/tv/tv_mirror.dart');
    // Named by the phone's inputs, outside the calls classes.
    expect(app['phone.ready'], 'service/phone_actions.dart');
    final line = 'call("device.list") and call(\'room.list\')';
    expect(
      [for (final m in _quoted.allMatches(line)) m.group(2)],
      ['device.list', 'room.list'],
    );
  });

  test('the app builds no command name from parts', () {
    // A name like 'tv.$verb' would be sent without the guard seeing it.
    final groups = {for (final c in engineCommands) c.split('.').first};
    final built = RegExp(r'''['"]([a-z][a-zA-Z0-9_]*)\.\$''');
    final found = [
      for (final file in _appFiles())
        for (final m in built.allMatches(file.readAsStringSync()))
          if (groups.contains(m.group(1)))
            '${file.path.substring(_appLib.length + 1)}: ${m.group(0)}',
    ];
    expect(found, isEmpty, reason: 'name the whole command in a calls class');
  });

  test('the exempt list holds only commands the app sends with no verb', () {
    final app = _appCommands(engineCommands);
    for (final command in _exempt.keys) {
      expect(app, contains(command), reason: '$command is not sent');
      expect(sent, isNot(contains(command)), reason: '$command has a verb');
    }
  });

  test('every command the CLI names is one a verb says it sends', () {
    final named = _namedInCli().intersection(engineCommands);
    expect(named.difference(sent), isEmpty);
    expect(
      sent.difference(engineCommands),
      isEmpty,
      reason:
          'a verb names a '
          'command the engine does not have',
    );
  });
}
