/// Reads board files into [Board]s, checking every rule in
/// `boards/FORMAT.md` on the way.
library;

import 'package:yaml/yaml.dart';

import 'model.dart';
import 'vocab.dart';

/// A board file that breaks a rule of the format.
class CatalogException implements Exception {
  CatalogException(this.file, this.message);

  final String file;
  final String message;

  @override
  String toString() => '$file: $message';
}

/// The suffix every board file has.
const boardFileSuffix = '.board.yaml';

/// The format version this reader takes.
const boardFormat = 1;

/// Keys a board never takes from the board it inherits: what it is called
/// and where its facts come from, and whether each runtime supports it,
/// which a second module or revision has to say for itself.
const _notInherited = {
  'format',
  'id',
  'name',
  'aliases',
  'inherits',
  'source',
  'sources',
  'notes',
  'simulate',
  'firmware',
  'release',
};

/// Keys merged one level deep with the parent's, the child winning on each
/// key. Every other key the child gives replaces the parent's whole.
const _mergedKeys = {'pins', 'interp'};

/// Physical keys a file may leave out only when it lists them as
/// unverified.
const physicalFacts = {
  'physical.size_mm',
  'physical.pitch_mm',
  'physical.row_spacing_in',
  'physical.breadboard',
};

/// Parses each YAML source, keyed by file name, into a plain map.
Map<String, Map<String, Object?>> readSources(Map<String, String> sources) {
  final out = <String, Map<String, Object?>>{};
  for (final MapEntry(key: file, value: text) in sources.entries) {
    final Object? doc;
    try {
      doc = loadYaml(text);
    } on YamlException catch (e) {
      throw CatalogException(file, 'is not valid YAML: ${e.message}');
    }
    if (doc is! YamlMap) throw CatalogException(file, 'is not a YAML map');
    out[file] = _plain(doc) as Map<String, Object?>;
  }
  return out;
}

Object? _plain(Object? node) => switch (node) {
  YamlMap m => <String, Object?>{
    for (final e in m.entries) '${e.key}': _plain(e.value),
  },
  YamlList l => [for (final v in l) _plain(v)],
  _ => node,
};

/// Each raw board with its parent's keys filled in.
Map<String, Map<String, Object?>> resolveInheritance(
  Map<String, Map<String, Object?>> raw,
) {
  final byId = <String, (String, Map<String, Object?>)>{};
  for (final MapEntry(key: file, value: map) in raw.entries) {
    final id = map['id'];
    if (id is! String) throw CatalogException(file, 'id is missing');
    if (byId.containsKey(id)) {
      throw CatalogException(file, 'id $id is also in ${byId[id]!.$1}');
    }
    byId[id] = (file, map);
  }
  final done = <String, Map<String, Object?>>{};
  Map<String, Object?> resolve(String id, List<String> seen) {
    if (done[id] case final m?) return m;
    final (file, map) = byId[id]!;
    final parentId = map['inherits'];
    if (parentId == null) return done[id] = map;
    if (parentId is! String || !byId.containsKey(parentId)) {
      throw CatalogException(file, 'inherits $parentId, which is no board');
    }
    if (seen.contains(parentId)) {
      throw CatalogException(
        file,
        'inherits in a loop: ${[...seen, parentId].join(' -> ')}',
      );
    }
    final parent = resolve(parentId, [...seen, parentId]);
    final merged = <String, Object?>{
      for (final e in parent.entries)
        if (!_notInherited.contains(e.key)) e.key: e.value,
    };
    for (final MapEntry(:key, :value) in map.entries) {
      final base = merged[key];
      merged[key] = key == 'pins' && base is Map && value is Map
          ? _mergePins(base, value)
          : _mergedKeys.contains(key) && base is Map && value is Map
          ? <String, Object?>{...base, ...value}
          : value;
    }
    // A fact the parent could not confirm stays unconfirmed in a board that
    // takes it, and is dropped when the board gives that block itself.
    bool restated(Object? k) {
      final block = '$k'.split('.').first;
      return map.containsKey(block) && !_mergedKeys.contains(block);
    }

    final inherited = [
      for (final k in (parent['unverified'] as List?) ?? const [])
        if (!restated(k)) k,
    ];
    if (inherited.isNotEmpty) {
      merged['unverified'] = {
        ...inherited,
        ...(map['unverified'] as List?) ?? const [],
      }.toList();
    }
    return done[id] = merged;
  }

  return {
    for (final MapEntry(key: id, value: (file, _)) in byId.entries)
      file: resolve(id, [id]),
  };
}

final _portPin = RegExp(r'^P([A-Z])(\d{1,2})$');
final _nrfPin = RegExp(r'^P(\d)\.(\d{1,2})$');
final _renesasPin = RegExp(r'^P(\d)(\d\d)$');

/// Where each form of port name starts counting, so a board keyed by its
/// core's numbers can still list a pin by port name (a SAMD board's PA24,
/// an RA4M1's P501) without the two colliding.
const portNameBase = 1000;
const nrfNameBase = 2000;
const renesasNameBase = 3000;

/// The GPIO number of a pin reference: a number, or a port name. Port names
/// count 32 to a port from their own base: `PA0` to `PZ31` from 1000 (PB5
/// is 1037), the nRF `P0.13` and `P1.02` from 2000 (P1.02 is 2034), and
/// the Renesas `P000` to `P915` from 3000 (P501 is 3161). Null when [ref]
/// is none of these.
int? gpioOfRef(Object? ref) {
  if (ref is int) return ref >= 0 && ref < portNameBase ? ref : null;
  if (ref is! String) return null;
  final asInt = int.tryParse(ref);
  if (asInt != null) return gpioOfRef(asInt);
  final p = _portPin.firstMatch(ref);
  if (p != null) {
    final bit = int.parse(p.group(2)!);
    return bit < 32
        ? portNameBase + (p.group(1)!.codeUnitAt(0) - 65) * 32 + bit
        : null;
  }
  final n = _nrfPin.firstMatch(ref);
  if (n != null) {
    final bit = int.parse(n.group(2)!);
    return bit < 32 ? nrfNameBase + int.parse(n.group(1)!) * 32 + bit : null;
  }
  final r = _renesasPin.firstMatch(ref);
  if (r != null) {
    final bit = int.parse(r.group(2)!);
    return bit < 16
        ? renesasNameBase + int.parse(r.group(1)!) * 32 + bit
        : null;
  }
  return null;
}

