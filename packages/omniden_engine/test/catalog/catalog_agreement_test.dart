// The engine's board tables, each read from the catalogue: the GPIOs each
// board type has (boardGpios), its boot strapping pins (strappingPins), the
// chips board.flash writes (FlashCommands.chips) and the boards the MCP
// firmware tool offers. Each test pins the values the hand tables carried
// before, and the differences they had are settled with a test of their
// own that fails if one comes back.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/flash_commands.dart' show FlashCommands;
import 'package:omniden_engine/src/devices/flash/esp_rom.dart' show EspChip;
import 'package:test/test.dart';

void main() {
  final catalog = builtInCatalog;

  test('boardGpios: only the S3 differs from GPIO 0 to 39, with the pins its '
      'module keeps and why', () {
    expect(boardGpios.keys, ['esp32s3']);
    final s3 = boardGpioOf(board: 'esp32s3');
    expect(s3.ranges, [(0, 21), (26, 48)]);
    expect(s3.taken.keys.toSet(), {
      19,
      20,
      for (var g = 26; g <= 37; g++) g,
      43,
      44,
    });
    expect(s3.taken[19], 'the native USB port (D-)');
    expect(s3.taken[43], 'the USB serial port (UART0 TX)');
    expect(s3.taken[44], 'the USB serial port (UART0 RX)');
    for (final type in ['esp32', 'esp8266', 'esp01', 'pico_w', 'uno']) {
      expect(boardGpioOf(board: type).ranges, BoardGpio.legacy.ranges);
    }
  });

  test('strappingPins: the pins the hand table had, from each firmware '
      'profile', () {
    expect(strappingPins, {
      'esp01': {0, 2},
      'esp8266': {0, 2, 15},
      'esp32': {0, 2, 5, 12, 15},
      'esp32s3': {0, 3, 45, 46},
    });
    expect(bootPinsOf({'board': 'esp01'}), [0, 2]);
  });

  test('FlashCommands.chips: each chip a board file flashes over serial, the '
      'H2 and P4 among them', () {
    final named = {
      for (final b in catalog.boards)
        for (final m in b.flash.methods)
          if ((m.method == 'esp_rom' || m.method == 'stk500') && m.chip != null)
            m.chip!,
    };
    expect(FlashCommands.chips.keys.first, 'esp');
    expect(FlashCommands.chips.keys.skip(1).toSet(), named);
    expect(named, containsAll(['esp32h2', 'esp32p4', 'esp32c6', 'esp32s2']));
    expect(catalog.board('nano').flashBy('stk500')!.chip, 'uno');
    expect(FlashCommands.chips['uno'], 'an ATmega328P board, from a .hex file');
    expect(FlashCommands.chips['esp32h2'], 'an ESP32-H2');
    // Every ESP chip it names, the flasher writes.
    for (final chip in named.difference({'uno'})) {
      expect(EspChip.values.byName(chip).label, isNotEmpty, reason: chip);
    }
    expect(EspChip.esp32h2.imageId, 16);
    expect(EspChip.esp32p4.bootloader, 0x2000);
    expect(EspChip.esp32p4.hasUsbJtag, isTrue);
  });

  group('the MCP firmware tool', () {
    late Directory home;
    late OmniEngine engine;
    late McpClient client;

    setUp(() async {
      home = await Directory.systemTemp.createTemp('omni_catalog');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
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

    Future<Map<String, Object?>> firmware(String board) async {
      final result = await client.callTool(
        CallToolRequest(
          name: 'generate_mcu_firmware',
          arguments: {'board': board},
        ),
      );
      return jsonDecode((result.content.single as TextContent).text)
          as Map<String, Object?>;
    }

    test('offers every firmware profile, the S3 and the ESP-01 too, each '
        'with the catalogue\'s build, Wi-Fi and pins', () async {
      final tools = await client.listTools();
      final tool = tools.tools.singleWhere(
        (t) => t.name == 'generate_mcu_firmware',
      );
      final schema = tool.inputSchema.toJson();
      final offered = [
        for (final v
            in ((schema['properties'] as Map)['board'] as Map)['enum'] as List)
          '$v',
      ];
      expect(offered.toSet(), catalog.firmwareProfiles.keys.toSet());
      expect(offered, containsAll(['esp32s3', 'esp01']));
      expect(tool.description, contains(offered.join(', ')));
      final tables = firmwareTables(catalog);
      for (final id in offered) {
        final b = catalog.board(id);
        final body = await firmware(id);
        expect(body['fqbn'], b.firmwareFqbn, reason: id);
        expect(
          (body['steps'] as List).join().contains('--ssid'),
          b.has(BoardCap.wifi),
          reason: id,
        );
        expect(body['pins'], firmwarePinText(tables[id]!), reason: id);
      }
    });

    test('the pin text names only GPIOs the board has: the ESP32\'s 37 and '
        '38, which its module does not bring out, are gone', () async {
      final pins = (await firmware('esp32'))['pins'] as String;
      expect(
        pins,
        'GPIO 0, 2, 4, 5, 12 to 19, 21 to 23, 25 to 27, 32, 33 in and out; '
        '34 to 36, 39 input only; analog on 32 to 36, 39; pwm on 0, 2, 4, 5, '
        '12 to 19, 21 to 23, 25 to 27, 32, 33; boot strapping 0, 2, 5, 12, '
        '15, kept free of parts that pull them at power on; never 1, 3 (the '
        'USB serial port), 6 to 11 (the flash)',
      );
      final s3 = (await firmware('esp32s3'))['pins'] as String;
      expect(s3, contains('boot strapping 0, 3, 45, 46'));
      expect(s3, contains('19, 20 (the native USB port)'));
    });
  });
}
