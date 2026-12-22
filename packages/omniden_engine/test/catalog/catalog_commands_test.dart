@TestOn('mac-os || linux')
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show builtInCatalog;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `catalog.list`, `catalog.board` and `catalog.support`: the board
/// catalogue as core commands, from the engine, the `omni catalog` verbs
/// and an agent over MCP at read access.
void main() {
  late Directory home;
  late OmniEngine engine;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_catalog_cmd');
    engine = await OmniEngine.open(
      home: home,
      secrets: secrets,
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  group('the engine', () {
    test('catalog.list gives every board, and narrows by family, simulator '
        'and firmware', () async {
      final all = (await ok('catalog.list'))['boards'] as List;
      expect(all, hasLength(builtInCatalog.boards.length));
      final s3 = all.cast<Map>().singleWhere((b) => b['id'] == 'esp32s3');
      expect(s3['family'], 'esp32');
      expect(s3['simulate'], ['interp']);
      expect(s3['firmware'], isTrue);
      expect(s3['aliases'], contains('esp32-s3'));
      final simulated =
          (await ok('catalog.list', {'simulate': true}))['boards'] as List;
      expect(
        {for (final b in simulated.cast<Map>()) b['id']},
        {
          'uno',
          'nano',
          'pico_w',
          'pico2_w',
          'esp32',
          'esp32s3',
          'esp32c3',
          'esp8266',
          'd1_mini',
        },
      );
      final firmware =
          (await ok('catalog.list', {'firmware': true}))['boards'] as List;
      expect({
        for (final b in firmware.cast<Map>()) b['id'],
      }, containsAll(['esp01', 'esp32s3', 'uno', 'nano', 'pico_w']));
      expect({
        for (final b in firmware.cast<Map>()) b['id'],
      }, isNot(contains('esp32c3')));
      final avr =
          (await ok('catalog.list', {'family': 'avr'}))['boards'] as List;
      expect(avr.cast<Map>().every((b) => b['family'] == 'avr'), isTrue);
      expect(avr, isNotEmpty);
    });

    test('catalog.board gives one board in full, by id or alias', () async {
      final b = (await ok('catalog.board', {'id': 'picow'}))['board'] as Map;
      expect(b['id'], 'pico_w');
      final pins = b['pins'] as Map;
      expect((pins['25'] as Map)['caps'], contains('radio'));
      expect((pins['26'] as Map)['adc'], [1, 0]);
      final s3 = (await ok('catalog.board', {'id': 'esp32s3'}))['board'] as Map;
      expect(((s3['pins'] as Map)['12'] as Map)['analogNoWifi'], isTrue);
      expect(((s3['pins'] as Map)['45'] as Map)['why'], contains('1.8 V'));
      expect((s3['omniFirmware'] as Map)['fqbn'], startsWith('esp32:esp32'));
      expect((s3['header'] as List).first, containsPair('id', 'J1'));
      final missing = await engine.handle('catalog.board', {'id': 'zx81'});
      expect(missing['ok'], isFalse);
      expect('${missing['error']}', contains('there is no board zx81'));
    });

    test('catalog.support answers a board, a pin and every capability, each '
        'refusal with its reason', () async {
      final c3 = await ok('catalog.support', {
        'board': 'esp32c3',
        'capability': 'omni_firmware',
      });
      expect((c3['support'] as Map)['ok'], isFalse);
      expect('${(c3['support'] as Map)['why']}', contains('C3'));
      final adc2 = await ok('catalog.support', {
        'board': 'esp32',
        'capability': 'analog',
        'pin': 4,
      });
      expect(adc2['support'], {
        'ok': false,
        'why': 'GPIO 4 is on ADC2, which reads only while Wi-Fi is off.',
      });
      final off = await ok('catalog.support', {
        'board': 'esp32',
        'capability': 'analog',
        'pin': 4,
        'wifi': false,
      });
      expect(off['support'], {'ok': true});
      final every = await ok('catalog.support', {'board': 'uno'});
      final caps = every['capabilities'] as Map;
      expect(caps['wifi'], {'ok': false, 'why': 'The Uno has no Wi-Fi.'});
      expect(caps['simulate'], {'ok': true});
      expect(caps['omni_firmware'], {'ok': true});
      final pin = await ok('catalog.support', {'board': 'uno', 'pin': 13});
      expect((pin['capabilities'] as Map)['led'], {'ok': true});
    });
  });

  group('omni catalog', () {
    late Directory cliHome;
    setUp(() async {
      cliHome = await Directory.systemTemp.createTemp('omni_catalog_cli');
    });
    tearDown(() => cliHome.delete(recursive: true));

    Future<(int, String)> omni(List<String> args) async {
      final out = StringBuffer();
      final code = await OmniCommandRunner(
        out: out,
        engineFactory: (h, {tap}) => OmniEngine.open(
          home: h,
          secrets: secrets,
          tap: tap,
          mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
        ),
      ).run(['--home', cliHome.path, ...args]);
      return (code, out.toString());
    }

    Map<String, Object?> json(String out) =>
        jsonDecode(out.substring(out.indexOf('{'))) as Map<String, Object?>;

    test('every verb says the command it sends, with help', () {
      final verbs = OmniCommandRunner(out: StringBuffer()).verbCommands;
      expect(verbs['catalog list'], {'catalog.list'});
      expect(verbs['catalog board'], {'catalog.board'});
      expect(verbs['catalog support'], {'catalog.support'});
    });

    test('list, board and support from the command line', () async {
      var (code, out) = await omni(['catalog', 'list', '--family', 'esp8266']);
      expect(code, 0, reason: out);
      final ids = [
        for (final b in (json(out)['boards'] as List).cast<Map>()) b['id'],
      ];
      expect(ids, containsAll(['esp8266', 'd1_mini', 'esp01']));
      (code, out) = await omni(['catalog', 'board', 'esp32s3']);
      expect(code, 0, reason: out);
      expect((json(out)['board'] as Map)['name'], 'ESP32-S3 DevKitC-1');
      (code, out) = await omni([
        'catalog',
        'support',
        'esp32s3',
        '--capability',
        'analog',
        '--pin',
        '12',
        '--wifi-off',
      ]);
      expect(code, 0, reason: out);
      expect(json(out)['support'], {'ok': true});
      (code, out) = await omni(['catalog', 'board', 'zx81']);
      expect(code, 1);
    });
  });

  group('over MCP', () {
    late McpClient client;

    setUp(() async {
      final toServer = StreamController<List<int>>();
      final toClient = StreamController<List<int>>();
      await createOmniMcpServer(engine).connect(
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

    tearDown(() => client.close());

    test(
      'an agent at read access lists, reads and asks the catalogue',
      () async {
        final described = jsonDecode(
          ((await client.callTool(
                    const CallToolRequest(name: 'describe_omniden'),
                  )).content.single
                  as TextContent)
              .text,
        ) as Map<String, Object?>;
        final read = ((described['agentAccess'] as Map)['readCommands'] as List)
            .toSet();
        expect(
          read,
          containsAll(['catalog.list', 'catalog.board', 'catalog.support']),
        );
        final r = await client.callTool(
          const CallToolRequest(
            name: 'omniden_call',
            arguments: {
              'command': 'catalog.support',
              'args': {
                'board': 'esp32s3',
                'capability': 'strapping',
                'pin': 45,
              },
            },
          ),
        );
        expect(r.isError, isNot(true), reason: '${r.content}');
        final body = jsonDecode((r.content.single as TextContent).text) as Map;
        expect(body['ok'], isTrue);
        expect(((body['result'] ?? body) as Map)['support'], {
          'ok': true,
        }, reason: 'GPIO 45 is a strapping GPIO: $body');
      },
    );
  });
}