/// The GPIOs a `pins` key names: one, or each of a range. Empty for a key
/// that is neither, which the loader then refuses.
List<int> _keyGpios(String key) {
  final range = _rangeKey.firstMatch(key);
  if (range != null) {
    final from = int.parse(range.group(1)!);
    final to = int.parse(range.group(2)!);
    return [for (var g = from; g <= to; g++) g];
  }
  final g = gpioOfRef(key);
  return g == null ? const [] : [g];
}

/// A child's pins over its parent's. Each GPIO the child names drops out of
/// the parent's entries, a parent range splitting around it, so the child's
/// entry is the whole of what that pin can do.
Map<String, Object?> _mergePins(
  Map<Object?, Object?> parent,
  Map<Object?, Object?> child,
) {
  final taken = {for (final k in child.keys) ..._keyGpios('$k')};
  final out = <String, Object?>{};
  for (final MapEntry(:key, :value) in parent.entries) {
    final gpios = _keyGpios('$key');
    if (!gpios.any(taken.contains)) {
      out['$key'] = value;
      continue;
    }
    for (final g in gpios) {
      if (!taken.contains(g)) out['$g'] = value;
    }
  }
  for (final e in child.entries) {
    out['${e.key}'] = e.value;
  }
  return out;
}

/// One map in a board file, with the path to it for errors.
class _Node {
  _Node(this.file, this.path, this.map, Set<String> allowed) {
    for (final key in map.keys) {
      if (!allowed.contains(key)) {
        throw CatalogException(
          file,
          '${_at(key)} is not a key of format $boardFormat',
        );
      }
    }
  }

  final String file;
  final String path;
  final Map<String, Object?> map;

  String _at(String key) => path.isEmpty ? key : '$path.$key';

  Never fail(String key, String what) =>
      throw CatalogException(file, '${_at(key)} $what');

  bool hasKey(String key) => map[key] != null;

  String str(String key) => optStr(key) ?? fail(key, 'is missing');

  String? optStr(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is String) return v;
    if (v is num || v is bool) return '$v';
    fail(key, 'must be text');
  }

  int integer(String key) => optInt(key) ?? fail(key, 'is missing');

  int? optInt(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is int) return v;
    fail(key, 'must be a whole number');
  }

  double number(String key) => optNumber(key) ?? fail(key, 'is missing');

  double? optNumber(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is num) return v.toDouble();
    fail(key, 'must be a number');
  }

  bool flag(String key, {bool otherwise = false}) => optFlag(key) ?? otherwise;

  bool? optFlag(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is bool) return v;
    fail(key, 'must be true or false');
  }

  List<Object?> list(String key) {
    final v = map[key];
    if (v == null) return const [];
    if (v is List) return v;
    fail(key, 'must be a list');
  }

  List<String> strings(String key) => [
    for (final (i, v) in list(key).indexed)
      if (v is String) v else fail('$key[$i]', 'must be text'),
  ];

  (double, double)? pair(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is List && v.length == 2 && v.every((e) => e is num)) {
      return ((v[0] as num).toDouble(), (v[1] as num).toDouble());
    }
    fail(key, 'must be a list of two numbers');
  }

  Map<String, Object?> rawMap(String key) {
    final v = map[key];
    if (v == null) return const {};
    if (v is Map<String, Object?>) return v;
    fail(key, 'must be a map');
  }

  _Node? child(String key, Set<String> allowed) {
    final v = map[key];
    if (v == null) return null;
    if (v is! Map<String, Object?>) fail(key, 'must be a map');
    return _Node(file, _at(key), v, allowed);
  }

  _Node need(String key, Set<String> allowed) =>
      child(key, allowed) ?? fail(key, 'is missing');

  List<_Node> children(String key, Set<String> allowed) => [
    for (final (i, v) in list(key).indexed)
      if (v is Map<String, Object?>)
        _Node(file, '${_at(key)}[$i]', v, allowed)
      else
        fail('$key[$i]', 'must be a map'),
  ];

  String oneOf(String key, Set<String> values) {
    final v = str(key);
    if (!values.contains(v)) {
      fail(key, 'is $v, not one of ${values.join(', ')}');
    }
    return v;
  }

  String? optOneOf(String key, Set<String> values) =>
      hasKey(key) ? oneOf(key, values) : null;
}

final _idPattern = RegExp(r'^[a-z][a-z0-9_]*$');
final _usbPattern = RegExp(r'^([0-9a-f]{4}):([0-9a-f]{4})$');
final _rangeKey = RegExp(r'^(\d+)-(\d+)$');
final _hexValue = RegExp(r'^0x[0-9a-f]+$');

const _topKeys = {
  'format', 'id', 'name', 'aliases', 'vendor', 'inherits', 'source', //
  'sources', 'unverified', 'notes', 'mcu', 'module', 'memory', 'power',
  'electrical', 'capabilities', 'radios', 'adc', 'dac', 'touch', 'pwm',
  'buses', 'pins', 'pin_aliases', 'leds', 'buttons', 'physical',
  'toolchains', 'flash', 'debug', 'simulate', 'interp', 'firmware',
  'release', 'suggest',
};

