@Timeout(Duration(seconds: 120))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// Every command the MCP server sends the engine, in order.
class _Recording implements EngineConnection {
  _Recording(this._inner);

  final EngineConnection _inner;
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> handle(
    String command,
    Map<String, Object?> args,
  ) {
    calls.add((command, args));
    return _inner.handle(command, args);
  }

  @override
  Future<Stream<Map<String, Object?>>> events({bool packets = false}) =>
      _inner.events(packets: packets);

  @override
  Future<void> close() async {}
}

/// The tools that send no agent.call, each reviewed: they only read through
/// the engine to build a refusal or an answer, or check the access level
/// themselves before the one write they make.
const _noAgentCall = {
  // Checks the manifest and the setup level itself, then registers with
  // byAgent, so what it drives waits for the user.
  'register_custom_driver_manifest',
  // Reads the device and its driver to tell the user what to run.
  'pair_device',
  // Checks agentPacketsRefusal itself before it listens.
  'sniff_live_packets',
  // Answer with words only.
  'trust_ssh_host_key',
  'generate_mcu_firmware',
};

Map<String, Object?> _body(CallToolResult r) =>
    jsonDecode((r.content.single as TextContent).text) as Map<String, Object?>;

/// A value of the type a schema property asks for.
Object? _sample(String name, Map<String, Object?> schema) {
  if (schema['enum'] case [final first, ...]) return first;
  return switch (schema['type']) {
    'string' => name == 'deviceId' ? 'desk_lamp' : 'x',
    'integer' => 1000,
    'number' => 1,
    'boolean' => false,
    'array' => const <Object?>[],
    'object' => const <String, Object?>{},
    _ => null,
  };
}

/// Arguments for [tool]: every property with a sample value, and once more
/// for each other value of each enum property.
List<Map<String, Object?>> _argsFor(Tool tool) {
  final schema = tool.inputSchema.toJson();
  final props = (schema['properties'] as Map? ?? const {})
      .cast<String, Object?>();
  final base = <String, Object?>{
    for (final MapEntry(:key, :value) in props.entries)
      if (key != 'house') key: ?_sample(key, (value as Map).cast()),
  };
  return [
    base,
    for (final MapEntry(:key, :value) in props.entries)
      if ((value as Map)['enum'] case [_, ...final rest])
        for (final other in rest) {...base, key: other},
  ];
}

void main() {
  late Directory home;
  late OmniEngine engine;
  late _Recording recording;
  late McpClient client;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_mcp_routing');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      tap: PacketTap(),
    );
    await engine.handle('device.add', {
      'id': 'desk_lamp',
      'driver': 'philips_wiz_udp',
      // TEST-NET: nothing answers, nothing on the LAN is sent to.
      'host': '192.0.2.1',
    });
    recording = _Recording(InProcessConnection(engine));
    final toServer = StreamController<List<int>>();
    final toClient = StreamController<List<int>>();
    final mcp = createOmniMcpServerFor(recording);
    await mcp.connect(
      IOStreamTransport(stream: toServer.stream, sink: toClient.sink),
    );
    client = McpClient(
      const Implementation(name: 'test', version: '1'),
      options: const McpClientOptions(capabilities: ClientCapabilities()),
    );
    await client.connect(
      IOStreamTransport(stream: toClient.stream, sink: toServer.sink),
    );
  });

  tearDown(() async {
    await client.close();
    await engine.close();
    await home.delete(recursive: true);
  });

  /// Calls every tool with arguments from its own schema, at [level], and
  /// returns the commands each one sent.
  Future<Map<String, List<(String, Map<String, Object?>)>>> callEveryTool(
    AgentAccess level,
  ) async {
    await engine.handle('agent.access.set', {'access': level.name});
    final tools = (await client.listTools()).tools;
    expect(tools.length, greaterThan(25));
    final sent = <String, List<(String, Map<String, Object?>)>>{};
    for (final tool in tools) {
      for (final args in _argsFor(tool)) {
        recording.calls.clear();
        final r = await client.callTool(
          CallToolRequest(name: tool.name, arguments: args),
        );
        // A tool answers in MCP, as a result or an error, never a crash.
        expect(r.content, isNotEmpty, reason: tool.name);
        (sent[tool.name] ??= []).addAll(recording.calls);
      }
    }
    return sent;
  }

  for (final level in AgentAccess.values) {
    test('at ${level.name} every tool goes through the agent policy', () async {
      final sent = await callEveryTool(level);
      final names = engine.commandNames.toSet();
      final classified = {
        ...agentReadCommands,
        ...agentSetupCommands,
        ...agentUserOnly.keys,
      };
      final bypassing = <String>{};
      for (final MapEntry(key: tool, value: calls) in sent.entries) {
        var viaPolicy = false;
        for (final (command, args) in calls) {
          if (command == 'agent.call') {
            viaPolicy = true;
            final inner = args['command'];
            // omniden_call carries whatever the caller named.
            if (tool == 'omniden_call') continue;
            expect(names, contains(inner), reason: '$tool sends $inner');
            expect(classified, contains(inner), reason: '$tool sends $inner');
            continue;
          }
          // Outside agent.call a tool may only read, apart from the one
          // registration that checks the level itself.
          if (command == 'driver.register') {
            expect(level, AgentAccess.setup, reason: tool);
            expect(args['byAgent'], isTrue, reason: tool);
            continue;
          }
          expect(
            agentReadCommands,
            contains(command),
            reason: '$tool sends $command outside agent.call',
          );
        }
        if (!viaPolicy) bypassing.add(tool);
      }
      expect(bypassing, _noAgentCall);
    });
  }

  test('omniden_call works in the house it is given', () async {
    await engine.handle('agent.access.set', {'access': 'setup'});
    final added = await engine.handle('house.add', {'name': 'Cabin'});
    final cabin = (added['house'] as Map)['id'];
    final r = await client.callTool(
      CallToolRequest(
        name: 'omniden_call',
        arguments: {
          'command': 'room.save',
          'args': {'name': 'Loft'},
          'house': cabin,
        },
      ),
    );
    expect(r.isError, isNot(true), reason: '${_body(r)}');
    final rooms = await engine.handle('room.list', {'house': cabin});
    expect([
      for (final room in rooms['rooms'] as List) (room as Map)['name'],
    ], contains('Loft'));
  });

  test('omniden_call with args that are not an object is an error', () async {
    final r = await client.callTool(
      CallToolRequest(
        name: 'omniden_call',
        arguments: {'command': 'device.list', 'args': 'all'},
      ),
    );
    expect(r.isError, isTrue);
    expect((r.content.single as TextContent).text, contains('args'));
  });

  test('tv_change on a device that is not there says so', () async {
    await engine.handle('agent.access.set', {'access': 'setup'});
    final r = await client.callTool(
      CallToolRequest(
        name: 'tv_change',
        arguments: {'deviceId': 'no_such_tv', 'change': 'remote'},
      ),
    );
    expect(r.isError, isTrue, reason: '${_body(r)}');
    expect((_body(r)['error'] as Map)['type'], 'not_found');
  });
}
