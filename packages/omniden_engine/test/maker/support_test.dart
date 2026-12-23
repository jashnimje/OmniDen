@TestOn('mac-os || linux')
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `catalog.support` at its three layers: the board, the target and the
/// device in hand, each refusing with its own reason, and the intersection
/// naming the first that says no. The same answer reaches `session.open`,
/// `learn.flash`, the `omni catalog support` verb and an agent over MCP.
void main() {
  MakerSupport on(AppPlatform p) => MakerSupport(device: DeviceInHand(p));
  final mac = on(AppPlatform.macos);

  void no(LayeredSupport s, SupportLayer layer, String says, {String? reason}) {
    expect(s.ok, isFalse, reason: reason);
    expect(s.layer, layer, reason: '$reason: $s');
    expect(s.why, contains(says), reason: reason);
  }

  group('the board layer', () {
    test('refuses what the board file does not have', () {
      no(
        mac.answer('uno', MakerCap.wifi),
        SupportLayer.board,
        'The Uno has no Wi-Fi.',
      );
      no(
        mac.answer('uno', MakerCap.touch),
        SupportLayer.board,
        'The Uno has no touch pins.',
      );
      no(
        mac.answer('uno', MakerCap.mqtt),
        SupportLayer.board,
        'MQTT needs Wi-Fi or Ethernet, and the Uno has neither.',
      );
      expect(mac.answer('esp32', MakerCap.touch).ok, isTrue);
      expect(mac.answer('esp32', MakerCap.dac).ok, isTrue);
      expect(mac.answer('esp32', MakerCap.http).ok, isTrue);
    });

    test('a simulator target needs the board\'s path to it ready', () {
      no(
        mac.answer('esp32', MakerCap.pause, target: TargetKind.simChip),
        SupportLayer.board,
        'has no chip model yet, so sim.chip cannot run it',
      );
      no(
        mac.answer('stm32_nucleo_f401re', MakerCap.pause),
        SupportLayer.board,
        'The simulator has no STM32F401 board yet.',
      );
      expect(
        mac.answer('esp32', MakerCap.pause, target: TargetKind.simInterp).ok,
        isTrue,
      );
    });

    test('flashing needs a method Omni Den writes itself', () {
      no(
        mac.answer('stm32_nucleo_f401re', MakerCap.flash),
        SupportLayer.board,
        'which Omni Den has no flasher for yet',
      );
      expect(builtInCatalog.board('uno').omniFlash.single.method, 'stk500');
      expect(builtInCatalog.board('esp32').omniFlash.single.method, 'esp_rom');
      expect(
        {for (final m in builtInCatalog.board('pico_w').omniFlash) m.method},
        {'uf2'},
      );
    });

    test('debugging needs an SWD or JTAG port', () {
      no(
        mac.answer('uno', MakerCap.debug, target: TargetKind.probe),
        SupportLayer.board,
        'The Uno has no SWD or JTAG debug port.',
      );
    });
  });

  group('the target layer', () {
    test('sim.interp steps by ms, not by instruction', () {
      no(
        mac.answer(
          'esp32',
          MakerCap.stepInstruction,
          target: TargetKind.simInterp,
        ),
        SupportLayer.target,
        'The interpreter runs your source, not instructions. Step by ms.',
      );
      expect(
        mac
            .answer('uno', MakerCap.stepInstruction, target: TargetKind.simChip)
            .ok,
        isTrue,
      );
      expect(
        mac.answer('uno', MakerCap.stepMs, target: TargetKind.simInterp).ok,
        isTrue,
      );
    });

    test('the simulators have no I2S or CAN, and flash no board', () {
      for (final t in [TargetKind.simChip, TargetKind.simInterp]) {
        expect(targetRefusal(t, MakerCap.i2s), contains('no I2S model'));
        expect(targetRefusal(t, MakerCap.can), contains('no CAN model'));
        expect(targetRefusal(t, MakerCap.flash), contains('real board'));
      }
      expect(
        targetRefusal(TargetKind.simChip, MakerCap.wifi),
        contains('radio'),
      );
      expect(targetRefusal(TargetKind.simInterp, MakerCap.wifi), isNull);
      no(
        mac.answer('esp32', MakerCap.build, target: TargetKind.simInterp),
        SupportLayer.target,
        'needs no build',
      );
    });

    test('a real board runs at full speed and works no part for you', () {
      no(
        mac.answer('uno', MakerCap.pause, target: TargetKind.board),
        SupportLayer.target,
        'Pause needs the simulator. On the real board the program runs at '
        'full speed.',
      );
      no(
        mac.answer('uno', MakerCap.inputPress, target: TargetKind.board),
        SupportLayer.target,
        'work the real part',
      );
      no(
        mac.answer('esp32', MakerCap.debug, target: TargetKind.board),
        SupportLayer.target,
        'needs a debug probe',
      );
      for (final c in [
        MakerCap.run,
        MakerCap.reset,
        MakerCap.serialMonitor,
        MakerCap.flash,
        MakerCap.wifi,
      ]) {
        expect(
          mac.answer('esp32', c, target: TargetKind.board).ok,
          isTrue,
          reason: c.wire,
        );
      }
    });

    test('a probe pauses and steps by instruction, as it is declared', () {
      expect(targetRefusal(TargetKind.probe, MakerCap.pause), isNull);
      expect(targetRefusal(TargetKind.probe, MakerCap.stepInstruction), isNull);
      expect(targetRefusal(TargetKind.probe, MakerCap.debug), isNull);
      expect(
        targetRefusal(TargetKind.probe, MakerCap.stepMs),
        contains('own speed'),
      );
    });

    test('target ids parse with their ports', () {
      expect(TargetKind.parse('sim.chip'), TargetKind.simChip);
      expect(TargetKind.parse('board:usb:1a86:7523'), TargetKind.board);
      expect(TargetKind.parse('probe:debugprobe'), TargetKind.probe);
      expect(TargetKind.parse('sim.chip:x'), isNull);
      expect(TargetKind.parse('cloud'), isNull);
    });
  });

  group('the device layer', () {
    test('USB serial: an iPhone goes through a hub, a Mac has its own', () {
      no(
        on(AppPlatform.ios)
            .answer('uno', MakerCap.serialMonitor, target: TargetKind.board),
        SupportLayer.device,
        'This iPhone has no USB serial of its own. Plug the board into a hub '
        'computer',
      );
      no(
        on(AppPlatform.ios).answer('uno', MakerCap.flash),
        SupportLayer.device,
        'This iPhone has no USB serial',
      );
      no(
        on(AppPlatform.windows).answer('esp32', MakerCap.flash),
        SupportLayer.device,
        'This Windows computer has no USB serial',
      );
      expect(mac.answer('uno', MakerCap.flash).ok, isTrue);
      expect(on(AppPlatform.android).answer('uno', MakerCap.flash).ok, isTrue);
    });

    test('a BOOTSEL drive: an Android device writes it, a Mac not yet', () {
      expect(
        on(AppPlatform.android).answer('pico_w', MakerCap.flash).ok,
        isTrue,
      );
      no(
        mac.answer('pico_w', MakerCap.flash),
        SupportLayer.device,
        'This Mac has no BOOTSEL drive writer yet.',
      );
    });

    test('a compiler: a computer has one, a phone not yet', () {
      expect(mac.answer('esp32', MakerCap.build).ok, isTrue);
      no(
        on(AppPlatform.android).answer('esp32', MakerCap.build),
        SupportLayer.device,
        'This Android device has no compiler yet.',
      );
    });

    test('the simulator runs on every device', () {
      for (final p in AppPlatform.values) {
        expect(
          on(p).answer('uno', MakerCap.run, target: TargetKind.simChip).ok,
          isTrue,
          reason: p.label,
        );
      }
    });

    test('debugging through a probe is not built on any device', () {
      for (final p in AppPlatform.values) {
        no(
          on(p).answer('esp32', MakerCap.debug, target: TargetKind.probe),
          SupportLayer.device,
          'has no debug probe support yet',
          reason: p.label,
        );
      }
    });
  });

  group('the intersection', () {
    test('names the first layer that says no: board, then target, then '
        'device', () {
      // The board and the target both refuse Wi-Fi on an Uno's chip model.
      no(
        mac.answer('uno', MakerCap.wifi, target: TargetKind.simChip),
        SupportLayer.board,
        'Wi-Fi',
      );
      // The target and the device both refuse pausing an iPhone's board.
      no(
        on(AppPlatform.ios)
            .answer('uno', MakerCap.pause, target: TargetKind.board),
        SupportLayer.target,
        'Pause needs the simulator',
      );
      // The board and the device both refuse flashing an STM32 on an iPhone.
      no(
        on(AppPlatform.ios).answer('stm32_nucleo_f401re', MakerCap.flash),
        SupportLayer.board,
        'no flasher',
      );
    });

    test('every capability, board, target and device has an answer, each '
        'no in one plain line', () {
      final targets = [null, ...TargetKind.values];
      for (final p in AppPlatform.values) {
        final s = on(p);
        for (final b in builtInCatalog.boards) {
          for (final t in targets) {
            for (final e in s.answers(b.id, target: t).entries) {
              final a = e.value;
              final where = '${p.label} ${b.id} ${t?.wire} ${e.key}';
              if (a.ok) {
                expect(a.why, isNull, reason: where);
                continue;
              }
              final why = a.why!;
              expect(why, isNotEmpty, reason: where);
              expect(why.contains('\n'), isFalse, reason: where);
              expect(why, isNot(contains('\u2014')), reason: where);
              expect(
                why,
                isNot(matches(RegExp('[\u2190-\u21ff]'))),
                reason: where,
              );
              expect(
                why,
                isNot(contains('There is no capability')),
                reason: where,
              );
            }
          }
        }
      }
    });

    test('a session\'s controls are the run, input, serial and network '
        'steps', () {
      expect(
        [for (final c in MakerCap.session) c.wire],
        containsAll([
          'run',
          'pause',
          'step_instruction',
          'input_press',
          'serial_monitor',
          'wifi',
          'ble',
        ]),
      );
      expect([
        for (final c in MakerCap.session) c.wire,
      ], isNot(contains('flash')));
    });
  });

  group('through the engine', () {
    late Directory home;
    late OmniEngine engine;
    final secrets = InMemorySecretStore();

    Future<OmniEngine> open(AppPlatform device) => OmniEngine.open(
      home: home,
      secrets: secrets,
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      device: device,
    );

    setUp(() async {
      home = await Directory.systemTemp.createTemp('omni_support');
      engine = await open(AppPlatform.ios);
    });

    tearDown(() async {
      await engine.close();
      await home.delete(recursive: true);
    });

    Future<Map<String, Object?>> ok(Map<String, Object?> args) async {
      final r = await engine.handle('catalog.support', args);
      expect(r['ok'], isTrue, reason: '$r');
      return r;
    }

    test('one capability, with the target and the device it was asked '
        'for', () async {
      final r = await ok({
        'board': 'esp32',
        'target': 'sim.interp',
        'capability': 'step_instruction',
      });
      expect(r['support'], {
        'ok': false,
        'why':
            'The interpreter runs your source, not instructions. Step by '
            'ms.',
        'layer': 'target',
      });
      expect(r['target'], {'kind': 'sim.interp', 'fidelity': 'source'});
      expect(r['device'], 'iOS');
    });

    test('a screen\'s whole set in one call', () async {
      final r = await ok({
        'board': 'uno',
        'target': 'board:usb:2341:0043',
        'capabilities': ['run', 'pause', 'serial_monitor', 'wifi'],
      });
      final s = r['support'] as Map;
      expect(s.keys, ['run', 'pause', 'serial_monitor', 'wifi']);
      expect((s['run'] as Map)['layer'], 'device');
      expect((s['pause'] as Map)['layer'], 'target');
      expect((s['serial_monitor'] as Map)['why'], contains('iPhone'));
      expect((s['wifi'] as Map)['layer'], 'board');
      final every = await ok({'board': 'uno', 'target': 'sim.chip'});
      expect((every['support'] as Map).keys, [
        for (final c in MakerCap.values) c.wire,
      ]);
    });

    test('each pin\'s answers in one call', () async {
      final r = await ok({
        'board': 'esp32',
        'pins': [4, 6, 25],
        'capabilities': ['touch', 'dac', 'digital'],
      });
      final pins = r['pins'] as Map;
      expect((pins['4'] as Map)['touch'], {'ok': true});
      expect(((pins['4'] as Map)['dac'] as Map)['ok'], isFalse);
      expect((pins['25'] as Map)['dac'], {'ok': true});
      expect(
        ((pins['6'] as Map)['digital'] as Map)['why'],
        contains('kept for the board'),
      );
      final all = await ok({
        'board': 'uno',
        'pins': 'all',
        'capabilities': ['touch'],
      });
      expect(
        (all['pins'] as Map).values.every(
          (p) => ((p as Map)['touch'] as Map)['ok'] == false,
        ),
        isTrue,
      );
    });

    test('refuses a target or a capability it does not know', () async {
      final bad = await engine.handle('catalog.support', {
        'board': 'uno',
        'target': 'cloud',
        'capability': 'run',
      });
      expect(bad['ok'], isFalse);
      expect('${(bad['error'] as Map)['message']}', contains('sim.chip'));
      final cap = await engine.handle('catalog.support', {
        'board': 'uno',
        'capabilities': ['run', 'teleport'],
      });
      expect(cap['ok'], isFalse);
      expect(
        '${(cap['error'] as Map)['message']}',
        contains('no maker capability teleport'),
      );
    });

    test('session.open answers its controls from the same layers', () async {
      final r = await engine.handle('session.open', {'lesson': 'esp32-01'});
      expect(r['ok'], isTrue, reason: '$r');
      final s = r['session'] as Map;
      final caps = {
        for (final c in s['capabilities'] as List) (c as Map)['name']: c,
      };
      expect(caps['step_instruction'], {
        'name': 'step_instruction',
        'ok': false,
        'why':
            'The interpreter runs your source, not instructions. Step by '
            'ms.',
        'layer': 'target',
      });
      expect((caps['wifi'] as Map)['ok'], isTrue);
      await engine.handle('session.close', {'session': s['id']});
      final uno = await engine.handle('session.open', {'lesson': 'uno-01'});
      final unoCaps = {
        for (final c in (uno['session'] as Map)['capabilities'] as List)
          (c as Map)['name']: c,
      };
      expect((unoCaps['step_instruction'] as Map)['ok'], isTrue);
      expect((unoCaps['wifi'] as Map)['layer'], 'board');
      await engine.handle('session.close', {
        'session': (uno['session'] as Map)['id'],
      });
    });

    test('a lesson\'s Build step: the device, then the lesson\'s own '
        'program', () async {
      final ios = await engine.handle('learn.show', {'id': 'uno-06'});
      expect(((ios['lesson'] as Map)['install'] as Map)['layer'], 'device');
      final refused = await engine.handle('learn.flash', {
        'id': 'uno-06',
        'port': 'usb:2341:0043',
      });
      expect(refused['ok'], isFalse);
      expect((refused['error'] as Map)['type'], 'unsupported');
      expect('${(refused['error'] as Map)['message']}', contains('iPhone'));
      await engine.close();
      engine = await open(AppPlatform.macos);
      final uno = await engine.handle('learn.show', {'id': 'uno-06'});
      expect((uno['lesson'] as Map)['install'], {'ok': true});
      final esp = await engine.handle('learn.show', {'id': 'esp32-01'});
      final install = (esp['lesson'] as Map)['install'] as Map;
      expect(install['ok'], isFalse);
      expect(install['layer'], 'lesson');
      expect('${install['why']}', contains('no program built for the ESP32'));
    });
  });

  group('omni catalog support', () {
    late Directory cliHome;
    setUp(() async {
      cliHome = await Directory.systemTemp.createTemp('omni_support_cli');
    });
    tearDown(() => cliHome.delete(recursive: true));

    test('prints each answer, with the layer that said no', () async {
      final out = StringBuffer();
      final code =
          await OmniCommandRunner(
            out: out,
            engineFactory: (h, {tap}) => OmniEngine.open(
              home: h,
              secrets: InMemorySecretStore(),
              tap: tap,
              mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
            ),
          ).run([
            '--home',
            cliHome.path,
            'catalog',
            'support',
            'esp32',
            '--target',
            'sim.interp',
            'pause',
            'step_instruction',
          ]);
      final text = out.toString();
      expect(code, 0, reason: text);
      final json = jsonDecode(text.substring(text.indexOf('{'))) as Map;
      expect((json['support'] as Map)['pause'], {'ok': true});
      expect(
        ((json['support'] as Map)['step_instruction'] as Map)['layer'],
        'target',
      );
    });
  });

  group('over MCP', () {
    late Directory home;
    late OmniEngine engine;
    late McpClient client;

    setUp(() async {
      home = await Directory.systemTemp.createTemp('omni_support_mcp');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );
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

    tearDown(() async {
      await client.close();
      await engine.close();
      await home.delete(recursive: true);
    });

    test('an agent at read access asks with a target and a set', () async {
      final r = await client.callTool(
        const CallToolRequest(
          name: 'omniden_call',
          arguments: {
            'command': 'catalog.support',
            'args': {
              'board': 'uno',
              'target': 'sim.chip',
              'capabilities': ['step_instruction', 'wifi'],
            },
          },
        ),
      );
      expect(r.isError, isNot(true), reason: '${r.content}');
      final body = jsonDecode((r.content.single as TextContent).text) as Map;
      expect(body['ok'], isTrue);
      final support = ((body['result'] ?? body) as Map)['support'] as Map;
      expect(support['step_instruction'], {'ok': true});
      expect((support['wifi'] as Map)['why'], 'The Uno has no Wi-Fi.');
    });
  });
}