/// Reads one resolved board map from [file] into a [Board], checking every
/// rule that concerns one board alone.
Board parseBoard(String file, Map<String, Object?> map) {
  final top = _Node(file, '', map, _topKeys);
  if (top.optInt('format') != boardFormat) {
    top.fail('format', 'must be $boardFormat');
  }
  final id = top.str('id');
  if (!_idPattern.hasMatch(id)) top.fail('id', 'must be lower snake case');
  if (file.endsWith(boardFileSuffix) && file != '$id$boardFileSuffix') {
    top.fail('id', 'is $id, so the file must be $id$boardFileSuffix');
  }
  final source = top.str('source');
  if (!source.startsWith('https://')) {
    top.fail('source', 'must be an https URL');
  }
  for (final (i, s) in top.strings('sources').indexed) {
    if (!s.startsWith('https://')) {
      top.fail('sources[$i]', 'must be an https URL');
    }
  }
  final unverified = top.strings('unverified');

  final pins = _pins(top);
  int gpio(_Node node, String key) {
    final raw = node.map[key];
    if (raw == null) node.fail(key, 'is missing');
    final g =
        gpioOfRef(raw) ??
        node.fail(key, 'must be a GPIO number or a port name like PA5');
    if (!pins.containsKey(g)) {
      node.fail(key, 'is GPIO $raw, which is not in pins');
    }
    return g;
  }

  int? optGpio(_Node node, String key) =>
      node.hasKey(key) ? gpio(node, key) : null;

  final mcuNode = top.need('mcu', {
    'part',
    'chip',
    'family',
    'arch',
    'core',
    'cores',
    'clock_mhz',
    'stepping',
    'errata',
  });
  final mcu = Mcu(
    part: mcuNode.str('part'),
    chip: mcuNode.str('chip'),
    family: mcuNode.oneOf('family', mcuFamilies),
    arch: mcuNode.oneOf('arch', mcuArchs),
    core: mcuNode.optStr('core'),
    cores: mcuNode.optInt('cores') ?? 1,
    clockMhz: mcuNode.number('clock_mhz'),
    stepping: mcuNode.optStr('stepping'),
    errata: [
      for (final e in mcuNode.children('errata', {'id', 'stepping', 'note'}))
        Erratum(
          id: e.str('id'),
          stepping: e.optStr('stepping'),
          note: e.str('note'),
        ),
    ],
  );

  final moduleNode = top.child('module', {'id', 'part', 'variants'});
  final module = moduleNode == null
      ? null
      : Module(
          id: moduleNode.str('id'),
          part: moduleNode.str('part'),
          variants: [
            for (final v in moduleNode.children('variants', {
              'id',
              'part',
              'board',
              'note',
            }))
              ModuleVariant(
                id: v.str('id'),
                part: v.str('part'),
                board: v.optStr('board'),
                note: v.optStr('note'),
              ),
          ],
        );

  final memNode = top.child('memory', {
    'flash_kb',
    'sram_kb',
    'psram_kb',
    'eeprom_bytes',
  });
  final memory = memNode == null
      ? const Memory()
      : Memory(
          flashKb: memNode.optInt('flash_kb'),
          sramKb: memNode.optNumber('sram_kb'),
          psramKb: memNode.optInt('psram_kb'),
          eepromBytes: memNode.optInt('eeprom_bytes'),
        );

  final powerNode = top.need('power', {
    'logic_volts',
    'vin_volts',
    'input_volts',
    'five_volt_tolerant',
  });
  final power = Power(
    logicVolts: powerNode.number('logic_volts'),
    vinVolts: powerNode.optNumber('vin_volts'),
    inputVolts: powerNode.pair('input_volts'),
    fiveVoltTolerant: powerNode.flag('five_volt_tolerant'),
  );

  final elNode = top.child('electrical', {
    'family', 'output_ohms', 'rated_ma', 'max_ma', 'pull_up_ohms', //
    'pull_down_ohms', 'max_input_volts',
  });
  final electrical = elNode == null
      ? null
      : Electrical(
          family: elNode.str('family'),
          outputOhms: elNode.number('output_ohms'),
          ratedMa: elNode.number('rated_ma'),
          maxMa: elNode.number('max_ma'),
          pullUpOhms: elNode.number('pull_up_ohms'),
          pullDownOhms: elNode.optNumber('pull_down_ohms'),
          maxInputVolts: elNode.optNumber('max_input_volts'),
        );

  final capabilities = <BoardCap>{};
  for (final (i, wire) in top.strings('capabilities').indexed) {
    if (wire == 'omni_firmware') {
      top.fail(
        'capabilities[$i]',
        'is omni_firmware, which the firmware block answers',
      );
    }
    final cap =
        BoardCap.parse(wire) ??
        top.fail('capabilities[$i]', 'is $wire, not a board capability');
    if (!capabilities.add(cap)) {
      top.fail('capabilities[$i]', 'lists $wire twice');
    }
  }
  if (capabilities.isEmpty) top.fail('capabilities', 'is missing');

  final radios = <BoardCap, String>{};
  for (final MapEntry(:key, :value) in top.rawMap('radios').entries) {
    final cap = BoardCap.parse(key);
    if (cap == null || !BoardCap.radios.contains(cap)) {
      top.fail('radios.$key', 'is not a radio');
    }
    radios[cap] = value is String
        ? value
        : top.fail('radios.$key', 'must be text');
  }

  final adcNode = top.child('adc', {
    'bits',
    'units',
    'attenuation',
    'default_attenuation',
    'full_scale',
    'input_ohms',
  });
  Adc? adc;
  if (adcNode != null) {
    final units = <int, AdcUnitState>{};
    for (final MapEntry(:key, :value) in adcNode.rawMap('units').entries) {
      final unit =
          int.tryParse(key) ??
          adcNode.fail('units.$key', 'must be a unit number');
      units[unit] =
          (value is String ? AdcUnitState.parse(value) : null) ??
          adcNode.fail(
            'units.$key',
            'is $value, not ok, blocked_by_wifi or unusable',
          );
    }
    if (units.isEmpty) adcNode.fail('units', 'is missing');
    final ranges = <AdcRange>[
      for (final (i, r) in adcNode.list('attenuation').indexed)
        if (r is List && r.length == 3 && r.every((e) => e is num))
          (
            db: (r[0] as num).toDouble(),
            low: (r[1] as num).toDouble(),
            high: (r[2] as num).toDouble(),
          )
        else
          adcNode.fail(
            'attenuation[$i]',
            'must be [dB, low volts, high volts]',
          ),
    ];
    final fullScale = adcNode.optNumber('full_scale');
    if (fullScale != null && ranges.isNotEmpty) {
      adcNode.fail('full_scale', 'and attenuation cannot both be given');
    }
    final defaultAtt = adcNode.optInt('default_attenuation') ?? 0;
    if (ranges.isNotEmpty && (defaultAtt < 0 || defaultAtt >= ranges.length)) {
      adcNode.fail('default_attenuation', 'must index attenuation');
    }
    adc = Adc(
      bits: adcNode.integer('bits'),
      units: units,
      attenuation: ranges,
      defaultAttenuation: defaultAtt,
      fullScale: fullScale,
      inputOhms: adcNode.optNumber('input_ohms'),
    );
  }

  final dacBits = top.child('dac', {'bits'})?.integer('bits');
  final touchRises =
      top.child('touch', {'rises_with_finger'})?.flag('rises_with_finger') ??
      false;
  final pwmNode = top.child('pwm', {'kind', 'channels', 'max_bits', 'groups'});
  final pwm = pwmNode == null
      ? null
      : Pwm(
          kind: pwmNode.oneOf('kind', pwmKinds),
          channels: pwmNode.optInt('channels'),
          maxBits: pwmNode.optInt('max_bits'),
          groups: pwmNode.optInt('groups') ?? 1,
        );
  if (pwm != null &&
      (pwm.groups < 1 ||
          (pwm.channels != null && pwm.channels! % pwm.groups != 0))) {
    pwmNode!.fail('groups', 'must split the channels evenly');
  }

  final busNode = top.child('buses', {'i2c', 'spi', 'uart'});
  final buses = busNode == null
      ? const Buses()
      : Buses(
          i2c: [
            for (final b in busNode.children('i2c', {'sda', 'scl'}))
              I2cBus(sda: gpio(b, 'sda'), scl: gpio(b, 'scl')),
          ],
          spi: [
            for (final b in busNode.children('spi', {
              'mosi',
              'miso',
              'sck',
              'ss',
              'ss_output',
            }))
              SpiBus(
                mosi: gpio(b, 'mosi'),
                miso: gpio(b, 'miso'),
                sck: gpio(b, 'sck'),
                ss: optGpio(b, 'ss'),
                ssOutput: b.flag('ss_output'),
              ),
          ],
          uart: [
            for (final b in busNode.children('uart', {
              'port',
              'tx',
              'rx',
              'console',
            }))
              Uart(
                port: b.integer('port'),
                tx: gpio(b, 'tx'),
                rx: gpio(b, 'rx'),
                console: b.flag('console'),
              ),
          ],
        );

  final pinAliases = <String, int>{};
  for (final MapEntry(:key, :value) in top.rawMap('pin_aliases').entries) {
    if (key != key.toUpperCase()) {
      top.fail('pin_aliases.$key', 'must be upper case');
    }
    final g = gpioOfRef(value);
    if (g == null || !pins.containsKey(g)) {
      top.fail('pin_aliases.$key', 'must be a GPIO in pins');
    }
    pinAliases[key] = g;
  }

  final leds = [
    for (final l in top.children('leds', {
      'gpio',
      'radio_pin',
      'enable_gpio',
      'kind',
      'active',
      'note',
    }))
      () {
        final g = optGpio(l, 'gpio');
        final radioPin = l.optInt('radio_pin');
        if ((g == null) == (radioPin == null)) {
          l.fail('gpio', 'or radio_pin, one of them, is needed');
        }
        if (g != null && !pins[g]!.has(PinCap.led)) {
          l.fail('gpio', 'is GPIO $g, which pins does not mark led');
        }
        return Led(
          gpio: g,
          radioPin: radioPin,
          enableGpio: optGpio(l, 'enable_gpio'),
          kind: l.oneOf('kind', ledKinds),
          active: l.oneOf('active', ledLevels),
          note: l.optStr('note'),
        );
      }(),
  ];
  for (final g in pins.keys) {
    if (pins[g]!.has(PinCap.led) && !leds.any((l) => l.gpio == g)) {
      throw CatalogException(
        file,
        'pins.$g is marked led, but leds does not list it',
      );
    }
  }
  final buttons = [
    for (final b in top.children('buttons', {'name', 'gpio'}))
      Button(name: b.str('name'), gpio: optGpio(b, 'gpio')),
  ];

  final physical = _physical(top, pins, unverified);
  final toolchains = _toolchains(top);
  final flash = _flash(top);
  final debug = _debug(top, gpio);

  final simNode = top.need('simulate', {'paths', 'why'});
  final simulate = Simulate(
    paths: [
      for (final p in simNode.children('paths', {
        'path',
        'model',
        'fidelity',
        'status',
      }))
        SimTarget(
          path:
              SimPath.parse(p.str('path')) ??
              p.fail('path', 'is not chip or interp'),
          fidelity:
              Fidelity.parse(p.str('fidelity')) ??
              p.fail('fidelity', 'is not cycle, instruction or source'),
          model: p.optStr('model'),
          ready:
              (p.optOneOf('status', {'ready', 'planned'}) ?? 'ready') ==
              'ready',
        ),
    ],
    why: simNode.optStr('why'),
  );
  for (final (i, p) in simulate.paths.indexed) {
    if (p.path == SimPath.chip && p.model == null) {
      simNode.fail('paths[$i].model', 'is missing');
    }
  }
  if (simulate.ready.isEmpty && simulate.why == null) {
    simNode.fail('why', 'is needed when no path is ready');
  }
  final interp = _withWidths(
    top,
    _interp(top, complete: simulate.has(SimPath.interp)),
    toolchainWidths(arch: mcu.arch, family: mcu.family),
  );
  if (simulate.has(SimPath.interp) &&
      capabilities.contains(BoardCap.touch) &&
      interp?.touchBits == null) {
    top.fail(
      'interp.touch_bits',
      'is needed on a touch board the interpreter runs',
    );
  }
  _checkCharSigned(top, toolchainWidths(arch: mcu.arch, family: mcu.family));

  final fwNode = top.need('firmware', {
    'supported',
    'profile',
    'fqbn',
    'builds',
    'macro',
    'leave_out',
    'image',
    'image_name',
    'why',
  });
  final firmware = Firmware(
    supported: fwNode.flag('supported'),
    profile: fwNode.optStr('profile'),
    fqbn: fwNode.optStr('fqbn'),
    builds: [
      for (final b in fwNode.children('builds', {'fqbn', 'note'}))
        FirmwareBuild(fqbn: b.str('fqbn'), note: b.optStr('note')),
    ],
    macro: fwNode.optStr('macro'),
    leaveOut: [
      for (final l in fwNode.children('leave_out', {'feature', 'why'}))
        LeftOut(
          feature: l.oneOf('feature', firmwareFeatures.keys.toSet()),
          why: l.str('why'),
        ),
    ],
    image: fwNode.optStr('image'),
    imageName: fwNode.optStr('image_name'),
    why: fwNode.optStr('why'),
  );
  if (firmware.fqbn != null && firmware.builds.isNotEmpty) {
    fwNode.fail('fqbn', 'and builds cannot both be given');
  }
  if (firmware.leaveOut.isNotEmpty && firmware.macro == null) {
    fwNode.fail('macro', 'is needed to key leave_out on');
  }
  if (firmware.macro != null &&
      !RegExp(r'^[A-Z][A-Z0-9_]*$').hasMatch(firmware.macro!)) {
    fwNode.fail('macro', 'must be a C macro name');
  }
  if (firmware.supported && firmware.profile == null) {
    fwNode.fail('profile', 'is needed on a supported board');
  }
  if (!firmware.supported && firmware.why == null) {
    fwNode.fail('why', 'is needed on a board the firmware does not support');
  }
  if (!firmware.supported &&
      (firmware.profile != null || firmware.image != null)) {
    fwNode.fail('profile', 'and image are only for a supported board');
  }

  final relNode = top.child('release', {'samples', 'samples_name', 'lessons'});
  final release = relNode == null
      ? const Release()
      : Release(
          samples: relNode.flag('samples'),
          samplesName: relNode.optStr('samples_name'),
          lessons: relNode.flag('lessons'),
        );
  if (release.samples && toolchains.arduino == null) {
    top.fail('release.samples', 'needs toolchains.arduino');
  }

  final sugNode = top.child('suggest', {'digital', 'analog', 'servo'});
  Suggest? suggest;
  if (sugNode != null) {
    List<int> checked(String key) => [
      for (final v in sugNode.list(key))
        if (gpioOfRef(v) case final g? when pins.containsKey(g))
          g
        else
          sugNode.fail(key, 'names GPIO $v, which is not in pins'),
    ];
    suggest = Suggest(
      digital: checked('digital'),
      analog: checked('analog'),
      servo: sugNode.hasKey('servo') ? checked('servo') : null,
    );
  }

  final board = Board(
    file: file,
    id: id,
    name: top.str('name'),
    vendor: top.str('vendor'),
    aliases: top.strings('aliases'),
    inherits: top.optStr('inherits'),
    source: source,
    sources: top.strings('sources'),
    unverified: unverified,
    notes: top.strings('notes'),
    mcu: mcu,
    module: module,
    memory: memory,
    power: power,
    electrical: electrical,
    capabilities: capabilities,
    radios: radios,
    adc: adc,
    dacBits: dacBits,
    touchRisesWithFinger: touchRises,
    pwm: pwm,
    buses: buses,
    pins: pins,
    pinAliases: pinAliases,
    leds: leds,
    buttons: buttons,
    physical: physical,
    toolchains: toolchains,
    flash: flash,
    debug: debug,
    simulate: simulate,
    interp: interp,
    firmware: firmware,
    release: release,
    suggest: suggest,
  );
  _checkBacking(board);
  return board;
}

