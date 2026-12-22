import 'catalog.dart';
import 'model.dart';
import 'vocab.dart';

/// The firmware's pin capability bits, as `omni::Cap` in
/// `firmware/omniden_node/omni_core.h` numbers them.
abstract final class FirmwareCap {
  static const input = 1;
  static const output = 2;
  static const pwm = 4;
  static const servo = 8;
  static const adc = 16;
  static const pullup = 32;
  static const strap = 64;
}

/// One firmware profile's pin table: a capability byte per GPIO from 0,
/// the SPI pins (sck, miso, mosi, then the SS an SPI master must keep an
/// output, or -1) and the I2C pins (sda, scl), -1 where there are none.
class FirmwareTable {
  const FirmwareTable({
    required this.board,
    required this.caps,
    required this.spi,
    required this.i2c,
  });

  final Board board;
  final List<int> caps;
  final List<int> spi;
  final List<int> i2c;

  String get profile => board.id;
}

/// The capability byte of [pin], by the rules in `boards/FORMAT.md`: the
/// firmware keeps Wi-Fi up, so an ADC unit Wi-Fi blocks gives no `adc`.
int firmwareCaps(Board board, Pin pin) {
  const none = {
    PinCap.reserved,
    PinCap.flash,
    PinCap.radio,
    PinCap.usb,
    PinCap.serial,
  };
  if (pin.caps.any(none.contains)) return 0;
  var bits = 0;
  if (pin.has(PinCap.digital) || pin.has(PinCap.inputOnly)) {
    bits |= FirmwareCap.input;
  }
  if (pin.has(PinCap.digital)) bits |= FirmwareCap.output;
  if (pin.has(PinCap.pullup)) bits |= FirmwareCap.pullup;
  if (pin.has(PinCap.pwm)) bits |= FirmwareCap.pwm;
  if (pin.has(PinCap.servo)) bits |= FirmwareCap.servo;
  if (pin.has(PinCap.strapping)) bits |= FirmwareCap.strap;
  if (board.readsAnalog(pin.gpio, wifiOn: true)) bits |= FirmwareCap.adc;
  return bits;
}

/// The pin table of every firmware profile, by profile name.
Map<String, FirmwareTable> firmwareTables(Catalog catalog) => {
  for (final MapEntry(key: profile, value: b)
      in catalog.firmwareProfiles.entries)
    profile: () {
      final top = b.gpios.last;
      final spi = b.buses.spi.firstOrNull;
      final i2c = b.buses.i2c.firstOrNull;
      return FirmwareTable(
        board: b,
        caps: [
          for (var g = 0; g <= top; g++)
            b.pins[g] == null ? 0 : firmwareCaps(b, b.pins[g]!),
        ],
        spi: spi == null
            ? const [-1, -1, -1, -1]
            : [spi.sck, spi.miso, spi.mosi, spi.ssOutput ? spi.ss ?? -1 : -1],
        i2c: i2c == null ? const [-1, -1] : [i2c.sda, i2c.scl],
      );
    }(),
};

/// GPIO numbers in words, runs of three or more joined: `0, 2, 12 to 19`.
String gpioList(Iterable<int> gpios) {
  final sorted = gpios.toSet().toList()..sort();
  final runs = <String>[];
  for (var i = 0; i < sorted.length; i++) {
    var j = i;
    while (j + 1 < sorted.length && sorted[j + 1] == sorted[j] + 1) {
      j++;
    }
    if (j > i + 1) {
      runs.add('${sorted[i]} to ${sorted[j]}');
    } else {
      runs.addAll(['${sorted[i]}', if (j > i) '${sorted[j]}']);
    }
    i = j;
  }
  return runs.join(', ');
}

