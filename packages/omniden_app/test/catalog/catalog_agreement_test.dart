// The app's board tables, each drawn from the catalogue: the header
// drawings (BoardMap and boardMapFor), the firmware images (firmwareChips)
// and the sample boards (sampleBoards). Each test holds the view to the
// board files and pins the values the hand tables carried, and the
// differences they had are settled with a test that fails if one comes
// back.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/catalog_calls.dart';
import 'package:omniden_app/tools/samples/sample_index.dart';
import 'package:omniden_app/ui/boards/board_maps.dart' as app;
import 'package:omniden_app/ui/boards/firmware_sheet.dart';
import 'package:omniden_app/ui/boards/pin_parts.dart';
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_engine/omniden_engine.dart'
    show InMemorySecretStore, OmniEngine;

app.HeaderUse? use(HeaderEntry e) => switch (e.power) {
  PowerRail.gnd => app.HeaderUse.ground,
  PowerRail.v3v3 => app.HeaderUse.threeVolt,
  PowerRail.v5 => app.HeaderUse.fiveVolt,
  PowerRail.vin || null => null,
};

List<String> row(Iterable<HeaderEntry> entries) => [
  for (final e in entries)
    e.isGap
        ? 'gap'
        : '${e.number} ${e.label} ${e.gpio} ${use(e) ?? (e.gpio != null ? app.HeaderUse.gpio : app.HeaderUse.other)}',
];

List<String> appRow(List<app.HeaderPin> pins) => [
  for (final p in pins)
    p.isGap ? 'gap' : '${p.number} ${p.label} ${p.gpio} ${p.kind}',
];

/// What keeps a GPIO from being suggested. An LED is not on it: a pin
/// with an LED is offered with a warning.
const held = {
  PinCap.strapping,
  PinCap.flash,
  PinCap.usb,
  PinCap.serial,
  PinCap.reserved,
  PinCap.radio,
};