Map<int, Pin> _pins(_Node top) {
  final raw = top.rawMap('pins');
  if (raw.isEmpty) top.fail('pins', 'is missing');
  final caps = <int, Set<PinCap>>{};
  final facts = <int, Map<String, Object?>>{};
  // A GPIO named by two single keys, such as 0 and PA0, is a typo.
  final singleKey = <int, String>{};
  for (final MapEntry(:key, :value) in raw.entries) {
    final path = 'pins.$key';
    final List<int> gpios;
    final range = _rangeKey.firstMatch(key);
    final single = gpioOfRef(key);
    String? portName;
    if (single != null) {
      gpios = [single];
      if (singleKey[single] case final other?) {
        top.fail(path, 'is GPIO $single, which pins.$other already is');
      }
      singleKey[single] = key;
      if (int.tryParse(key) == null) portName = key;
    } else if (range != null) {
      final from = int.parse(range.group(1)!);
      final to = int.parse(range.group(2)!);
      if (to <= from) top.fail(path, 'is a range that does not rise');
      gpios = [for (var g = from; g <= to; g++) g];
    } else {
      top.fail(
        path,
        'must be a GPIO number, a port name like PA5, or a range like 26-32',
      );
    }
    final node = value is List
        ? _Node(top.file, path, {'caps': value}, {'caps'})
        : value is Map<String, Object?>
        ? _Node(top.file, path, value, {
            'caps',
            'adc',
            'touch',
            'dac',
            'port',
            'why',
            'five_volt_tolerant',
            'max_ma',
            'wired_to',
          })
        : top.fail(path, 'must be a list of capabilities or a map');
    final set = <PinCap>{};
    for (final (i, wire) in node.strings('caps').indexed) {
      if (wire == 'analog_no_wifi') {
        node.fail('caps[$i]', 'is analog_no_wifi, which comes from adc.units');
      }
      set.add(
        PinCap.parse(wire) ??
            node.fail('caps[$i]', 'is $wire, not a pin capability'),
      );
    }
    if (set.isEmpty) node.fail('caps', 'is missing');
    final adc = node.list('adc');
    if (adc.isNotEmpty && (adc.length != 2 || adc.any((e) => e is! int))) {
      node.fail('adc', 'must be [unit, channel]');
    }
    final port = node.optStr('port');
    if (port != null && portName != null) {
      node.fail('port', 'is the key already');
    }
    final pinFacts = <String, Object?>{
      if (adc.isNotEmpty) 'adc': adc,
      'touch': ?node.optInt('touch'),
      'dac': ?node.optInt('dac'),
      'port': ?(port ?? portName),
      'why': ?node.optStr('why'),
      'five_volt_tolerant': ?node.optFlag('five_volt_tolerant'),
      'max_ma': ?node.optNumber('max_ma'),
      'wired_to': ?node.optStr('wired_to'),
    };
    const shared = {'why', 'five_volt_tolerant', 'max_ma', 'wired_to'};
    if (gpios.length > 1 && pinFacts.keys.any((k) => !shared.contains(k))) {
      node.fail(
        pinFacts.keys.firstWhere((k) => !shared.contains(k)),
        'belongs to one pin, not a range',
      );
    }
    for (final g in gpios) {
      caps.putIfAbsent(g, () => {}).addAll(set);
      final known = facts.putIfAbsent(g, () => {});
      for (final MapEntry(key: k, value: v) in pinFacts.entries) {
        if (known.containsKey(k) && '${known[k]}' != '$v') {
          node.fail(k, 'disagrees with another entry for GPIO $g');
        }
        known[k] = v;
      }
    }
  }
  final out = <int, Pin>{};
  for (final g in caps.keys.toList()..sort()) {
    final f = facts[g]!;
    final c = caps[g]!;
    final path = 'pins.${f['port'] ?? g}';
    if (c.contains(PinCap.digital) && c.contains(PinCap.inputOnly)) {
      top.fail(path, 'cannot be both digital and input_only');
    }
    if (c.contains(PinCap.reserved) && f['why'] == null) {
      top.fail(path, 'is reserved, so it needs a why');
    }
    final adc = f['adc'] as List?;
    if (c.contains(PinCap.analog) != (adc != null)) {
      top.fail(
        path,
        c.contains(PinCap.analog)
            ? 'is analog, so it needs adc'
            : 'has adc, so it must be analog',
      );
    }
    if (c.contains(PinCap.touch) != f.containsKey('touch')) {
      top.fail(path, 'needs both the touch capability and a touch channel');
    }
    if (c.contains(PinCap.dac) != f.containsKey('dac')) {
      top.fail(path, 'needs both the dac capability and a dac channel');
    }
    out[g] = Pin(
      gpio: g,
      caps: Set.unmodifiable(c),
      adcUnit: adc?[0] as int?,
      adcChannel: adc?[1] as int?,
      touch: f['touch'] as int?,
      dac: f['dac'] as int?,
      port: f['port'] as String?,
      why: f['why'] as String?,
      fiveVoltTolerant: f['five_volt_tolerant'] as bool?,
      maxMa: f['max_ma'] as double?,
      wiredTo: f['wired_to'] as String?,
    );
  }
  return out;
}

