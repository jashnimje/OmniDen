// The app's board tables against the catalogue: the header drawings
// (BoardMap and boardMapFor), the firmware images (firmwareChips) and the
// sample boards (sampleBoards). Each must equal the catalogue's view of
// it, apart from what is listed here with its reason.
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/tools/samples/sample_index.dart';
import 'package:omniden_app/ui/boards/board_maps.dart' as app;
import 'package:omniden_app/ui/boards/firmware_sheet.dart';
import 'package:omniden_catalog/omniden_catalog.dart';

/// Every board drawing the app has.
final maps = [
  app.picoW,
  app.pico2W,
  app.esp32DevKitC,
  app.esp32S3DevKitC1,
  app.esp32C3DevKitM1,
  app.nodeMcu,
  app.d1Mini,
  app.arduinoUno,
  app.arduinoNano,
];

/// Pins the add-pin flow still offers that the catalogue view would hold
/// back, as `board gpio`, with why.
const knownAvoidDifferences = {
  // The NodeMCU's second LED is on D0 (the core's board notes). The LED does
  // not stop D0 working, and the app offers it last. The consumer switch
  // settles whether a pin with an LED is offered.
  'esp8266 16',
};

/// Firmware board types boardMapFor has no drawing for, with why: the
/// ESP-01's two GPIOs need no header picture.
const knownUndrawn = {'esp01'};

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

void main() {
  final catalog = builtInCatalog;

  test('the app draws exactly the boards the catalogue simulates', () {
    expect(
      {for (final m in maps) m.id},
      {
        for (final b in catalog.boards)
          if (b.simulate.ready.isNotEmpty) b.id,
      },
    );
  });

  for (final m in maps) {
    group(m.id, () {
      final b = catalog.board(m.id);

      test('name, logic level, naming and where the USB socket is', () {
        expect(m.name, b.name);
        expect(m.logicVolts, b.power.logicVolts);
        expect(m.naming.name, b.physical.naming);
        expect(m.usbAtTop, b.physical.usb == 'top');
        expect(m.is3v3, b.power.logicVolts < 5);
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

      test('the header GPIOs never offered', () {
        const held = {
          PinCap.strapping,
          PinCap.flash,
          PinCap.usb,
          PinCap.serial,
          PinCap.led,
          PinCap.reserved,
          PinCap.radio,
        };
        final ours = {
          for (final g in b.headerGpios)
            if (b.pins[g]!.caps.any(held.contains) &&
                !knownAvoidDifferences.contains('${b.id} $g'))
              g,
        };
        expect(m.avoid.intersection(b.headerGpios.toSet()), ours);
      });
    });
  }

  test('boardMapFor resolves every firmware board type and the catalogue\'s '
      'aliases for it', () {
    for (final b in catalog.firmwareProfiles.values) {
      final found = app.boardMapFor(b.id);
      if (knownUndrawn.contains(b.id)) {
        expect(found, isNull, reason: b.id);
        continue;
      }
      expect(found?.id, b.id);
    }
    // The older names boardMapFor takes are catalogue aliases of the same
    // boards.
    for (final alias in ['picow', 'rp2040', 'esp32-s3']) {
      expect(
        app.boardMapFor(alias)?.id,
        catalog.boardById(alias)!.id,
        reason: alias,
      );
    }
  });

  test('firmwareChips: every image the catalogue ships, by firmware '
      'profile', () {
    expect(
      {
        for (final e in firmwareChips.entries)
          e.key: (e.value.name, e.value.asset),
      },
      {
        for (final b in catalog.boards)
          if (b.firmware.image != null)
            b.firmware.profile!: (
              b.firmware.imageName,
              'assets/firmware/${b.firmware.image}',
            ),
      },
    );
  });

  test('sampleBoards: the sample boards with their build and image type', () {
    expect(
      {
        for (final e in sampleBoards.entries)
          e.key: (e.value.name, e.value.fqbn, e.value.ext),
      },
      {
        for (final b in catalog.boards)
          if (b.release.samples)
            b.id: (
              b.release.samplesName,
              b.toolchains.arduino!.fqbn,
              b.toolchains.arduino!.artifact,
            ),
      },
    );
  });
}
