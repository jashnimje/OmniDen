// The engine's board tables against the catalogue: the GPIOs each board
// type has (boardGpios), its boot strapping pins (strappingPins), the chips
// board.flash writes (FlashCommands.chips) and the boards the MCP firmware
// tool offers. Each table must equal the catalogue's view of it, apart from
// what is listed here with its reason.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/flash_commands.dart' show FlashCommands;
import 'package:test/test.dart';

/// The `esp` chip id flashes whichever ESP chip answers on the port, so it
/// is no one board's.
const flashAnyEsp = 'esp';

/// GPIOs the MCP tool's pin text names that the catalogue board does not
/// have, with why: the firmware's ESP32 profile offers 37 and 38, which the
/// ESP32-WROOM-32E module does not bring out.
const mcpExtraPins = {
  'esp32': {37, 38},
};

/// Contiguous inclusive ranges over [gpios], which must be sorted.
List<(int, int)> ranges(List<int> gpios) {
  final out = <(int, int)>[];
  for (final g in gpios) {
    if (out.isNotEmpty && out.last.$2 == g - 1) {
      out[out.length - 1] = (out.last.$1, g);
    } else {
      out.add((g, g));
    }
  }
  return out;
}

void main() {
  final catalog = builtInCatalog;
  final profiles = catalog.firmwareProfiles;

  test('boardGpios: a board type with GPIOs past 39 has its own entry, '
      'with the pins its module keeps', () {
    for (final MapEntry(key: type, value: b) in profiles.entries) {
      final gpio = boardGpioOf(board: type);
      if (b.gpios.last <= 39) {
        expect(boardGpios.containsKey(type), isFalse, reason: type);
        expect(gpio.ranges, BoardGpio.legacy.ranges, reason: type);
        continue;
      }
      expect(gpio.ranges, ranges(b.gpios), reason: type);
      expect(gpio.taken.keys.toSet(), {
        for (final g in b.gpios)
          if (b.pins[g]!.caps.any(
            const {
              PinCap.usb,
              PinCap.flash,
              PinCap.serial,
              PinCap.reserved,
              PinCap.radio,
            }.contains,
          ))
            g,
      }, reason: type);
    }
    expect(boardGpios.keys.toSet(), {
      for (final MapEntry(key: type, value: b) in profiles.entries)
        if (b.gpios.last > 39) type,
    });
  });

  test('strappingPins: every firmware board type, with the pins that set '
      'how it boots', () {
    expect(strappingPins, {
      for (final MapEntry(key: type, value: b) in profiles.entries)
        if (b.pinsWith(PinCap.strapping).isNotEmpty)
          type: b.pinsWith(PinCap.strapping).toSet(),
    });
    expect(bootPinsOf({'board': 'esp01'}), [0, 2]);
  });

  test('FlashCommands.chips: each chip a board file flashes over serial', () {
    final named = {
      for (final b in catalog.boards)
        for (final m in b.flash.methods)
          if ((m.method == 'esp_rom' || m.method == 'stk500') && m.chip != null)
            m.chip!,
    };
    // The ESP32-H2 and P4 boards came with the board research. board.flash
    // has no chip id for them yet, and the consumer switch adds them.
    const notYetFlashed = {'esp32h2', 'esp32p4'};
    expect(
      FlashCommands.chips.keys.toSet().difference({flashAnyEsp}),
      named.difference(notYetFlashed),
    );
    expect(named, containsAll(notYetFlashed));
    expect(catalog.board('nano').flashBy('stk500')!.chip, 'uno');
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

    test('offers firmware boards only, each with the catalogue\'s build, '
        'Wi-Fi and pins', () async {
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
      expect(offered, isNotEmpty);
      for (final id in offered) {
        final b = catalog.board(id);
        expect(
          b.firmware.profile,
          id,
          reason: 'the tool names firmware profiles',
        );
        final result = await client.callTool(
          CallToolRequest(
            name: 'generate_mcu_firmware',
            arguments: {'board': id},
          ),
        );
        final body = jsonDecode(
          (result.content.single as TextContent).text,
        ) as Map<String, Object?>;
        expect(body['fqbn'], b.firmwareFqbn, reason: id);
        expect(
          (body['steps'] as List).join().contains('--ssid'),
          b.has(BoardCap.wifi),
          reason: id,
        );
        // Every GPIO the pin text names, a range such as 12-19 in full.
        final named = <int>{
          for (final m in RegExp(
            r'(\d+)(?:-(\d+))?',
          ).allMatches(body['pins'] as String))
            for (
              var g = int.parse(m.group(1)!);
              g <= int.parse(m.group(2) ?? m.group(1)!);
              g++
            )
              g,
        };
        expect(
          named.difference(b.pins.keys.toSet()),
          mcpExtraPins[id] ?? isEmpty,
          reason: id,
        );
      }
      // The S3 and the ESP-01 run the firmware too. The tool's own list
      // predates them, and the consumer switch reads it from the catalogue.
      expect(
        catalog.firmwareProfiles.keys.toSet().difference(offered.toSet()),
        {'esp32s3', 'esp01'},
      );
    });
  });
}