Physical _physical(_Node top, Map<int, Pin> pins, List<String> unverified) {
  final node = top.need('physical', {
    'size_mm',
    'pitch_mm',
    'row_spacing_in',
    'breadboard',
    'usb',
    'naming',
    'label',
    'rows', //
  });
  for (final key in physicalFacts) {
    if (!node.hasKey(key.substring('physical.'.length)) &&
        !unverified.contains(key)) {
      node.fail(
        key.substring('physical.'.length),
        'is missing, so unverified must list $key',
      );
    }
  }
  final label = node.optStr('label') ?? 'GPIO{gpio}';
  if (!label.contains('{gpio}') && !label.contains('{port}')) {
    node.fail('label', 'must contain {gpio} or {port}');
  }
  final bbNode = node.child('breadboard', {'straddles', 'free_holes'});
  Breadboard? breadboard;
  if (bbNode != null) {
    final holes = [
      for (final (i, v) in bbNode.list('free_holes').indexed)
        if (v is int)
          v
        else
          bbNode.fail('free_holes[$i]', 'must be a whole number'),
    ];
    if (holes.length != 2) bbNode.fail('free_holes', 'must be [left, right]');
    breadboard = Breadboard(
      straddles: bbNode.flag('straddles'),
      freeHoles: (holes[0], holes[1]),
    );
  }
  // A pin keyed by port name has no core number, so its label is the name.
  String labelOf(int g) => g >= portNameBase
      ? pins[g]!.port!
      : label
            .replaceAll('{gpio}', '$g')
            .replaceAll('{port}', pins[g]?.port ?? '$g');
  final rows = <HeaderRow>[];
  for (final r in node.children('rows', {
    'id',
    'side',
    'start',
    'step',
    'count',
    'location',
    'pins',
  })) {
    var number = r.optInt('start') ?? 1;
    final step = r.optInt('step') ?? 1;
    final entries = <HeaderEntry>[];
    for (final (i, e) in r.list('pins').indexed) {
      final at = 'pins[$i]';
      if (e is int || (e is String && gpioOfRef(e) != null)) {
        final g = gpioOfRef(e)!;
        if (!pins.containsKey(g)) {
          r.fail(at, 'is GPIO $e, which is not in pins');
        }
        entries.add(HeaderEntry(number: number, label: labelOf(g), gpio: g));
      } else if (e is Map<String, Object?>) {
        final p = _Node(r.file, '${r.path}.$at', e, {
          'gpio',
          'label',
          'power',
          'gap',
        });
        if (p.flag('gap')) {
          if (e.length != 1) p.fail('gap', 'stands alone');
          entries.add(const HeaderEntry.gap());
          continue;
        }
        int? g;
        if (p.hasKey('gpio')) {
          g =
              gpioOfRef(p.map['gpio']) ??
              p.fail('gpio', 'must be a GPIO number or a port name like PA5');
          if (!pins.containsKey(g)) {
            p.fail('gpio', 'is GPIO ${p.map['gpio']}, which is not in pins');
          }
        }
        final rail = p.hasKey('power')
            ? PowerRail.parse(p.str('power')) ??
                  p.fail('power', 'is not gnd, 3v3, 5v or vin')
            : null;
        if (g != null && rail != null) p.fail('power', 'cannot be on a GPIO');
        entries.add(
          HeaderEntry(
            number: number,
            label:
                p.optStr('label') ??
                (g != null ? labelOf(g) : p.fail('label', 'is missing')),
            gpio: g,
            power: rail,
          ),
        );
      } else {
        r.fail(at, 'must be a GPIO number, a port name or a map');
      }
      number += step;
    }
    if (entries.isEmpty) r.fail('pins', 'is missing');
    final count = r.integer('count');
    final real = entries.where((e) => !e.isGap).length;
    if (count != real) {
      r.fail('count', 'is $count, but the row lists $real pins');
    }
    rows.add(
      HeaderRow(
        id: r.str('id'),
        side: r.oneOf('side', rowSides),
        pins: entries,
        count: count,
        location: r.optOneOf('location', rowLocations) ?? 'edge',
      ),
    );
  }
  if (rows.isEmpty) node.fail('rows', 'is missing');
  return Physical(
    rows: rows,
    usb: node.oneOf('usb', usbSides),
    naming: node.oneOf('naming', pinNamings),
    sizeMm: node.pair('size_mm'),
    pitchMm: node.optNumber('pitch_mm'),
    rowSpacingIn: node.optNumber('row_spacing_in'),
    breadboard: breadboard,
  );
}

