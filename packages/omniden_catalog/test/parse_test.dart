import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:test/test.dart';

/// A small board that breaks no rule, which each case below breaks once.
const _valid = '''
format: 1
id: tiny
name: Tiny
vendor: Test
source: https://example.com/tiny
unverified: [physical.breadboard]
mcu: {part: T1, chip: t1, family: other, arch: arm, clock_mhz: 48}
memory: {psram_kb: 0}
power: {logic_volts: 3.3}
capabilities: [gpio, adc, pwm, i2c, uart, wifi]
radios: {wifi: 2.4 GHz}
adc: {bits: 12, units: {1: ok, 2: blocked_by_wifi}, full_scale: 3.3}
buses:
  i2c: [{sda: 1, scl: 2}]
  uart: [{port: 0, tx: 3, rx: 4, console: true}]
pins:
  "0-4": [digital, pullup, pwm]
  5: {caps: [digital, analog], adc: [1, 0]}
  6: {caps: [digital, analog], adc: [2, 0]}
  7: {caps: [reserved], why: test}
physical:
  size_mm: [20, 10]
  pitch_mm: 2.54
  row_spacing_in: 0.6
  usb: top
  naming: sides
  rows:
    - {id: l, side: left, count: 5, pins: [0, 1, 2, {label: G, power: gnd}, {gap: true}, 3]}
    - {id: r, side: right, count: 3, pins: [4, 5, 6]}
simulate: {paths: [], why: none yet}
firmware: {supported: false, why: none yet}
''';

Catalog _parse(String text, {Map<String, String> more = const {}}) =>
    Catalog.parse({'tiny.board.yaml': text, ...more});

/// [text] with [from] replaced by [to], which must be in it.
String _with(String from, String to, [String text = _valid]) {
  expect(text, contains(from), reason: 'the fixture must hold "$from"');
  return text.replaceFirst(from, to);
}

/// The words each broken case below must be refused with, so a case that
/// trips another rule first fails.
const _reasons = {
  'a misspelt key': 'vendr is not a key of format 1',
  'an id that is not snake case': 'id must be lower snake case',
  'a format other than 1': 'format must be 1',
  'a source that is not https': 'source must be an https URL',
  'a header GPIO not in pins': 'pins[3] is GPIO 9, which is not in pins',
  'a bus pin not in pins': 'sda is GPIO 12, which is not in pins',
  'a capability with nothing behind it': 'capabilities lists dac',
  'a radio with no capability': 'the file has ble (radios.ble)',
  'omni_firmware written as a capability': 'which the firmware block answers',
  'an unknown board capability': 'teleport, not a board capability',
  'an unknown pin capability': 'glow, not a pin capability',
  'analog_no_wifi written in a file': 'which comes from adc.units',
  'an analog pin with no ADC unit':
      'on ADC unit 3, which adc.units does not list',
  'an analog pin with no channel': 'pins.5 is analog, so it needs adc',
  'a reserved pin with no reason': 'pins.7 is reserved, so it needs a why',
  'a digital and input-only pin': 'cannot be both digital and input_only',
  'a per-pin fact on a range': 'belongs to one pin, not a range',
  'a range that does not rise': 'is a range that does not rise',
  'a pin key that is no number':
      'must be a GPIO number, a port name like PA5, or a range',
  'a supported board with no profile':
      'firmware.profile is needed on a supported board',
  'an unsupported board with no reason': 'firmware.why is needed',
  'an unsupported board with a profile': 'are only for a supported board',
  'a board with no simulator path and no reason':
      'simulate.why is needed when no path is ready',
  'an interpreter path with no interpreter facts':
      'interp is needed to simulate on the interpreter',
  'a chip path with no model': 'simulate.paths[0].model is missing',
  'an attenuation and a full scale': 'and attenuation cannot both be given',
  'an ADC unit state that is no state': 'is sometimes, not ok',
  'a USB id in the wrong form': 'must be vid:pid in lower case hex',
  'a flash method that is not one of the list': 'is magic, not one of',
  'an FQBN outside its package': 'must start with the package a:b:',
  'a power rail on a GPIO': 'power cannot be on a GPIO',
  'a gap with more in it': 'gap stands alone',
  'a non-GPIO pin with no label': 'pins[3].label is missing',
  'a label with no GPIO number in it':
      'physical.label must contain {gpio} or {port}',
  'an LED pin that leds does not list':
      'pins.0 is marked led, but leds does not list it',
  'a suggested pin not in pins': 'suggest.digital names GPIO 30',
  'a lower case pin alias': 'pin_aliases.d1 must be upper case',
  'a debug port missing a signal': 'debug.swd.swclk is missing',
  'a release in samples with no toolchain':
      'release.samples needs toolchains.arduino',
  'text where a number goes': 'mcu.clock_mhz must be a number',
  'a list where a map goes': 'memory must be a map',
  'a missing required block': 'power is missing',
  'an interpreter width the toolchain does not give':
      "interp.int_bits is 16, but the board's toolchain gives 32",
  'a char sign the arch does not give': "toolchains.sdk.char_signed is true, but the board's toolchain makes char unsigned",
  'a GPIO named by two keys': 'is GPIO 5, which pins.5 already is',
  'a port name written two ways for one pin':
      'is GPIO 1007, which pins.PA7 already is',
  'a row whose count is wrong': 'count is 4, but the row lists 3 pins',
  'a row with no count': 'physical.rows[1].count is missing',
  'a physical fact left out and not listed':
      'unverified must list physical.row_spacing_in',
  'a ready interpreter path with only widths':
      'interp.name is needed to simulate on the interpreter',
  'a bootloader entry that is not one of the list': 'is wish, not one of',
  'a UF2 family id that is not hex': 'must be lower case hex like 0x1000',
  'a USB mode that is not one of the list': 'is sometimes, not one of',
  'a simulator path with an unknown status':
      'is soon, not one of ready, planned',
};