void main() {
  final catalog = builtInCatalog;
  final drawn = [
    for (final id in [
      'pico_w',
      'pico2_w',
      'esp32',
      'esp32s3',
      'esp32c3',
      'esp8266',
      'd1_mini',
      'uno',
      'nano',
      'esp01',
    ])
      app.boardMaps[id]!,
  ];

  test('every catalogue board with an edge header row is drawn', () {
    expect(app.boardMaps.keys.toSet(), {
      for (final b in catalog.boards)
        if (b.physical.rows.any(
          (r) =>
              (r.side == 'left' || r.side == 'right') && r.location == 'edge',
        ))
          b.id,
    });
    for (final b in catalog.boards) {
      if (b.simulate.ready.isNotEmpty || b.firmware.profile == b.id) {
        expect(app.boardMaps, contains(b.id), reason: b.id);
      }
    }
  });

  for (final m in drawn) {
    group(m.id, () {
      final b = catalog.board(m.id);

      test('name, logic level, naming and where the USB socket is', () {
        expect(m.name, b.name);
        expect(m.logicVolts, b.power.logicVolts);
        expect(m.naming.name, b.physical.naming);
        expect(m.usbAtTop, b.physical.usb == 'top');
        expect(m.is3v3, b.power.logicVolts < 5);
        expect(m.source, b.source);
      });

      test('both header rows, pin by pin', () {
        final left = b.physical.rows.where((r) => r.side == 'left');
        final right = b.physical.rows.where((r) => r.side == 'right');
        expect(appRow(m.left), row(left.expand((r) => r.pins)));
        expect(appRow(m.right), row(right.expand((r) => r.pins)));
      });

      test('the GPIOs offered first for each kind of part', () {
        final s = b.suggest!;
        expect(m.digital, s.digital);
        expect(m.analog, s.analog);
        expect(m.servo, s.servo);
      });

      test('the GPIOs never offered: boot, flash, USB, serial, radio and '
          'reserved pins, and an LED pin only with its warning', () {
        final listed = {...b.suggest!.digital, ...b.suggest!.analog};
        expect(m.avoid, {
          for (final g in b.gpios)
            if (b.pins[g]!.caps.any(held.contains) &&
                !(listed.contains(g) &&
                    b.pins[g]!.caps
                        .intersection(held)
                        .every((c) => c == PinCap.strapping)))
              g,
        });
        for (final g in b.headerGpios) {
          if (b.pins[g]!.has(PinCap.led) && !m.avoid.contains(g)) {
            expect(m.warnings[g], contains('LED'), reason: 'GPIO $g');
          }
        }
      });
    });
  }

  group('the hand tables\' values', () {
    test('the header GPIOs each board offered first, as before', () {
      expect(app.arduinoUno.digital, [2, 4, 7, 8, 12, 3, 5, 6, 9, 10, 11]);
      expect(app.arduinoUno.servo, [5, 6, 3, 2, 4, 7, 8, 11, 12]);
      expect(app.nodeMcu.digital, [14, 12, 13, 5, 4, 16]);
      expect(app.esp32DevKitC.analog, [34, 35, 32, 33, 36, 39]);
      expect(app.esp32C3DevKitM1.analog, [4, 3, 0, 1]);
      expect(app.pico2W.digital, app.picoW.digital);
    });

    test('the pins each board kept back, as before, apart from its LED', () {
      expect(app.esp32DevKitC.avoid, {
        0,
        1,
        2,
        3,
        5,
        6,
        7,
        8,
        9,
        10,
        11,
        12,
        15,
      });
      expect(
        app.esp32S3DevKitC1.avoid.intersection(
          app.esp32S3DevKitC1.gpios.toSet(),
        ),
        {0, 3, 19, 20, 35, 36, 37, 43, 44, 45, 46},
      );
      expect(app.nodeMcu.avoid, {0, 1, 2, 3, 6, 7, 8, 9, 10, 11, 15});
      expect(app.arduinoUno.avoid, {0, 1});
      expect(app.arduinoNano.avoid, {0, 1});
    });

    test('firmwareChips: the images the app ships, the Nano\'s own among '
        'them, each with the chip board.flash takes and its file type', () {
      expect(
        {
          for (final e in firmwareChips.entries)
            e.key: (
              e.value.name,
              e.value.asset,
              e.value.flashChip,
              e.value.ext,
            ),
        },
        {
          'esp32': ('ESP32', 'assets/firmware/esp32.bin', 'esp32', 'bin'),
          'esp8266': (
            'ESP8266 (NodeMCU, Wemos D1)',
            'assets/firmware/esp8266.bin',
            'esp8266',
            'bin',
          ),
          'uno': ('Uno', 'assets/firmware/uno.hex', 'uno', 'hex'),
          'nano': ('Nano', 'assets/firmware/nano.hex', 'uno', 'hex'),
          'pico_w': ('Pico W', 'assets/firmware/pico_w.uf2', 'pico_w', 'uf2'),
        },
      );
    });

    test('sampleBoards: the four sample boards with their build and image '
        'type', () {
      expect(
        {
          for (final e in sampleBoards.entries)
            e.key: (e.value.name, e.value.fqbn, e.value.ext),
        },
        {
          'esp32': ('ESP32', 'esp32:esp32:esp32', 'bin'),
          'esp8266': ('ESP8266 (NodeMCU)', 'esp8266:esp8266:nodemcuv2', 'bin'),
          'pico_w': ('Pico W', 'rp2040:rp2040:rpipicow', 'uf2'),
          'uno': ('Uno', 'arduino:avr:uno', 'hex'),
        },
      );
    });
  });

  group('the differences the hand tables had, settled', () {
    test('boardMapFor resolves every id and every alias', () {
      for (final MapEntry(key: name, value: id) in catalog.names.entries) {
        expect(
          app.boardMapFor(name)?.id,
          app.boardMaps.containsKey(id) ? id : null,
          reason: name,
        );
      }
      expect(app.boardMapFor('picow')?.id, 'pico_w');
      expect(app.boardMapFor('rp2040')?.id, 'pico_w');
      expect(app.boardMapFor('esp32-s3')?.id, 'esp32s3');
      expect(app.boardMapFor('nodemcu')?.id, 'esp8266');
      expect(app.boardMapFor('nano')?.id, 'nano');
      expect(app.boardMapFor(null), isNull);
      expect(app.boardMapFor('zx81'), isNull);
    });

    test('the ESP-01 is drawn, and its two boot pins are offered with their '
        'warnings', () {
      final m = app.boardMapFor('esp-01s')!;
      expect(m.id, 'esp01');
      expect(m.gpios.toSet(), {0, 1, 2, 3});
      expect(m.avoid, {1, 3});
      expect(m.digital, [2, 0]);
      expect(m.warnings[0], contains('boot pin'));
      expect(app.suggestPin(map: m, part: PinPart.contact, gpios: const []), 2);
      expect(app.pinNotes(m, 2).single.warn, isTrue);
    });

    test('an LED pin is offered last, with a warning, and never first', () {
      expect(app.arduinoUno.avoid, isNot(contains(13)));
      expect(app.arduinoUno.warnings[13], contains('LED'));
      expect(app.nodeMcu.warnings[16], contains('LED'));
      expect(app.esp32S3DevKitC1.warnings[38], contains('LED'));
      expect(app.pinNotes(app.arduinoUno, 13).single.text, contains('LED'));
      expect(app.pinNotes(app.arduinoUno, 7), isEmpty);
      // Every other free pin goes first.
      final used = {2, 4, 7, 8, 12, 3, 5, 6, 9, 10, 11, 14, 15, 16, 17, 18, 19};
      expect(
        app.suggestPin(
          map: app.arduinoUno,
          part: PinPart.contact,
          gpios: const [],
          used: used,
        ),
        13,
      );
      expect(
        app.suggestPin(
          map: app.arduinoUno,
          part: PinPart.contact,
          gpios: const [],
        ),
        2,
      );
    });

    test('the VBUS note follows the board that has a VBUS pin', () {
      String? vbus(app.BoardMap m) => [
        for (final n in app.voltageNotes(m, PinPart.relay))
          if (n.text.startsWith('VBUS')) n.text,
      ].firstOrNull;
      expect(
        vbus(app.picoW),
        'VBUS gives 5 V while the Pico W is powered over USB.',
      );
      expect(vbus(app.pico2W), contains('Pico 2 W'));
      expect(vbus(app.arduinoUno), isNull);
    });
  });

  test('CatalogCalls names the engine\'s catalogue commands, with their '
      'argument shapes', () async {
    final home = await Directory.systemTemp.createTemp('omni_catalog_calls');
    final engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
    );
    try {
      final list = await engine.handle(
        CatalogCalls.list,
        CatalogCalls.listArgs(simulate: true),
      );
      expect((list['boards'] as List), hasLength(9));
      final board = await engine.handle(CatalogCalls.board, {'id': 'uno'});
      expect((board['board'] as Map)['name'], 'Uno');
      final s = await engine.handle(
        CatalogCalls.support,
        CatalogCalls.supportArgs(
          'esp32',
          capability: 'analog',
          pin: 4,
          wifiOn: false,
        ),
      );
      expect(s['support'], {'ok': true});
    } finally {
      await engine.close();
      await home.delete(recursive: true);
    }
  });
}
