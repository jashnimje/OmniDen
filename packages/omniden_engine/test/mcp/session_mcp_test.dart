@Timeout(Duration(seconds: 120))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

Map<String, Object?> _body(CallToolResult r) =>
    jsonDecode((r.content.single as TextContent).text) as Map<String, Object?>;

/// Sessions through MCP, at the read access an agent has by default: it can
/// open and drive simulator sessions, within its budgets, and never a real
/// board.
void main() {
  late Directory home;
  late OmniEngine engine;
  late McpClient client;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_session_mcp');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
    final toServer = StreamController<List<int>>();
    final toClient = StreamController<List<int>>();
    await createOmniMcpServer(
      engine,
    ).connect(IOStreamTransport(stream: toServer.stream, sink: toClient.sink));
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

  Future<CallToolResult> omniden(
    String command, [
    Map<String, Object?> args = const {},
  ]) => client.callTool(
    CallToolRequest(
      name: 'omniden_call',
      arguments: {'command': command, 'args': args},
    ),
  );

  test('describe_omniden lists every session command at read', () async {
    final r = _body(
      await client.callTool(const CallToolRequest(name: 'describe_omniden')),
    );
    final read = ((r['agentAccess'] as Map)['readCommands'] as List).toSet();
    expect(read, containsAll(SessionCommand.all));
  });

  test(
    'an agent opens, runs, presses and closes a simulator session',
    () async {
      final opened = await omniden(SessionCommand.open, {'lesson': 'uno-06'});
      expect(opened.isError, isNot(true), reason: '${opened.content}');
      final s = _body(opened)['session'] as Map;
      expect(s['owner'], sessionByAgent);
      expect(s['target'], SessionTarget.chip);
      final id = '${s['id']}';
      final events = <Map<String, Object?>>[];
      final sub = engine.events.listen(events.add);
      addTearDown(sub.cancel);
      for (final (command, args) in [
        (SessionCommand.run, {'session': id}),
        (SessionCommand.input, {'session': id, 'part': 'btn'}),
        (SessionCommand.pause, {'session': id}),
        (SessionCommand.step, {'session': id, 'count': 2}),
        (SessionCommand.serialWrite, {'session': id, 'text': 'x'}),
        (SessionCommand.reset, {'session': id}),
      ]) {
        final r = await omniden(command, args);
        expect(r.isError, isNot(true), reason: '$command: ${r.content}');
      }
      final list = _body(await omniden(SessionCommand.list));
      expect(
        [for (final s in list['sessions'] as List) (s as Map)['id']],
        [id],
      );
      final closed = await omniden(SessionCommand.close, {'session': id});
      expect(_body(closed)['closed'], id);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        events.where(
          (e) => e['event'] == sessionEventName && e['session'] == id,
        ),
        isNotEmpty,
      );
    },
  );

  test('a batch run from an agent keeps the short budget', () async {
    final watch = Stopwatch()..start();
    final r = await omniden(SessionCommand.runFor, {
      'circuit': 'format: 1\nboard: uno\nparts: []\nnets: []\n',
      'sketch':
          'void setup() { pinMode(9, OUTPUT); }\n'
          'void loop() { digitalWrite(9, HIGH); digitalWrite(9, LOW); }\n',
      'ms': simRunMaxMs,
      simWallArg: 600000,
    });
    expect(r.isError, isTrue);
    expect((r.content.first as TextContent).text, contains('timeout'));
    expect(watch.elapsed, lessThan(agentSimRunWall * 2));
    final ok = _body(
      await omniden(SessionCommand.runFor, {'lesson': 'uno-01'}),
    );
    expect(ok['target'], SessionTarget.chip);
    expect(ok['serial'], isA<String>());
  });

  test('a real board as a target is the user\'s at every level', () async {
    await engine.handle('agent.access.set', {'access': 'setup'});
    for (final args in [
      {'lesson': 'uno-01', 'target': 'board:/dev/ttyUSB0'},
      {'lesson': 'uno-01', 'port': '/dev/ttyUSB0'},
    ]) {
      final r = await omniden(SessionCommand.open, args);
      expect(r.isError, isTrue);
      final text = (r.content.first as TextContent).text;
      expect(text, contains('needs_user'));
      expect(text, contains('real board'));
    }
  });

  test('an agent may hold two sessions', () async {
    for (var i = 0; i < agentSessionLimit; i++) {
      final r = await omniden(SessionCommand.open, {'lesson': 'uno-01'});
      expect(r.isError, isNot(true));
    }
    final third = await omniden(SessionCommand.open, {'lesson': 'uno-01'});
    expect(third.isError, isTrue);
    expect(
      (third.content.first as TextContent).text,
      contains('session.close'),
    );
    // The user is not held to it.
    final mine = await engine.handle(SessionCommand.open, {'lesson': 'uno-01'});
    expect(mine['ok'], isTrue);
  });
}