/// What the firmware offers on [t]'s board, in one line for a person or an
/// agent wiring it: the GPIOs by what they can do, then the ones never
/// offered and why. Every number comes from the firmware pin table.
String firmwarePinText(FirmwareTable t) {
  final b = t.board;
  List<int> where(bool Function(int caps) test) => [
    for (var g = 0; g < t.caps.length; g++)
      if (test(t.caps[g])) g,
  ];
  const both = FirmwareCap.input | FirmwareCap.output;
  final parts = [
    'GPIO ${gpioList(where((c) => c & both == both))} in and out',
    if (where((c) => c & both == FirmwareCap.input).isNotEmpty)
      '${gpioList(where((c) => c & both == FirmwareCap.input))} input only',
    if (where((c) => c & FirmwareCap.adc != 0).isNotEmpty)
      'analog on ${gpioList(where((c) => c & FirmwareCap.adc != 0))}',
    if (where((c) => c & FirmwareCap.pwm != 0).isNotEmpty)
      'pwm on ${gpioList(where((c) => c & FirmwareCap.pwm != 0))}',
    if (where((c) => c & FirmwareCap.strap != 0).isNotEmpty)
      'boot strapping ${gpioList(where((c) => c & FirmwareCap.strap != 0))}, '
          'kept free of parts that pull them at power on',
  ];
  final kept = <String, List<int>>{};
  for (final g in b.gpios) {
    final pin = b.pins[g]!;
    if (firmwareCaps(b, pin) != 0) continue;
    final what = pin.has(PinCap.serial)
        ? 'the USB serial port'
        : pin.has(PinCap.usb)
        ? 'the native USB port'
        : pin.has(PinCap.flash)
        ? 'the flash'
        : pin.has(PinCap.radio)
        ? 'the radio'
        : pin.has(PinCap.reserved)
        ? 'kept by the board'
        : 'analog on a converter Wi-Fi shares';
    kept.putIfAbsent(what, () => []).add(g);
  }
  return [
    ...parts,
    if (kept.isNotEmpty)
      'never ${[for (final MapEntry(key: what, value: gs) in kept.entries) '${gpioList(gs)} ($what)'].join(', ')}',
  ].join('; ');
}

/// Every firmware build target, each with the profile it builds: the
/// builds of every supported board, each target once, in board order.
List<(String, String)> firmwareBuilds(Catalog catalog) {
  final seen = <String>{};
  return [
    for (final b in catalog.boards)
      for (final fqbn in b.firmwareFqbns)
        if (seen.add(fqbn)) (b.firmware.profile!, fqbn),
  ];
}

/// `firmware/omniden_node/omni_boards.g.h`: each profile's table as C.
String firmwareHeader(Catalog catalog) {
  final tables = firmwareTables(catalog);
  final out = StringBuffer()
    ..writeln(
      '// GENERATED by packages/omniden_catalog/tool/embed_catalog.dart from boards/.',
    )
    ..writeln('// Do not edit. Run: dart run tool/embed_catalog.dart')
    ..writeln('//')
    ..writeln(
      '// Each firmware profile\'s pin table: one capability byte per GPIO from 0,',
    )
    ..writeln(
      '// in the bits of omni::Cap (in 1, out 2, pwm 4, servo 8, adc 16, pullup 32,',
    )
    ..writeln(
      '// strap 64), then its SPI pins (sck, miso, mosi, the SS an SPI master must',
    )
    ..writeln(
      '// keep an output) and its I2C pins (sda, scl), -1 where there are none.',
    )
    ..writeln('#ifndef OMNI_BOARDS_G_H')
    ..writeln('#define OMNI_BOARDS_G_H')
    ..writeln()
    ..writeln('#include <stdint.h>')
    ..writeln()
    ..writeln('#ifdef __AVR__')
    ..writeln('#include <avr/pgmspace.h>')
    ..writeln('#define OMNI_GEN_FLASH PROGMEM')
    ..writeln('#else')
    ..writeln('#define OMNI_GEN_FLASH')
    ..writeln('#endif')
    ..writeln()
    ..writeln(
      '// Every firmware build, one "fqbn <profile>: <fqbn>" line each, which',
    )
    ..writeln('// check.sh builds and holds to the board\'s size limits.');
  for (final (profile, fqbn) in firmwareBuilds(catalog)) {
    out.writeln('// fqbn $profile: $fqbn');
  }
  for (final b in catalog.boards) {
    if (b.firmware.leaveOut.isEmpty) continue;
    out
      ..writeln()
      ..writeln('// ${b.name} (${b.firmware.macro}) leaves out, to fit:')
      ..writeln('#if defined(${b.firmware.macro})');
    for (final l in b.firmware.leaveOut) {
      out.writeln('#define ${firmwareFeatures[l.feature]} 0  // ${l.feature}');
    }
    out.writeln('#endif');
  }
  out
    ..writeln()
    ..writeln('namespace omni {')
    ..writeln('namespace gen {');
  for (final t in tables.values) {
    final name = t.profile.toUpperCase();
    out
      ..writeln()
      ..writeln(
        '// ${t.board.name}, boards/${t.board.id}.board.yaml. Also: '
        '${[for (final b in catalog.firmwareBoards(t.profile).skip(1)) b.id].join(', ').ifEmpty('none')}.',
      )
      ..writeln('static const uint8_t ${name}_PINS = ${t.caps.length};')
      ..writeln(
        'static const uint8_t ${name}_CAPS[${t.caps.length}] OMNI_GEN_FLASH = {',
      );
    for (var i = 0; i < t.caps.length; i += 8) {
      final chunk = t.caps.sublist(
        i,
        i + 8 > t.caps.length ? t.caps.length : i + 8,
      );
      out.writeln('    ${chunk.map((c) => '$c,').join(' ')}  // GPIO $i');
    }
    out
      ..writeln('};')
      ..writeln('static const int8_t ${name}_SPI[4] = {${t.spi.join(', ')}};')
      ..writeln('static const int8_t ${name}_I2C[2] = {${t.i2c.join(', ')}};');
  }
  out
    ..writeln()
    ..writeln('}  // namespace gen')
    ..writeln('}  // namespace omni')
    ..writeln()
    ..writeln('#endif  // OMNI_BOARDS_G_H');
  return out.toString();
}

