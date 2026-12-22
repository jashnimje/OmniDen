import 'model.dart';
import 'vocab.dart';

/// The top-level keys of a board file, for checking an `unverified` entry.
const boardFileKeys = {
  'format', 'id', 'name', 'aliases', 'vendor', 'inherits', 'source', //
  'sources', 'unverified', 'notes', 'mcu', 'module', 'memory', 'power',
  'electrical', 'capabilities', 'radios', 'adc', 'dac', 'touch', 'pwm',
  'buses', 'pins', 'pin_aliases', 'leds', 'buttons', 'physical',
  'toolchains', 'flash', 'debug', 'simulate', 'interp', 'firmware',
  'release', 'suggest',
};

/// What a loaded board still gets wrong against the conformance rules in
/// `boards/FORMAT.md`, one line each. Empty when it passes. The loader has
/// already refused anything that breaks the format itself.
List<String> conformanceProblems(Board b) {
  final problems = <String>[];
  String name(int g) => b.pins[g]?.port ?? 'GPIO $g';

  void exists(int? g, String where) {
    if (g != null && !b.pins.containsKey(g)) {
      problems.add('$where names ${name(g)}, which is not in pins');
    }
  }

  void capable(int g, String where, {bool input = false}) {
    final p = b.pins[g];
    if (p == null) {
      problems.add('$where names ${name(g)}, which is not in pins');
    } else if (p.kept) {
      problems.add('$where is ${name(g)}, which the board keeps for itself');
    } else if (!p.has(PinCap.digital) && !(input && p.has(PinCap.inputOnly))) {
      problems.add(
        '$where is ${name(g)}, which cannot ${input ? 'read' : 'drive'} a digital signal',
      );
    }
  }

  for (final (i, bus) in b.buses.i2c.indexed) {
    capable(bus.sda, 'buses.i2c[$i].sda');
    capable(bus.scl, 'buses.i2c[$i].scl');
  }
  for (final (i, bus) in b.buses.spi.indexed) {
    capable(bus.mosi, 'buses.spi[$i].mosi');
    capable(bus.sck, 'buses.spi[$i].sck');
    capable(bus.miso, 'buses.spi[$i].miso', input: true);
    if (bus.ss case final ss?) capable(ss, 'buses.spi[$i].ss');
  }
  for (final (i, bus) in b.buses.uart.indexed) {
    capable(bus.tx, 'buses.uart[$i].tx');
    capable(bus.rx, 'buses.uart[$i].rx', input: true);
  }
  for (final (i, l) in b.leds.indexed) {
    exists(l.gpio, 'leds[$i].gpio');
    exists(l.enableGpio, 'leds[$i].enable_gpio');
  }
  for (final (i, btn) in b.buttons.indexed) {
    exists(btn.gpio, 'buttons[$i].gpio');
  }
  final suggest = b.suggest;
  if (suggest != null) {
    for (final g in [
      ...suggest.digital,
      ...suggest.analog,
      ...?suggest.servo,
    ]) {
      if (b.pins[g]?.kept ?? false) {
        problems.add(
          'suggest offers ${name(g)}, which the board keeps for itself',
        );
      }
    }
  }
  for (final e in b.physical.entries) {
    exists(e.gpio, 'physical row pin ${e.label}');
  }
  for (final r in b.physical.rows) {
    final real = r.pins.where((e) => !e.isGap).length;
    if (real != r.count) {
      problems.add(
        'physical row ${r.id} lists $real pins, not its count ${r.count}',
      );
    }
  }
  final ports = [for (final p in b.pins.values) p.port].nonNulls.toList();
  if (ports.length != ports.toSet().length) {
    problems.add('two pins share a port name');
  }
  final console = {
    for (final u in b.buses.uart)
      if (u.console) ...[u.tx, u.rx],
  };
  final serial = b.pinsWith(PinCap.serial).toSet();
  for (final g in serial.difference(console)) {
    problems.add('${name(g)} is marked serial, but no console UART uses it');
  }
  for (final g in console.difference(serial)) {
    problems.add('${name(g)} is on the console UART, but is not marked serial');
  }
  final widths = b.interp;
  if ((widths?.intBits == null || widths?.charSigned == null) &&
      !b.unverified.contains('interp')) {
    problems.add(
      'its C type widths come from no toolchain, so unverified must list interp',
    );
  }
  if (b.toolchains.isEmpty) problems.add('no toolchain builds for it');
  if (b.flash.methods.isEmpty) problems.add('no flasher puts a program on it');
  if (!b.source.startsWith('https://')) {
    problems.add('its source is not an https URL');
  }
  for (final key in b.unverified) {
    if (!boardFileKeys.contains(key.split('.').first)) {
      problems.add('unverified names $key, which is no key of the format');
    }
  }
  return problems;
}
