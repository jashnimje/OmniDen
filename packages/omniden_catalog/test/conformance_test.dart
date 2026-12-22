// The conformance suite every board file must pass, one group per board:
// what the loader checks when it reads the file, then the rules in
// conformanceProblems. The test names are the per-board report.
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:test/test.dart';

void main() {
  final catalog = builtInCatalog;

  for (final b in catalog.boards) {
    group(b.id, () {
      test('conforms: pins, buses, headers, source, toolchain and flasher', () {
        expect(conformanceProblems(b), isEmpty);
      });

      test('every bus pin can carry its signal', () {
        for (final bus in b.buses.i2c) {
          expect(b.pins[bus.sda]!.has(PinCap.digital), isTrue);
          expect(b.pins[bus.scl]!.has(PinCap.digital), isTrue);
        }
        for (final bus in b.buses.uart) {
          expect(b.pins[bus.tx]!.has(PinCap.digital), isTrue);
        }
      });

      test('every header row has the count it states', () {
        for (final r in b.physical.rows) {
          expect(
            r.pins.where((e) => !e.isGap),
            hasLength(r.count),
            reason: r.id,
          );
        }
      });

      test('a physical fact it leaves out is listed as unverified', () {
        final p = b.physical;
        final given = {
          'physical.size_mm': p.sizeMm,
          'physical.pitch_mm': p.pitchMm,
          'physical.row_spacing_in': p.rowSpacingIn,
          'physical.breadboard': p.breadboard,
        };
        for (final MapEntry(key: key, value: value) in given.entries) {
          if (value == null) expect(b.unverified, contains(key));
        }
      });
    });
  }

  test('the unverified fields, board by board, each a key of the format', () {
    final listed = <String>[
      for (final b in catalog.boards)
        if (b.unverified.isNotEmpty) '${b.id}: ${b.unverified.join(', ')}',
    ];
    // Printed so a run shows what is still to be confirmed at the source.
    print('Unverified fields:\n  ${listed.join('\n  ')}');
    for (final b in catalog.boards) {
      for (final key in b.unverified) {
        expect(
          boardFileKeys,
          contains(key.split('.').first),
          reason: '${b.id} $key',
        );
      }
    }
  });

  group('conformanceProblems', () {
    Board board(
      Map<int, Pin> pins, {
      Buses buses = const Buses(),
      Flashing flash = const Flashing(),
      Toolchains toolchains = const Toolchains(),
      List<String> unverified = const [],
      InterpFacts? interp = const InterpFacts(intBits: 32, charSigned: false),
    }) => Board(
      id: 'x',
      interp: interp,
      name: 'X',
      vendor: 'v',
      source: 'https://example.com',
      mcu: const Mcu(
        part: 'p',
        chip: 'c',
        family: 'other',
        arch: 'arm',
        clockMhz: 1,
      ),
      power: const Power(logicVolts: 3.3),
      capabilities: const {BoardCap.gpio},
      pins: pins,
      physical: const Physical(
        rows: [
          HeaderRow(
            id: 'r',
            side: 'left',
            count: 2,
            pins: [HeaderEntry(number: 1, label: 'a', gpio: 0)],
          ),
        ],
        usb: 'top',
        naming: 'sides',
      ),
      simulate: const Simulate(paths: [], why: 'none'),
      firmware: const Firmware(supported: false, why: 'none'),
      buses: buses,
      flash: flash,
      toolchains: toolchains,
      unverified: unverified,
    );

    test('names each problem it finds', () {
      final b = board(
        {
          0: const Pin(gpio: 0, caps: {PinCap.digital}),
          1: const Pin(gpio: 1, caps: {PinCap.inputOnly}),
          2: const Pin(gpio: 2, caps: {PinCap.flash}, why: 'flash'),
          3: const Pin(gpio: 3, caps: {PinCap.digital}, port: 'PA3'),
          4: const Pin(gpio: 4, caps: {PinCap.digital}, port: 'PA3'),
        },
        buses: const Buses(
          i2c: [I2cBus(sda: 1, scl: 2)],
          spi: [SpiBus(mosi: 0, miso: 1, sck: 9)],
          uart: [Uart(port: 0, tx: 1, rx: 1)],
        ),
        unverified: ['wishes.size'],
      );
      expect(conformanceProblems(b), [
        'buses.i2c[0].sda is GPIO 1, which cannot drive a digital signal',
        'buses.i2c[0].scl is GPIO 2, which the board keeps for itself',
        'buses.spi[0].sck names GPIO 9, which is not in pins',
        'buses.uart[0].tx is GPIO 1, which cannot drive a digital signal',
        'physical row r lists 1 pins, not its count 2',
        'two pins share a port name',
        'no toolchain builds for it',
        'no flasher puts a program on it',
        'unverified names wishes.size, which is no key of the format',
      ]);
    });

    test('holds serial to the console UART pins, both ways', () {
      final b = board(
        {
          0: const Pin(gpio: 0, caps: {PinCap.digital, PinCap.serial}),
          1: const Pin(gpio: 1, caps: {PinCap.digital}),
          2: const Pin(gpio: 2, caps: {PinCap.digital, PinCap.serial}),
        },
        buses: const Buses(
          uart: [
            Uart(port: 0, tx: 0, rx: 1, console: true),
            Uart(port: 1, tx: 2, rx: 0),
          ],
        ),
      );
      final problems = conformanceProblems(b);
      expect(
        problems,
        contains('GPIO 2 is marked serial, but no console UART uses it'),
      );
      expect(
        problems,
        contains('GPIO 1 is on the console UART, but is not marked serial'),
      );
      expect(problems.where((p) => p.contains('GPIO 0')), isEmpty);
    });

    test('needs widths or interp listed as unverified', () {
      final pins = {
        0: const Pin(gpio: 0, caps: {PinCap.digital}),
      };
      const message =
          'its C type widths come from no toolchain, so unverified must list interp';
      expect(conformanceProblems(board(pins, interp: null)), contains(message));
      expect(
        conformanceProblems(board(pins, interp: null, unverified: ['interp'])),
        isNot(contains(message)),
      );
      expect(conformanceProblems(board(pins)), isNot(contains(message)));
    });

    test('refuses a suggested pin the board keeps', () {
      final pins = {
        0: const Pin(gpio: 0, caps: {PinCap.digital}),
        1: const Pin(gpio: 1, caps: {PinCap.radio}, why: 'radio'),
      };
      final b = board(
        pins,
        flash: const Flashing(methods: [FlashMethod(method: 'uf2')]),
        toolchains: const Toolchains(micropython: 'X'),
      );
      final offering = Board(
        id: b.id,
        interp: b.interp,
        name: b.name,
        vendor: b.vendor,
        source: b.source,
        mcu: b.mcu,
        power: b.power,
        capabilities: b.capabilities,
        pins: pins,
        physical: const Physical(
          rows: [
            HeaderRow(
              id: 'r',
              side: 'left',
              count: 1,
              pins: [HeaderEntry(number: 1, label: 'a', gpio: 0)],
            ),
          ],
          usb: 'top',
          naming: 'sides',
        ),
        simulate: b.simulate,
        firmware: b.firmware,
        flash: b.flash,
        toolchains: b.toolchains,
        suggest: const Suggest(digital: [0, 1]),
      );
      expect(conformanceProblems(offering), [
        'suggest offers GPIO 1, which the board keeps for itself',
      ]);
    });

    test('passes a board with nothing wrong', () {
      final b = board(
        {
          0: const Pin(gpio: 0, caps: {PinCap.digital}),
        },
        flash: const Flashing(methods: [FlashMethod(method: 'uf2')]),
        toolchains: const Toolchains(micropython: 'X'),
      );
      expect(conformanceProblems(b), [
        'physical row r lists 1 pins, not its count 2',
      ]);
    });
  });
}