void main() {
  test('the fixture board loads, with its ranges and rows read', () {
    final b = _parse(_valid).board('tiny');
    expect(b.gpios, [0, 1, 2, 3, 4, 5, 6, 7]);
    expect(b.pins[2]!.caps, {PinCap.digital, PinCap.pullup, PinCap.pwm});
    expect(b.physical.rows.first.pins.map((e) => e.number), [
      1,
      2,
      3,
      4,
      null,
      5,
    ]);
    expect(b.physical.rows.first.pins.first.label, 'GPIO0');
    expect(b.readsAnalog(6, wifiOn: true), isFalse);
    expect(b.electrical, isNull);
    expect(b.toolchains.arduino, isNull);
  });

  final broken = <String, (String, String)>{
    'a misspelt key': ('vendor: Test', 'vendor: Test\nvendr: Test'),
    'an id that is not snake case': ('id: tiny', 'id: Tiny'),
    'a format other than 1': ('format: 1', 'format: 2'),
    'a source that is not https': ('source: https://', 'source: http://'),
    'a header GPIO not in pins': ('pins: [4, 5, 6]', 'pins: [4, 5, 6, 9]'),
    'a bus pin not in pins': ('sda: 1', 'sda: 12'),
    'a capability with nothing behind it': (
      '[gpio, adc, pwm, i2c, uart, wifi]',
      '[gpio, adc, pwm, i2c, uart, wifi, dac]',
    ),
    'a radio with no capability': (
      'radios: {wifi: 2.4 GHz}',
      'radios: {wifi: 2.4 GHz, ble: "5"}',
    ),
    'omni_firmware written as a capability': (
      '[gpio, adc',
      '[omni_firmware, gpio, adc',
    ),
    'an unknown board capability': ('[gpio, adc', '[teleport, gpio, adc'),
    'an unknown pin capability': (
      '[digital, pullup, pwm]',
      '[digital, pullup, pwm, glow]',
    ),
    'analog_no_wifi written in a file': (
      '[digital, pullup, pwm]',
      '[digital, pullup, pwm, analog_no_wifi]',
    ),
    'an analog pin with no ADC unit': ('adc: [1, 0]}', 'adc: [3, 0]}'),
    'an analog pin with no channel': (
      '{caps: [digital, analog], adc: [1, 0]}',
      '[digital, analog]',
    ),
    'a reserved pin with no reason': (
      '{caps: [reserved], why: test}',
      '[reserved]',
    ),
    'a digital and input-only pin': (
      '5: {caps: [digital, analog]',
      '5: {caps: [digital, input_only, analog]',
    ),
    'a per-pin fact on a range': (
      '"0-4": [digital, pullup, pwm]',
      '"0-4": {caps: [digital, pullup, pwm], touch: 1}',
    ),
    'a range that does not rise': ('"0-4"', '"4-0"'),
    'a pin key that is no number': ('"0-4"', '"a-4"'),
    'a supported board with no profile': (
      'firmware: {supported: false, why: none yet}',
      'firmware: {supported: true}',
    ),
    'an unsupported board with no reason': (
      'firmware: {supported: false, why: none yet}',
      'firmware: {supported: false}',
    ),
    'an unsupported board with a profile': (
      '{supported: false, why: none yet}',
      '{supported: false, why: x, profile: tiny}',
    ),
    'a board with no simulator path and no reason': (
      'simulate: {paths: [], why: none yet}',
      'simulate: {paths: []}',
    ),
    'an interpreter path with no interpreter facts': (
      '{paths: [], why: none yet}',
      '{paths: [{path: interp, fidelity: source}]}',
    ),
    'a chip path with no model': (
      '{paths: [], why: none yet}',
      '{paths: [{path: chip, fidelity: cycle}]}',
    ),
    'an attenuation and a full scale': (
      'full_scale: 3.3}',
      'full_scale: 3.3, attenuation: [[0, 0, 1]]}',
    ),
    'an ADC unit state that is no state': (
      '2: blocked_by_wifi',
      '2: sometimes',
    ),
    'a USB id in the wrong form': (
      'firmware:',
      'flash: {usb: [{id: "303A:1001", port: native}]}\nfirmware:',
    ),
    'a flash method that is not one of the list': (
      'firmware:',
      'flash: {methods: [{method: magic}]}\nfirmware:',
    ),
    'an FQBN outside its package': (
      'firmware:',
      'toolchains: {arduino: {package: a:b, version: "1", fqbn: c:d:e, artifact: bin}}\nfirmware:',
    ),
    'a power rail on a GPIO': (
      '{label: G, power: gnd}',
      '{gpio: 7, label: G, power: gnd}',
    ),
    'a gap with more in it': ('{gap: true}', '{gap: true, label: x}'),
    'a non-GPIO pin with no label': ('{label: G, power: gnd}', '{power: gnd}'),
    'a label with no GPIO number in it': (
      'naming: sides',
      'naming: sides\n  label: IO',
    ),
    'an LED pin that leds does not list': (
      '[digital, pullup, pwm]',
      '[digital, pullup, pwm, led]',
    ),
    'a suggested pin not in pins': (
      'firmware:',
      'suggest: {digital: [30]}\nfirmware:',
    ),
    'a lower case pin alias': ('firmware:', 'pin_aliases: {d1: 1}\nfirmware:'),
    'a debug port missing a signal': (
      'firmware:',
      'debug: {swd: {swdio: 1}}\nfirmware:',
    ),
    'a release in samples with no toolchain': (
      'firmware:',
      'release: {samples: true}\nfirmware:',
    ),
    'text where a number goes': ('clock_mhz: 48', 'clock_mhz: fast'),
    'a list where a map goes': ('memory: {psram_kb: 0}', 'memory: [1]'),
    'a missing required block': ('power: {logic_volts: 3.3}\n', ''),
    'an interpreter width the toolchain does not give': (
      'firmware:',
      'interp: {int_bits: 16}\nfirmware:',
    ),
    'a char sign the arch does not give': (
      'firmware:',
      'toolchains: {sdk: {name: s, target: t, char_signed: true}}\nfirmware:',
    ),
    'a GPIO named by two keys': ('  7: {caps', '  "05": [digital]\n  7: {caps'),
    'a port name written two ways for one pin': (
      '  7: {caps',
      '  PA7: [digital]\n  PA07: [digital]\n  7: {caps',
    ),
    'a row whose count is wrong': ('count: 3,', 'count: 4,'),
    'a row with no count': ('count: 3, ', ''),
    'a physical fact left out and not listed': ('  row_spacing_in: 0.6\n', ''),
    'a ready interpreter path with only widths': (
      '{paths: [], why: none yet}',
      '{paths: [{path: interp, fidelity: source}]}\ninterp: {int_bits: 32, double_bits: 64, pointer_bytes: 4, char_signed: false}',
    ),
    'a bootloader entry that is not one of the list': (
      'firmware:',
      'flash: {methods: [{method: uf2, entry: wish}]}\nfirmware:',
    ),
    'a UF2 family id that is not hex': (
      'firmware:',
      'flash: {methods: [{method: uf2, family_id: E48BFF56}]}\nfirmware:',
    ),
    'a USB mode that is not one of the list': (
      'firmware:',
      'flash: {usb: [{id: "2e8a:0003", port: native, mode: sometimes}]}\nfirmware:',
    ),
    'a simulator path with an unknown status': (
      '{paths: [], why: none yet}',
      '{paths: [{path: interp, fidelity: source, status: soon}], why: x}',
    ),
  };
  for (final MapEntry(key: what, value: (from, to)) in broken.entries) {
    test('refuses $what', () {
      expect(
        () => _parse(_with(from, to)),
        throwsA(
          isA<CatalogException>().having(
            (e) => e.message,
            'message',
            contains(_reasons[what]!),
          ),
        ),
      );
    });
  }

  group('firmware builds and what a build leaves out', () {
    String fw(String body) =>
        _with('firmware: {supported: false, why: none yet}', 'firmware: $body');
    const lean =
        '{supported: true, profile: tiny, macro: TINY_BOARD, '
        'builds: [{fqbn: "a:b:c:x=1", note: one}, {fqbn: "a:b:c:x=2"}], '
        'leave_out: [{feature: nfc_rc522, why: too big}]}';

    test('reads every build, the macro and each feature left out', () {
      final b = _parse(fw(lean)).board('tiny');
      expect(b.firmwareFqbns, ['a:b:c:x=1', 'a:b:c:x=2']);
      expect(b.firmwareFqbn, 'a:b:c:x=1');
      expect(b.firmware.builds.first.note, 'one');
      expect(b.firmware.macro, 'TINY_BOARD');
      expect(b.firmware.leaveOut.single.feature, 'nfc_rc522');
      expect(
        firmwareHeader(_parse(fw(lean))),
        contains('#if defined(TINY_BOARD)\n#define OMNI_HAS_RC522 0'),
      );
    });

    for (final (what, body, reason) in [
      (
        'a feature the firmware cannot leave out',
        lean.replaceFirst('nfc_rc522', 'wifi'),
        'leave_out[0].feature is wifi',
      ),
      (
        'leave_out with no macro to key it on',
        lean.replaceFirst('macro: TINY_BOARD, ', ''),
        'macro is needed to key leave_out on',
      ),
      (
        'a macro that is no C name',
        lean.replaceFirst('TINY_BOARD', 'tiny-board'),
        'macro must be a C macro name',
      ),
      (
        'both fqbn and builds',
        lean.replaceFirst('macro:', 'fqbn: "a:b:c", macro:'),
        'fqbn and builds cannot both be given',
      ),
      (
        'a feature left out with no reason',
        lean.replaceFirst(', why: too big', ''),
        'why is missing',
      ),
    ]) {
      test('refuses $what', () {
        expect(
          () => _parse(fw(body)),
          throwsA(
            isA<CatalogException>().having(
              (e) => e.message,
              'message',
              contains(reason),
            ),
          ),
        );
      });
    }
  });

  test('an error names the file and the key', () {
    expect(
      () => _parse(_with('vendor: Test', 'vendor: Test\nvendr: x')),
      throwsA(
        isA<CatalogException>()
            .having((e) => e.file, 'file', 'tiny.board.yaml')
            .having(
              (e) => '$e',
              'text',
              'tiny.board.yaml: vendr is not a key of format 1',
            ),
      ),
    );
    expect(
      () => _parse(_with('sda: 1', 'sda: 12')),
      throwsA(
        isA<CatalogException>().having(
          (e) => e.message,
          'message',
          'buses.i2c[0].sda is GPIO 12, which is not in pins',
        ),
      ),
    );
  });

  test('refuses a file not named for its id, and text that is not YAML', () {
    expect(
      () => Catalog.parse({'other.board.yaml': _valid}),
      throwsA(isA<CatalogException>()),
    );
    expect(
      () => Catalog.parse({'tiny.board.yaml': '{ id: ['}),
      throwsA(isA<CatalogException>()),
    );
    expect(
      () => Catalog.parse({'tiny.board.yaml': '- a list'}),
      throwsA(isA<CatalogException>()),
    );
  });

  group('across boards', () {
    final child = '''
format: 1
id: tiny2
name: Tiny 2
vendor: Test
inherits: tiny
source: https://example.com/tiny2
pins:
  5: [digital]
simulate: {paths: [{path: interp, fidelity: source, status: planned}], why: not yet}
firmware: {supported: false, why: its own reason}
''';

    test('a child inherits and overrides', () {
      final c = _parse(_valid, more: {'tiny2.board.yaml': child});
      final b = c.board('tiny2');
      expect(b.pins[5]!.caps, {PinCap.digital});
      expect(b.pins[6]!.has(PinCap.analog), isTrue);
      expect(b.firmware.why, 'its own reason');
      expect(b.simulate.paths.single.ready, isFalse);
      expect(b.simulate.has(SimPath.interp), isFalse);
      expect(b.physical.rows.first.count, 5);
      expect(b.inherits, 'tiny');
    });

    test(
      'a child entry splits a parent range, so it is the whole of that pin',
      () {
        final splitting = child.replaceFirst(
          '  5: [digital]',
          '  2: {caps: [flash], why: the module holds it}',
        );
        final b = _parse(
          _valid,
          more: {'tiny2.board.yaml': splitting},
        ).board('tiny2');
        expect(b.pins[2]!.caps, {PinCap.flash});
        expect(b.pins[1]!.caps, {PinCap.digital, PinCap.pullup, PinCap.pwm});
        expect(b.pins[3]!.caps, {PinCap.digital, PinCap.pullup, PinCap.pwm});
      },
    );

    test('a child keeps the parent\'s unverified keys unless it restates the block', () {
      final restating = child.replaceFirst(
        'pins:',
        'unverified: [flash.usb]\nphysical:\n  usb: top\n  naming: sides\n  size_mm: [1, 1]\n  pitch_mm: 2.54\n  row_spacing_in: 0.6\n  breadboard: {straddles: false, free_holes: [0, 0]}\n  rows: [{id: l, side: left, count: 1, pins: [0]}]\npins:',
      );
      expect(
        _parse(
          _valid,
          more: {'tiny2.board.yaml': restating},
        ).board('tiny2').unverified,
        ['flash.usb'],
      );
      expect(
        _parse(
          _valid,
          more: {'tiny2.board.yaml': child},
        ).board('tiny2').unverified,
        ['physical.breadboard'],
      );
    });

    test('refuses a missing parent, a loop and a second board with one id', () {
      expect(
        () => _parse(
          _valid,
          more: {
            'tiny2.board.yaml': child.replaceFirst(
              'inherits: tiny',
              'inherits: nope',
            ),
          },
        ),
        throwsA(isA<CatalogException>()),
      );
      final loop = _with('vendor: Test', 'vendor: Test\ninherits: tiny2');
      expect(
        () => _parse(loop, more: {'tiny2.board.yaml': child}),
        throwsA(isA<CatalogException>()),
      );
      expect(
        () => _parse(_valid, more: {'copy.board.yaml': _valid}),
        throwsA(isA<CatalogException>()),
      );
      expect(
        () => _parse(_valid, more: {'x.board.yaml': 'format: 1'}),
        throwsA(isA<CatalogException>()),
      );
    });

    test('refuses an alias that is another board or alias', () {
      final aliased = _with('vendor: Test', 'vendor: Test\naliases: [tiny2]');
      expect(
        () => _parse(aliased, more: {'tiny2.board.yaml': child}),
        throwsA(isA<CatalogException>()),
      );
      final twice = child.replaceFirst(
        'inherits: tiny',
        'inherits: tiny\naliases: [t]',
      );
      expect(
        () => _parse(
          _with('vendor: Test', 'vendor: Test\naliases: [t]'),
          more: {'tiny2.board.yaml': twice},
        ),
        throwsA(isA<CatalogException>()),
      );
    });

    test('refuses a firmware profile with no board of its own', () {
      final supported = _with(
        'firmware: {supported: false, why: none yet}',
        'firmware: {supported: true, profile: elsewhere}',
      );
      expect(() => _parse(supported), throwsA(isA<CatalogException>()));
      final own = _with(
        'firmware: {supported: false, why: none yet}',
        'firmware: {supported: true, profile: tiny}',
      );
      expect(_parse(own).firmwareProfiles.keys, ['tiny']);
    });

    test('refuses a module variant that names a missing board', () {
      final variant = _with(
        'memory:',
        'module: {id: a, part: A, variants: [{id: b, part: B, board: nope}]}\nmemory:',
      );
      expect(() => _parse(variant), throwsA(isA<CatalogException>()));
    });
  });

  group('pin references', () {
    test('each port name form counts 32 to a port from its own base', () {
      expect(gpioOfRef('PA0'), 1000);
      expect(gpioOfRef('PB5'), 1037);
      expect(gpioOfRef('PA31'), 1031);
      expect(gpioOfRef('PA07'), 1007);
      expect(gpioOfRef('PA32'), isNull);
      expect(gpioOfRef('P0.13'), 2013);
      expect(gpioOfRef('P1.02'), 2034);
      expect(gpioOfRef('P0.32'), isNull);
      expect(gpioOfRef('P501'), 3161);
      expect(gpioOfRef('P000'), 3000);
      expect(gpioOfRef('P915'), 3303);
      expect(gpioOfRef('P016'), isNull);
      expect(gpioOfRef('12'), 12);
      expect(gpioOfRef(7), 7);
      expect(gpioOfRef(999), 999);
      expect(
        gpioOfRef(1000),
        isNull,
        reason: 'core numbers stay below the port names',
      );
      expect(gpioOfRef(-1), isNull);
      expect(gpioOfRef('D7'), isNull);
      expect(gpioOfRef(1.5), isNull);
    });

    test(
      'a board keyed by core numbers lists a pin the core does not number',
      () {
        final mixed = _with(
          '  7: {caps',
          '  PA24: {caps: [usb], why: the native USB port (D-)}\n  P501: [digital]\n  7: {caps',
        );
        final b = _parse(mixed).board('tiny');
        expect(b.pins[1024]!.port, 'PA24');
        expect(b.pins[3161]!.port, 'P501');
        expect(b.pins[0]!.port, isNull);
      },
    );

    test('a board keyed by port name takes the name on its buses and rows', () {
      final ported =
          _with(
                '"0-4": [digital, pullup, pwm]',
                '"0-4": [digital, pullup, pwm]\n  PB1: {caps: [digital], five_volt_tolerant: false, max_ma: 3, wired_to: a solder bridge}',
              )
              .replaceFirst('pins: [4, 5, 6]', 'pins: [4, 5, 6, PB1]')
              .replaceFirst('count: 3,', 'count: 4,');
      final b = _parse(ported).board('tiny');
      final pin = b.pins[gpioOfRef('PB1')]!;
      expect(
        [pin.port, pin.fiveVoltTolerant, pin.maxMa, pin.wiredTo],
        ['PB1', false, 3, 'a solder bridge'],
      );
      expect(b.physical.rows.last.pins.last.label, 'PB1');
      expect(b.fiveVoltTolerant(1033), isFalse);
      expect(b.fiveVoltTolerant(0), isFalse);
    });

    test('a {port} label template prints the port name', () {
      final ported = _with('naming: sides', 'naming: sides\n  label: "{port}"')
          .replaceFirst('  7: {caps', '  PB1: [digital]\n  7: {caps')
          .replaceFirst('pins: [4, 5, 6]', 'pins: [4, 5, PB1]');
      final rows = _parse(ported).board('tiny').physical.rows;
      expect(rows.last.pins.map((e) => e.label), ['4', '5', 'PB1']);
    });
  });

  group('the newer facts', () {
    test('a fractional clock and SRAM, errata, stepping and flash entries', () {
      final rich =
          _with(
                'mcu: {part: T1, chip: t1, family: other, arch: arm, clock_mhz: 48}',
                'mcu: {part: T1, chip: t1, family: other, arch: arm, clock_mhz: 16.5, stepping: A2, errata: [{id: E9, stepping: A2, note: pull-downs latch}]}',
              )
              .replaceFirst(
                'memory: {psram_kb: 0}',
                'memory: {psram_kb: 0, sram_kb: 2.5}',
              )
              .replaceFirst(
                'firmware:',
                'flash:\n'
                    '  methods: [{method: uf2, entry: bootsel, rescan: true, volume: RPI-RP2, family_id: "0xe48bff56", address: "0x0", tool: picotool, protocol: x, baud: 1, chip: rp2040, note: n}]\n'
                    '  usb: [{id: "2e8a:000f", port: native, mode: both, note: probe it}]\n'
                    'toolchains:\n'
                    '  arduino: {package: a:b, version: "1", fqbn: "a:b:c", artifact: uf2, char_signed: false, pin_numbering: board}\n'
                    '  platformio: {platform: p, board: b, char_signed: false}\n'
                    '  circuitpython: {board: cp}\n'
                    '  sdk: {name: zephyr, target: z}\n'
                    'firmware:',
              );
      final b = _parse(rich).board('tiny');
      expect(b.mcu.clockMhz, 16.5);
      expect(b.memory.sramKb, 2.5);
      expect(b.mcu.stepping, 'A2');
      expect(b.mcu.errata.single.id, 'E9');
      final m = b.flash.methods.single;
      expect(
        [
          m.entry,
          m.rescan,
          m.volume,
          m.familyId,
          m.address,
          m.tool,
          m.protocol,
        ],
        ['bootsel', true, 'RPI-RP2', '0xe48bff56', '0x0', 'picotool', 'x'],
      );
      expect(
        [b.flash.usb.single.mode, b.flash.usb.single.note],
        ['both', 'probe it'],
      );
      expect(b.toolchains.arduino!.charSigned, isFalse);
      expect(b.toolchains.arduino!.pinNumbering, 'board');
      expect(b.toolchains.platformio!.charSigned, isFalse);
      expect(b.toolchains.circuitpython, 'cp');
      expect(b.toolchains.sdk!.name, 'zephyr');
      expect(b.toolchains.isEmpty, isFalse);
    });

    test(
      'a planned path takes partial interpreter facts, a ready one does not',
      () {
        final planned = _with(
          '{paths: [], why: none yet}',
          '{paths: [{path: chip, model: atmega32u4, fidelity: cycle, status: planned}], why: not yet}\ninterp: {adc_bits: 10}',
        );
        final b = _parse(planned).board('tiny');
        expect(b.simulate.paths.single.ready, isFalse);
        expect(b.simulate.chipModel, isNull);
        expect(b.interp!.adcBits, 10);
        expect(b.interp!.intBits, 32, reason: 'from the Arm toolchain');
        expect(b.interp!.charSigned, isFalse);
      },
    );

    test('the widths come from the toolchain the arch names', () {
      final avr = _parse(_with('arch: arm', 'arch: avr')).board('tiny').interp!;
      expect(
        [
          avr.intBits,
          avr.longBits,
          avr.doubleBits,
          avr.pointerBytes,
          avr.charSigned,
        ],
        [16, 32, 32, 2, true],
      );
      for (final arch in ['arm', 'xtensa', 'riscv']) {
        final w = _parse(_with('arch: arm', 'arch: $arch'))
            .board('tiny')
            .interp!;
        expect(
          [w.intBits, w.longBits, w.doubleBits, w.pointerBytes, w.charSigned],
          [32, 32, 64, 4, false],
          reason: arch,
        );
      }
      expect(
        _parse(_with('family: other', 'family: linux')).board('tiny').interp,
        isNull,
      );
      expect(toolchainWidths(arch: 'other', family: 'other'), isNull);
    });

    test('a row on the ICSP header or the back pads says where it is', () {
      final icsp = _with(
        '    - {id: r, side: right, count: 3,',
        '    - {id: r, side: right, location: icsp, count: 3,',
      );
      expect(_parse(icsp).board('tiny').physical.rows.last.location, 'icsp');
      expect(_parse(_valid).board('tiny').physical.rows.last.location, 'edge');
    });
  });

  test('the loader reads only board files from a folder', () {
    final dir = Directory.systemTemp.createTempSync('catalog');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/tiny.board.yaml').writeAsStringSync(_valid);
    File('${dir.path}/FORMAT.md').writeAsStringSync('# not a board');
    expect(Catalog.load(dir).boards.single.id, 'tiny');
  });
}
