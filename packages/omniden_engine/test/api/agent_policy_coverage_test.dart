@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/mcp/tool_words.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';
import '../support/fake_net.dart';

/// Commands with no entry in the agent policy, each with why it needs none.
const _exempt = {
  // The gate itself: it runs the policy for the command it carries, and
  // refuses every other agent.* command, itself included.
  'agent.call',
};

const _light = {
  'schemaVersion': 1,
  'id': 'test_light',
  'name': 'Test light',
  'category': 'light',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power',
      'command': {'set': 'power', 'value': '{{value}}'},
      'stateJsonPath': r'$.power',
    },
  ],
};

void main() {
  late Directory home;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_policy_cover');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      net: FakeNet(),
      speedServer: (_) => FakeSpeedServer(),
    );
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  group('every command in the command table', () {
    test('sits in exactly one agent policy list, or is exempt', () {
      final lists = {
        'read': agentReadCommands,
        'setup': agentSetupCommands,
        'user only': agentUserOnly.keys.toSet(),
      };
      final names = engine.commandNames.toSet();
      // A vacuous table would pass anything.
      expect(names.length, greaterThan(300));
      final unclassified = <String>[];
      final twice = <String>[];
      for (final command in names) {
        if (_exempt.contains(command)) continue;
        final inLists = [
          for (final MapEntry(:key, :value) in lists.entries)
            if (value.contains(command)) key,
        ];
        if (inLists.isEmpty) unclassified.add(command);
        if (inLists.length > 1) twice.add('$command (${inLists.join(', ')})');
      }
      expect(
        unclassified..sort(),
        isEmpty,
        reason:
            'put each in _readCommands, _setupCommands or _userOnly in '
            'agent_policy.dart',
      );
      expect(twice..sort(), isEmpty);
    });

    test('the exempt list names real commands that agents cannot send', () {
      for (final command in _exempt) {
        expect(engine.commandNames, contains(command));
      }
    });

    test('agent.call refuses to carry itself', () async {
      final r = await engine.handle('agent.call', {
        'command': 'agent.call',
        'args': {'command': 'device.list'},
      });
      expect((r['error'] as Map)['type'], 'needs_user');
    });

    test('what only writes or reports for the user stays the user\'s', () {
      for (final command in [
        'device.add',
        'flow.run',
        'hub.start',
        'hub.stop',
        'nfc.scanned',
        'phone.battery',
        'phone.wifi',
        'phone.ble',
        'sensor.wifi',
        'sensor.ble',
        'board.setup',
        'board.periph',
        'board.sleep',
        'tv.files.upload',
        'tv.files.download',
        'tv.files.copy',
        'tv.files.move',
        'tv.files.rename',
        'tv.files.mkdir',
        'android.files.upload',
      ]) {
        expect(
          agentRefusal(command, const {}, AgentAccess.setup),
          contains('for the user only'),
          reason: command,
        );
      }
    });

    test('a TV app is at setup, in the policy and in the tool words', () {
      expect(agentSetupCommands, containsAll(['tv.app', 'android.app']));
      expect(agentLevelOf('tv.app'), 'setup');
      expect(agentLevelOf('tv.files.upload'), 'the user\'s only');
      expect(
        agentRefusal('tv.app', const {'action': 'info'}, AgentAccess.read),
        contains('Set up everything'),
      );
    });
  });

  group('adding a thing again', () {
    Future<Map<String, Object?>> asAgent(
      String command,
      Map<String, Object?> args,
    ) => engine.handle('agent.call', {'command': command, 'args': args});

    setUp(() async {
      await engine.handle('driver.register', {'manifest': _light});
      await engine.handle('device.add', {
        'id': 'lamp',
        'name': 'Desk lamp',
        'driver': 'test_light',
      });
      await engine.handle('agent.access.set', {'access': 'setup'});
    });

    test('over one the user has is refused to an agent', () async {
      final r = await asAgent('thing.add', {
        'driver': 'test_light',
        'id': 'lamp',
        'name': 'Not the lamp',
        'replace': true,
      });
      expect((r['error'] as Map?)?['type'], 'needs_user', reason: '$r');
      final lamp = await engine.handle('device.get', {'id': 'lamp'});
      expect((lamp['device'] as Map)['name'], 'Desk lamp');
    });

    test('a new thing still adds at setup', () async {
      final r = await asAgent('thing.add', {
        'driver': 'test_light',
        'name': 'Hall lamp',
      });
      expect(r['ok'], isTrue, reason: '$r');
    });
  });
}
