import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:test/test.dart';

import '../tool/embed_catalog.dart';

void main() {
  final catalog = builtInCatalog;

  test('the embedded catalogue and the firmware pin table match boards/ '
      '(run tool/embed_catalog.dart if not)', () {
    for (final MapEntry(key: path, value: text) in generateAll(
      Directory(boardsDir),
    ).entries) {
      expect(File(path).readAsStringSync(), text, reason: path);
    }
  });

  test('the embedded catalogue is the one on disk', () {
    final disk = Catalog.load(Directory(boardsDir));
    expect(
      [for (final b in disk.boards) b.id],
      [for (final b in catalog.boards) b.id],
    );
  });

  test('every board any table in the repo knows is in the catalogue, with '
      'every researched board', () {
    expect(
      {for (final b in catalog.boards) b.id},
      containsAll([
        'uno', 'nano', 'pico_w', 'pico2_w', 'esp32', 'esp32s3', 'esp32c3', //
        'esp32s2', 'esp32c6', 'esp8266', 'd1_mini', 'esp01',
      ]),
    );
    expect(catalog.boards, hasLength(81));
    // A research note's id resolves to its board.
    expect(catalog.boardById('arduino-uno-r3')!.id, 'uno');
    expect(catalog.boardById('esp32-s3-devkitc-1-n16r8')!.id, 'esp32s3');
    expect(
      catalog.boardById('stm32-black-pill-f411ce')!.id,
      'stm32_black_pill_f411ce',
    );
  });

  test('a board is found by its id or an alias, and nothing else', () {
    expect(catalog.boardById('pico_w')!.name, 'Pico W');
    expect(catalog.boardById('picow')!.id, 'pico_w');
    expect(catalog.boardById('rp2040')!.id, 'pico_w');
    expect(catalog.boardById('esp32-s3')!.id, 'esp32s3');
    expect(catalog.boardById('nodemcu')!.id, 'esp8266');
    expect(catalog.boardById('zx81'), isNull);
    expect(catalog.board('esp01s').id, 'esp01');
    expect(() => catalog.board('zx81'), throwsArgumentError);
    expect(catalog.names['picow'], 'pico_w');
    expect(catalog.names['uno'], 'uno');
  });

  group('a board that inherits', () {
    test('takes its parent\'s pins, buses and interpreter facts', () {
      final pico2 = catalog.board('pico2_w');
      final pico = catalog.board('pico_w');
      expect(pico2.gpios, pico.gpios);
      expect(pico2.pins[23]!.caps, {PinCap.radio});
      expect(pico2.buses.spi.first.sck, 18);
      expect(pico2.physical.rows.last.pins.first.number, 40);
      expect(pico2.interp!.pinModes, pico.interp!.pinModes);
      expect(pico2.interp!.maxOpsPerMs, 14000);
      expect(pico2.interp!.chipModel, 'RP2350');
    });

    test('keeps its own id, aliases, sources and firmware answer', () {
      final pico2 = catalog.board('pico2_w');
      expect(pico2.aliases, ['raspberry-pi-pico-2-w']);
      expect(pico2.mcu.part, 'RP2350');
      expect(pico2.firmware.supported, isFalse);
      expect(pico2.firmware.image, isNull);
      expect(pico2.source, isNot(catalog.board('pico_w').source));
    });

    test('replaces a pin entry under the same key', () {
      expect(catalog.board('esp8266').pins[16]!.caps, contains(PinCap.led));
      expect(catalog.board('d1_mini').pins[16]!.caps, {
        PinCap.digital,
        PinCap.pulldown,
      });
      expect(catalog.board('d1_mini').pins[15]!.has(PinCap.strapping), isTrue);
    });
  });

  group('support', () {
    test('answers a board capability with the board layer\'s reason', () {
      expect(catalog.support('esp32', 'wifi').ok, isTrue);
      expect(catalog.support('esp32', 'wifi').why, isNull);
      expect(catalog.support('uno', 'wifi').toJson(), {
        'ok': false,
        'why': 'The Uno has no Wi-Fi.',
      });
      expect(
        catalog.support('esp32s3', 'dac').why,
        'The ESP32-S3 DevKitC-1 has no DAC.',
      );
      expect(catalog.support('esp32c6', 'zigbee').ok, isTrue);
      expect(catalog.support('esp32s2', 'ble').ok, isFalse);
    });

    test('says the firmware does not run on the C3 yet, and why', () {
      final c3 = catalog.support('esp32c3', 'omni_firmware');
      expect(c3.ok, isFalse);
      expect(c3.why, contains('cannot be an Omni Den board yet'));
      expect(catalog.support('nano', 'omni_firmware').ok, isTrue);
      expect(
        catalog.support('pico2_w', 'omni_firmware').why,
        contains('Pico 2 W'),
      );
    });

    test('answers simulate and flash', () {
      expect(catalog.support('esp32c3', 'simulate').ok, isTrue);
      expect(
        catalog.support('esp32c6', 'simulate').why,
        contains('no ESP32-C6 board yet'),
      );
      expect(catalog.support('pico_w', 'flash').ok, isTrue);
    });

    test('refuses names that are no board or no capability', () {
      expect(
        catalog.support('zx81', 'wifi').why,
        'There is no board called zx81.',
      );
      expect(
        catalog.support('uno', 'teleport').why,
        'There is no capability called teleport.',
      );
      expect(
        catalog.support('uno', 'teleport', pin: 3).why,
        'There is no capability called teleport.',
      );
      expect(
        catalog.support('uno', 'servo').why,
        'servo is a pin capability, so name the pin.',
      );
      expect(
        catalog.support('uno', 'wifi', pin: 3).why,
        'wifi is a board capability, so leave out the pin.',
      );
    });

    test('answers a pin capability, ADC2 blocked by Wi-Fi included', () {
      expect(catalog.support('esp32s3', 'analog', pin: 4).ok, isTrue);
      expect(
        catalog.support('esp32s3', 'analog', pin: 11).why,
        'GPIO 11 is on ADC2, which reads only while Wi-Fi is off.',
      );
      expect(
        catalog.support('esp32s3', 'analog', pin: 11, wifiOn: false).ok,
        isTrue,
      );
      expect(
        catalog.support('esp32c3', 'analog', pin: 5, wifiOn: false).why,
        contains('errata'),
      );
      expect(catalog.support('esp32s3', 'analog_no_wifi', pin: 12).ok, isTrue);
      expect(catalog.support('esp32s3', 'analog_no_wifi', pin: 2).ok, isFalse);
      expect(
        catalog.support('uno', 'pwm', pin: 4).why,
        'GPIO 4 on the Uno has no pwm.',
      );
      expect(
        catalog.support('esp32', 'digital', pin: 34).why,
        'GPIO 34 on the ESP32 DevKitC has no digital.',
      );
      expect(
        catalog.support('uno', 'pwm', pin: 40).why,
        'The Uno has no GPIO 40.',
      );
    });

    test('refuses a pin the board keeps, with its reason', () {
      expect(
        catalog.support('esp32s3', 'digital', pin: 35).why,
        'GPIO 35 on the ESP32-S3 DevKitC-1 is kept for the board: the module\'s octal PSRAM.',
      );
      expect(catalog.support('esp32s3', 'strapping', pin: 45).ok, isTrue);
      expect(catalog.support('esp32s3', 'digital', pin: 45).ok, isTrue);
      expect(catalog.support('esp32s3', 'flash', pin: 35).ok, isTrue);
      expect(
        catalog.support('pico_w', 'pwm', pin: 23).why,
        contains('CYW43439'),
      );
    });
  });

  group('pins by capability', () {
    test('analog pins, with and without Wi-Fi', () {
      expect(catalog.pinsWith('esp32s3', PinCap.analog, wifiOn: true), [
        for (var g = 1; g <= 10; g++) g,
      ]);
      expect(catalog.pinsWith('esp32s3', PinCap.analog), [
        for (var g = 1; g <= 20; g++) g,
      ]);
      expect(catalog.pinsWith('esp32', PinCap.analog, wifiOn: true), [
        32,
        33,
        34,
        35,
        36,
        39,
      ]);
      expect(catalog.pinsWith('esp32c3', PinCap.analog), [0, 1, 2, 3, 4]);
      expect(catalog.pinsWith('nano', PinCap.analog), [
        14,
        15,
        16,
        17,
        18,
        19,
        20,
        21,
      ]);
    });

    test('kept pins are left out unless asked for', () {
      expect(catalog.pinsWith('esp32s3', PinCap.strapping), [0, 3, 45, 46]);
      expect(catalog.pinsWith('esp32s3', PinCap.flash), [
        for (var g = 26; g <= 37; g++) g,
      ]);
      expect(catalog.pinsWith('esp32s3', PinCap.digital), isNot(contains(35)));
      expect(catalog.pinsWith('pico_w', PinCap.radio), [23, 24, 25, 29]);
      expect(catalog.pinsWith('esp32', PinCap.flash), [6, 7, 8, 9, 10, 11]);
      expect(catalog.pinsWith('uno', PinCap.pwm), [3, 5, 6, 9, 10, 11]);
    });

    test('a board answers its own pin questions', () {
      final s3 = catalog.board('esp32s3');
      expect(s3.analogNoWifi(15), isTrue);
      expect(s3.analogNoWifi(45), isFalse);
      expect(s3.readsAnalog(45, wifiOn: false), isFalse);
      expect(s3.adcState(2), AdcUnitState.ok);
      expect(s3.adcState(0), isNull);
      expect(catalog.board('nano').pins[20]!.analogOnly, isTrue);
      expect(catalog.board('nano').pins[19]!.analogOnly, isFalse);
      expect(catalog.board('esp8266').pins[17]!.analogOnly, isTrue);
      expect([s3.pins[35]!.kept, s3.pins[45]!.kept], [isTrue, isFalse]);
      expect(s3.flashBy('esp_rom')!.chip, 'esp32s3');
      expect(s3.flashBy('uf2'), isNull);
    });
  });

  group('the facts every consumer reads are there', () {
    test('toolchains, flashing and USB ids', () {
      final s3 = catalog.board('esp32s3');
      expect(s3.toolchains.arduino!.core, 'esp32:esp32@3.3.13');
      expect(s3.toolchains.platformio!.target, 'esp32-s3-devkitc-1');
      expect(s3.toolchains.micropython, 'ESP32_GENERIC_S3');
      expect(s3.toolchains.sdk!.target, 'esp32s3');
      expect([for (final u in s3.flash.usb) u.id], ['303a:1001', '10c4:ea60']);
      expect(s3.debug.jtag!.pins, {'tck': 39, 'tdo': 40, 'tdi': 41, 'tms': 42});
      expect(catalog.board('pico_w').debug.swd!.connector, contains('DEBUG'));
      expect(s3.firmwareFqbn, startsWith('esp32:esp32:esp32s3:CDCOnBoot=cdc'));
      expect(catalog.board('esp32c3').firmwareFqbn, isNull);
      expect(catalog.board('nano').firmwareFqbns, [
        'arduino:avr:nano:cpu=atmega328',
        'arduino:avr:nano:cpu=atmega328old',
      ]);
      expect(
        catalog.board('nano').firmwareFqbn,
        'arduino:avr:nano:cpu=atmega328',
      );
      expect(catalog.board('uno').firmwareFqbns, ['arduino:avr:uno']);
    });

    test('physical rows number from their start and skip gaps', () {
      final uno = catalog.board('uno');
      final digital = uno.physical.rows[1].pins;
      expect(digital[10].isGap, isTrue);
      expect(digital[11].number, 11);
      expect(digital[11].label, 'pin 7');
      final pico = catalog.board('pico_w').physical.rows[1].pins;
      expect([pico.first.number, pico.last.number], [40, 21]);
      expect(pico.first.power, PowerRail.v5);
      expect(catalog.board('nano').physical.breadboard!.freeHoles, (3, 2));
      expect(
        uno.physical.entries.where((e) => e.gpio == 19).map((e) => e.label),
        ['A5', 'SCL'],
      );
      expect(uno.headerGpios, [for (var g = 0; g <= 19; g++) g]);
    });

    test(
      'every board names one https source, its MCU and how it simulates',
      () {
        for (final b in catalog.boards) {
          expect(b.source, startsWith('https://'), reason: b.id);
          expect(b.mcu.clockMhz, greaterThan(0), reason: b.id);
          expect(
            b.simulate.ready.isNotEmpty || b.simulate.why != null,
            isTrue,
            reason: b.id,
          );
          expect(
            b.firmware.supported || b.firmware.why != null,
            isTrue,
            reason: b.id,
          );
        }
        expect(catalog.board('uno').simulate.chipModel, 'atmega328p');
        expect(catalog.board('esp32').simulate.chipModel, isNull);
        expect(
          catalog.board('uno').simulate.paths.first.fidelity,
          Fidelity.cycle,
        );
      },
    );

    test('the firmware profiles and the boards that share each', () {
      expect(catalog.firmwareProfiles.keys.toSet(), {
        'esp01',
        'esp32',
        'esp32s3',
        'esp8266',
        'nano',
        'pico_w',
        'uno',
      });
      expect([for (final b in catalog.firmwareBoards('uno')) b.id], ['uno']);
      // The Nano has a profile of its own, built in two ways, and leaves
      // the RC522 driver out to fit its 30720 bytes.
      final nano = catalog.board('nano').firmware;
      expect(nano.profile, 'nano');
      expect(nano.macro, 'ARDUINO_AVR_NANO');
      expect([for (final l in nano.leaveOut) l.feature], ['nfc_rc522']);
      expect(nano.leaveOut.single.why, contains('30720'));
      expect(
        [for (final b in catalog.firmwareBoards('esp8266')) b.id],
        ['esp8266', 'd1_mini', 'nodemcu_v3_lolin_esp8266'],
      );
    });
  });

  group('the maker capabilities', () {
    test('each has one name, and the peripheral and radio ones name the '
        'board capability behind them', () {
      final names = [for (final c in MakerCap.values) c.wire];
      expect(names.toSet(), hasLength(names.length));
      for (final c in MakerCap.values) {
        expect(MakerCap.parse(c.wire), c);
        if (c.step == MakerStep.peripheral) expect(c.board, isNotNull);
        if (c.board case final b?) expect(b.wire, c.wire);
      }
    });

    test('the board layer reads the board file, and a simulator target '
        'needs its path ready', () {
      expect(
        catalog.boardLayer('uno', MakerCap.wifi).why,
        'The Uno has no Wi-Fi.',
      );
      expect(catalog.boardLayer('esp32', MakerCap.dac).ok, isTrue);
      expect(
        catalog
            .boardLayer('esp32', MakerCap.run, target: TargetKind.simChip)
            .why,
        contains('no chip model yet'),
      );
      expect(
        catalog
            .boardLayer('esp32', MakerCap.run, target: TargetKind.simInterp)
            .ok,
        isTrue,
      );
      expect(
        catalog.boardLayer('uno', MakerCap.http).why,
        contains('Wi-Fi or Ethernet'),
      );
      expect(catalog.boardLayer('esp32', MakerCap.debug).ok, isTrue);
      expect(catalog.boardLayer('zx81', MakerCap.run).ok, isFalse);
    });

    test('Omni Den flashes the boards its flashers know', () {
      for (final b in catalog.boards) {
        final can = catalog.boardLayer(b.id, MakerCap.flash).ok;
        expect(can, b.omniFlash.isNotEmpty, reason: b.id);
        for (final m in b.omniFlash) {
          expect(omniFlashMethods, contains(m.method), reason: b.id);
        }
      }
      expect(catalog.boardLayer('pico_w', MakerCap.flash).ok, isTrue);
      expect(catalog.boardLayer('uno', MakerCap.flash).ok, isTrue);
    });
  });
}