Toolchains _toolchains(_Node top) {
  final node = top.child('toolchains', {
    'arduino',
    'platformio',
    'micropython',
    'circuitpython',
    'sdk',
  });
  if (node == null) return const Toolchains();
  final a = node.child('arduino', {
    'package',
    'version',
    'index',
    'fqbn',
    'artifact',
    'char_signed',
    'pin_numbering',
  });
  ArduinoToolchain? arduino;
  if (a != null) {
    final package = a.str('package');
    final fqbn = a.str('fqbn');
    if (!fqbn.startsWith('$package:')) {
      a.fail('fqbn', 'must start with the package $package:');
    }
    final index = a.optStr('index');
    if (index != null && !index.startsWith('https://')) {
      a.fail('index', 'must be an https URL');
    }
    arduino = ArduinoToolchain(
      package: package,
      version: a.str('version'),
      fqbn: fqbn,
      artifact: a.oneOf('artifact', artifacts),
      index: index,
      charSigned: a.optFlag('char_signed'),
      pinNumbering: a.optOneOf('pin_numbering', pinNumberings),
    );
  }
  final pio = node.child('platformio', {'platform', 'board', 'char_signed'});
  final mp = node.child('micropython', {'firmware'});
  final cp = node.child('circuitpython', {'board'});
  final sdk = node.child('sdk', {'name', 'target', 'char_signed'});
  return Toolchains(
    arduino: arduino,
    platformio: pio == null
        ? null
        : Toolchain(
            name: pio.str('platform'),
            target: pio.str('board'),
            charSigned: pio.optFlag('char_signed'),
          ),
    micropython: mp?.str('firmware'),
    circuitpython: cp?.str('board'),
    sdk: sdk == null
        ? null
        : Toolchain(
            name: sdk.str('name'),
            target: sdk.str('target'),
            charSigned: sdk.optFlag('char_signed'),
          ),
  );
}