/// The markers around each section of the firmware README that the
/// catalogue writes.
const readmeSections = ['boards', 'pins', 'cores', 'leave_out'];

String readmeStart(String section) =>
    '<!-- $section: generated by packages/omniden_catalog/tool/embed_catalog.dart -->';
String readmeEnd(String section) => '<!-- end of $section -->';

/// The firmware README's generated sections, by name: `boards`, the build
/// target of every board the firmware runs on; `pins`, each profile's boot
/// pins and the pins it never offers; `cores`, the install line for every
/// core those builds need; `leave_out`, the features a board's build
/// leaves out to fit, and why.
Map<String, String> firmwareReadme(Catalog catalog) {
  final supported = [
    for (final b in catalog.boards)
      if (b.firmware.supported) b,
  ];
  final cores = {for (final b in supported) b.toolchains.arduino!.core};
  final pins = <String>[
    '| Board | Strapping pins offered | Never offered |',
    '| --- | --- | --- |',
  ];
  for (final t in firmwareTables(catalog).values) {
    final b = t.board;
    final strap = [
      for (var g = 0; g < t.caps.length; g++)
        if (t.caps[g] & FirmwareCap.strap != 0) g,
    ];
    final never = <String, List<int>>{};
    for (final g in b.gpios) {
      final pin = b.pins[g]!;
      if (firmwareCaps(b, pin) != 0) continue;
      final why = pin.has(PinCap.serial)
          ? 'the USB serial port'
          : pin.has(PinCap.usb)
          ? 'USB'
          : pin.has(PinCap.flash)
          ? 'flash or PSRAM'
          : pin.has(PinCap.radio)
          ? 'the radio'
          : pin.has(PinCap.reserved)
          ? 'kept by the board'
          : 'an ADC Wi-Fi shares';
      never.putIfAbsent(why, () => []).add(g);
    }
    pins.add(
      '| ${b.name} | ${strap.isEmpty ? 'none' : gpioList(strap)} | '
      '${[for (final MapEntry(key: why, value: gs) in never.entries) '${gpioList(gs)} ($why)'].join(', ')} |',
    );
  }
  return {
    'boards': [
      '| Board | FQBN |',
      '| --- | --- |',
      for (final b in supported)
        if (b.firmware.builds.isEmpty)
          '| ${b.name} | `${b.firmwareFqbn}` |'
        else
          for (final build in b.firmware.builds)
            '| ${b.name}${build.note == null ? '' : ', ${build.note}'} | `${build.fqbn}` |',
    ].join('\n'),
    'leave_out': [
      '| Board | Leaves out | Why |',
      '| --- | --- | --- |',
      for (final b in supported)
        for (final l in b.firmware.leaveOut)
          '| ${b.name} | `${l.feature}` (`${firmwareFeatures[l.feature]}` 0) | ${l.why} |',
    ].join('\n'),
    'pins': pins.join('\n'),
    'cores': [
      '```sh',
      'arduino-cli core install ${cores.join(' ')}',
      '```',
    ].join('\n'),
  };
}

/// [text] with each generated section of the firmware README rewritten.
String withFirmwareReadme(String text, Catalog catalog) {
  final sections = firmwareReadme(catalog);
  var out = text;
  for (final name in readmeSections) {
    final start = out.indexOf(readmeStart(name));
    final end = out.indexOf(readmeEnd(name));
    if (start < 0 || end < start) {
      throw StateError('the firmware README has no $name markers');
    }
    out =
        '${out.substring(0, start)}${readmeStart(name)}\n\n${sections[name]}\n\n'
        '${out.substring(end)}';
  }
  return out;
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