Flashing _flash(_Node top) {
  final node = top.child('flash', {'methods', 'bootloader', 'usb'});
  if (node == null) return const Flashing();
  String? hex(_Node n, String key) {
    final v = n.optStr(key);
    if (v != null && !_hexValue.hasMatch(v)) {
      n.fail(key, 'must be lower case hex like 0x1000');
    }
    return v;
  }

  return Flashing(
    methods: [
      for (final m in node.children('methods', {
        'method', 'chip', 'baud', 'protocol', 'entry', 'rescan', 'volume', //
        'family_id', 'address', 'tool', 'note',
      }))
        FlashMethod(
          method: m.oneOf('method', flashMethods),
          chip: m.optStr('chip'),
          baud: m.optInt('baud'),
          protocol: m.optStr('protocol'),
          entry: m.optOneOf('entry', flashEntries),
          rescan: m.flag('rescan'),
          volume: m.optStr('volume'),
          familyId: hex(m, 'family_id'),
          address: hex(m, 'address'),
          tool: m.optStr('tool'),
          note: m.optStr('note'),
        ),
    ],
    bootloader: node.optStr('bootloader'),
    usb: [
      for (final u in node.children('usb', {
        'id',
        'port',
        'mode',
        'what',
        'note',
      }))
        () {
          final m =
              _usbPattern.firstMatch(u.str('id')) ??
              u.fail('id', 'must be vid:pid in lower case hex');
          return UsbId(
            vid: int.parse(m.group(1)!, radix: 16),
            pid: int.parse(m.group(2)!, radix: 16),
            port: u.oneOf('port', usbPorts),
            mode: u.optOneOf('mode', usbModes) ?? 'app',
            what: u.optStr('what'),
            note: u.optStr('note'),
          );
        }(),
    ],
  );
}

Debug _debug(_Node top, int Function(_Node, String) gpio) {
  final node = top.child('debug', {'swd', 'jtag'});
  if (node == null) return const Debug();
  DebugPort? port(String key, Set<String> signals) {
    final p = node.child(key, {...signals, 'connector', 'probe'});
    if (p == null) return null;
    final pins = <String, int>{
      for (final s in signals)
        if (p.hasKey(s)) s: gpio(p, s),
    };
    if (pins.isNotEmpty && pins.length != signals.length) {
      p.fail(signals.firstWhere((s) => !pins.containsKey(s)), 'is missing');
    }
    if (pins.isEmpty && !p.hasKey('connector')) {
      p.fail('connector', 'or its GPIOs are needed');
    }
    return DebugPort(
      pins: pins,
      connector: p.optStr('connector'),
      probe: p.optStr('probe'),
    );
  }

  return Debug(
    swd: port('swd', {'swdio', 'swclk'}),
    jtag: port('jtag', {'tck', 'tdo', 'tdi', 'tms'}),
  );
}

/// The interpreter facts. A board with an interpreter path ready needs them
/// all. Any other board gives the widths and may give the rest.
InterpFacts? _interp(_Node top, {required bool complete}) {
  final node = top.child('interp', {
    'name', 'int_bits', 'long_bits', 'double_bits', 'pointer_bytes', //
    'char_signed',
    'chip_model', 'defines', 'pin_names', 'pin_modes', 'interrupt_modes',
    'interrupt_pins', 'eeprom_bytes', 'adc_bits', 'max_ops_per_ms',
    'serial_defaults', 'serial_ports', 'touch_bits', 'adc_widths',
    'deep_sleep_wakeups',
  });
  if (node == null) {
    if (complete) {
      top.fail('interp', 'is needed to simulate on the interpreter');
    }
    return null;
  }
  if (complete) {
    for (final key in [
      'int_bits',
      'double_bits',
      'pointer_bytes',
      'char_signed',
      'name',
      'chip_model',
      'defines',
      'pin_names',
      'pin_modes',
      'interrupt_modes',
      'eeprom_bytes',
      'adc_bits',
      'max_ops_per_ms',
      'serial_ports',
    ]) {
      if (!node.hasKey(key)) {
        node.fail(key, 'is needed to simulate on the interpreter');
      }
    }
  }
  List<int>? ints(String key) => node.hasKey(key)
      ? [
          for (final (i, v) in node.list(key).indexed)
            if (v is int)
              v
            else
              node.fail('$key[$i]', 'must be a whole number'),
        ]
      : null;
  Map<String, int> intMap(String key) => {
    for (final MapEntry(key: k, value: v) in node.rawMap(key).entries)
      k: v is int ? v : node.fail('$key.$k', 'must be a whole number'),
  };
  return InterpFacts(
    name: node.optStr('name'),
    intBits: node.optInt('int_bits'),
    longBits: node.optInt('long_bits'),
    doubleBits: node.optInt('double_bits'),
    pointerBytes: node.optInt('pointer_bytes'),
    charSigned: node.optFlag('char_signed'),
    chipModel: node.optStr('chip_model'),
    defines: {
      for (final MapEntry(key: k, value: v) in node.rawMap('defines').entries)
        k: v is String ? v : node.fail('defines.$k', 'must be text, quoted'),
    },
    pinNames: intMap('pin_names'),
    pinModes: intMap('pin_modes'),
    interruptModes: intMap('interrupt_modes'),
    interruptPins: node.hasKey('interrupt_pins')
        ? [
            for (final (i, v) in node.list('interrupt_pins').indexed)
              if (v is int)
                v
              else
                node.fail('interrupt_pins[$i]', 'must be a whole number'),
          ]
        : null,
    eepromBytes: node.optInt('eeprom_bytes'),
    adcBits: node.optInt('adc_bits'),
    maxOpsPerMs: node.optInt('max_ops_per_ms'),
    serialDefaults: node.flag('serial_defaults', otherwise: true),
    serialPorts: ints('serial_ports'),
    touchBits: node.optInt('touch_bits'),
    adcWidths: ints('adc_widths') ?? const [],
    deepSleepWakeups: [
      for (final (i, w) in node.strings('deep_sleep_wakeups').indexed)
        if (deepSleepWakeups.contains(w))
          w
        else
          node.fail(
            'deep_sleep_wakeups[$i]',
            'is $w, not one of ${deepSleepWakeups.join(', ')}',
          ),
    ],
  );
}

/// [facts] with each width the file leaves out taken from the board's
/// toolchain, which a width the file gives must match.
InterpFacts? _withWidths(_Node top, InterpFacts? facts, Widths? widths) {
  if (widths == null) return facts;
  void same(String key, Object? given, Object derived) {
    if (given != null && given != derived) {
      top.fail(
        'interp.$key',
        'is $given, but the board\'s toolchain gives $derived',
      );
    }
  }

  same('int_bits', facts?.intBits, widths.intBits);
  same('long_bits', facts?.longBits, widths.longBits);
  same('double_bits', facts?.doubleBits, widths.doubleBits);
  same('pointer_bytes', facts?.pointerBytes, widths.pointerBytes);
  same('char_signed', facts?.charSigned, widths.charSigned);
  return InterpFacts(
    intBits: widths.intBits,
    longBits: widths.longBits,
    doubleBits: widths.doubleBits,
    pointerBytes: widths.pointerBytes,
    charSigned: widths.charSigned,
    name: facts?.name,
    chipModel: facts?.chipModel,
    defines: facts?.defines ?? const {},
    pinNames: facts?.pinNames ?? const {},
    pinModes: facts?.pinModes ?? const {},
    interruptModes: facts?.interruptModes ?? const {},
    interruptPins: facts?.interruptPins,
    eepromBytes: facts?.eepromBytes,
    adcBits: facts?.adcBits,
    maxOpsPerMs: facts?.maxOpsPerMs,
    serialDefaults: facts?.serialDefaults ?? true,
    serialPorts: facts?.serialPorts,
    touchBits: facts?.touchBits,
    adcWidths: facts?.adcWidths ?? const [],
    deepSleepWakeups: facts?.deepSleepWakeups ?? const [],
  );
}

/// A toolchain that says whether plain char is signed agrees with the
/// board's arch.
void _checkCharSigned(_Node top, Widths? widths) {
  if (widths == null) return;
  final toolchains = top.rawMap('toolchains');
  for (final name in ['arduino', 'platformio', 'sdk']) {
    final block = toolchains[name];
    if (block is Map &&
        block['char_signed'] is bool &&
        block['char_signed'] != widths.charSigned) {
      top.fail(
        'toolchains.$name.char_signed',
        'is ${block['char_signed']}, but the board\'s toolchain makes char ${widths.charSigned ? 'signed' : 'unsigned'}',
      );
    }
  }
}

/// Every board capability is backed by the facts it needs, and every such
/// fact by its capability.
void _checkBacking(Board b) {
  void need(bool cap, bool facts, String what) {
    if (cap && !facts) {
      throw CatalogException(
        b.file,
        'capabilities lists $what, but nothing in the file backs it',
      );
    }
    if (facts && !cap) {
      throw CatalogException(
        b.file,
        'the file has $what, but capabilities does not list it',
      );
    }
  }

  bool any(PinCap c) => b.pins.values.any((p) => p.has(c));
  need(
    b.has(BoardCap.adc),
    b.adc != null && any(PinCap.analog),
    'adc (an adc block and an analog pin)',
  );
  need(
    b.has(BoardCap.dac),
    b.dacBits != null && any(PinCap.dac),
    'dac (a dac block and a DAC pin)',
  );
  need(b.has(BoardCap.touch), any(PinCap.touch), 'touch (a touch pin)');
  need(b.has(BoardCap.pwm), any(PinCap.pwm), 'pwm (a PWM pin)');
  need(b.has(BoardCap.i2c), b.buses.i2c.isNotEmpty, 'i2c (an I2C bus)');
  need(b.has(BoardCap.spi), b.buses.spi.isNotEmpty, 'spi (an SPI bus)');
  need(b.has(BoardCap.uart), b.buses.uart.isNotEmpty, 'uart (a UART)');
  need(
    b.has(BoardCap.psram),
    (b.memory.psramKb ?? 0) > 0,
    'psram (memory.psram_kb)',
  );
  need(
    b.has(BoardCap.eeprom),
    (b.memory.eepromBytes ?? 0) > 0,
    'eeprom (memory.eeprom_bytes)',
  );
  for (final r in BoardCap.radios) {
    need(b.has(r), b.radios.containsKey(r), '${r.wire} (radios.${r.wire})');
  }
  for (final p in b.pins.values) {
    final unit = p.adcUnit;
    if (unit != null && !(b.adc?.units.containsKey(unit) ?? false)) {
      throw CatalogException(
        b.file,
        'pins.${p.port ?? p.gpio} is on ADC unit $unit, which adc.units does not list',
      );
    }
  }
}
