import 'package:omniden_catalog/omniden_catalog.dart';

import '../maker/support.dart';
import 'api_error.dart';
import 'command_args.dart';

/// The board catalogue as core commands: every board in `boards/`, one
/// board in full, and whether a board or one of its pins can do something,
/// with the reason when it cannot. Each reads the built-in catalogue and
/// changes nothing.
class CatalogCommands {
  CatalogCommands({Catalog? catalog, MakerSupport? support})
    : _catalog = catalog ?? builtInCatalog,
      _support = support ?? MakerSupport(catalog: catalog);

  final Catalog _catalog;
  final MakerSupport _support;

  Map<String, Future<Map<String, Object?>> Function(Map<String, Object?>)>
  get commands => {
    'catalog.list': list,
    'catalog.board': board,
    'catalog.support': support,
  };

  /// `{family?, simulate?, firmware?}`: every board, by id, each as a short
  /// summary. `family` keeps one chip family (`esp32`, `avr`), `simulate`
  /// only the boards the simulator runs today, and `firmware` only those
  /// the Omni Den firmware runs on.
  Future<Map<String, Object?>> list(Map<String, Object?> args) async {
    final family = optStringArg(args, 'family');
    final simulate = args['simulate'] == true;
    final firmware = args['firmware'] == true;
    return {
      'boards': [
        for (final b in _catalog.boards)
          if ((family == null || b.mcu.family == family) &&
              (!simulate || b.simulate.ready.isNotEmpty) &&
              (!firmware || b.firmware.supported))
            _summary(b),
      ],
    };
  }

  /// `{id}`: one board in full, by its id or an alias.
  Future<Map<String, Object?>> board(Map<String, Object?> args) async {
    final b = _board(stringArg(args, 'id'));
    return {'board': boardJson(b)};
  }

  /// `{board, target?, capability? | capabilities?, pin? | pins?, wifi?}`:
  /// whether the board can do something, and why not.
  ///
  /// A maker capability (`run`, `pause`, `step_instruction`, `flash`,
  /// `wifi`, `i2s`: `MakerCap` in the catalogue) is answered at the board,
  /// at [target] (`sim.chip`, `sim.interp`, `board:PORT`, `probe:ID`) and on
  /// this engine's device, as `{ok, why?, layer?}` with `layer` the one that
  /// said no. Leave out the target to ask the board and the device only.
  /// `capabilities: [...]` answers a screen's whole set at once, as
  /// `support: {cap: {ok, why?, layer?}}`, and a target with no capability
  /// answers every maker capability.
  ///
  /// With `pin`, a pin capability (`analog`, `pwm`, `touch`), and with
  /// `pins: [...]` or `pins: all` and `capabilities`, each pin's answers as
  /// `pins: {gpio: {cap: {ok, why?}}}`. `wifi: false` asks about an analog
  /// read with Wi-Fi off. `omni_firmware`, `simulate` and the board
  /// capabilities no maker control uses (`timers`, `eeprom`) answer the
  /// board alone. With nothing to ask, every board capability and the
  /// three board-wide ones (with `pin`, every pin capability), each
  /// `{ok, why}`.
  Future<Map<String, Object?>> support(Map<String, Object?> args) async {
    final b = _board(stringArg(args, 'board'));
    final capability = optStringArg(args, 'capability');
    final pin = optIntArg(args, 'pin');
    final wifiOn = args['wifi'] != false;
    final target = _target(args);
    final many = args['capabilities'];
    if (many != null && many is! List) {
      throw ApiError('invalid', 'capabilities is a list of capability names');
    }
    if (args['pins'] != null || (pin != null && many is List)) {
      return _pins(b, args['pins'] ?? [pin], many as List?, wifiOn: wifiOn);
    }
    if (many is List) {
      final caps = [for (final c in many) _makerCap('$c')];
      return {
        'board': b.id,
        ..._where(target),
        'support': {
          for (final c in caps)
            c.wire: _support.answer(b.id, c, target: target).toJson(),
        },
      };
    }
    final maker = capability == null ? null : MakerCap.parse(capability);
    if (maker != null && pin == null) {
      return {
        'board': b.id,
        ..._where(target),
        'capability': capability,
        'support': _support.answer(b.id, maker, target: target).toJson(),
      };
    }
    if (target != null && pin == null) {
      if (capability != null) _makerCap(capability);
      return {
        'board': b.id,
        ..._where(target),
        'support': {
          for (final e in _support.answers(b.id, target: target).entries)
            e.key: e.value.toJson(),
        },
      };
    }
    if (capability == null) {
      if (pin != null) {
        return {
          'board': b.id,
          'pin': pin,
          'capabilities': {
            for (final c in PinCap.values)
              c.wire: _catalog
                  .support(b.id, c.wire, pin: pin, wifiOn: wifiOn)
                  .toJson(),
          },
        };
      }
      return {
        'board': b.id,
        'capabilities': {
          for (final c in ['omni_firmware', 'simulate', 'flash'])
            c: _catalog.support(b.id, c).toJson(),
          for (final c in BoardCap.values)
            c.wire: _catalog.support(b.id, c.wire).toJson(),
        },
      };
    }
    return {
      'board': b.id,
      'capability': capability,
      'pin': ?pin,
      'support': _catalog
          .support(b.id, capability, pin: pin, wifiOn: wifiOn)
          .toJson(),
    };
  }

  TargetKind? _target(Map<String, Object?> args) {
    final t = optStringArg(args, 'target');
    if (t == null) return null;
    return TargetKind.parse(t) ??
        (throw ApiError(
          'invalid',
          'target is sim.chip, sim.interp, board:PORT or probe:ID, not $t',
        ));
  }

  /// Where the answer is for: the target and how exact it is, and the
  /// device whose layer was asked.
  Map<String, Object?> _where(TargetKind? target) => {
    if (target != null)
      'target': {'kind': target.wire, 'fidelity': target.fidelity},
    'device': _support.device.platform.label,
  };

  MakerCap _makerCap(String name) =>
      MakerCap.parse(name) ??
      (throw ApiError(
        'invalid',
        'there is no maker capability $name. They are '
            '${MakerCap.values.map((c) => c.wire).join(', ')}',
      ));

  /// Each of [pins] (GPIOs, or `all`) for each pin capability in [caps]
  /// (every one by default).
  Map<String, Object?> _pins(
    Board b,
    Object? pins,
    List<Object?>? caps, {
    required bool wifiOn,
  }) {
    final gpios = switch (pins) {
      'all' || true => b.gpios,
      final List l => [
        for (final p in l)
          p is int
              ? p
              : int.tryParse('$p') ??
                    (throw ApiError('invalid', 'pins are GPIO numbers')),
      ],
      _ => throw ApiError('invalid', 'pins is a list of GPIOs, or all'),
    };
    final names = caps == null
        ? [for (final c in PinCap.values) c.wire]
        : [for (final c in caps) '$c'];
    for (final n in names) {
      if (PinCap.parse(n) == null && n != 'analog_no_wifi') {
        throw ApiError('invalid', '$n is not a pin capability');
      }
    }
    return {
      'board': b.id,
      'pins': {
        for (final g in gpios)
          '$g': {
            for (final n in names)
              n: _catalog.support(b.id, n, pin: g, wifiOn: wifiOn).toJson(),
          },
      },
    };
  }

  Board _board(String id) =>
      _catalog.boardById(id) ??
      (throw ApiError(
        'not_found',
        'there is no board $id. See them with omni catalog list',
      ));
}

Map<String, Object?> _summary(Board b) => {
  'id': b.id,
  'name': b.name,
  'vendor': b.vendor,
  'chip': b.mcu.chip,
  'family': b.mcu.family,
  'logicVolts': b.power.logicVolts,
  'capabilities': [for (final c in b.capabilities) c.wire],
  'simulate': [for (final p in b.simulate.ready) p.path.wire],
  'firmware': b.firmware.supported,
  if (b.aliases.isNotEmpty) 'aliases': b.aliases,
};

/// [b] as JSON: everything its board file says, its pins by GPIO.
Map<String, Object?> boardJson(Board b) => {
  ..._summary(b),
  'source': b.source,
  if (b.inherits != null) 'inherits': b.inherits,
  if (b.notes.isNotEmpty) 'notes': b.notes,
  if (b.unverified.isNotEmpty) 'unverified': b.unverified,
  'mcu': {
    'part': b.mcu.part,
    'arch': b.mcu.arch,
    'core': ?b.mcu.core,
    'cores': b.mcu.cores,
    'clockMhz': b.mcu.clockMhz,
  },
  if (b.module case final m?) 'module': {'id': m.id, 'part': m.part},
  'memory': {
    'flashKb': ?b.memory.flashKb,
    'sramKb': ?b.memory.sramKb,
    'psramKb': ?b.memory.psramKb,
    'eepromBytes': ?b.memory.eepromBytes,
  },
  'power': {
    'logicVolts': b.power.logicVolts,
    'vinVolts': ?b.power.vinVolts,
    'fiveVoltTolerant': b.power.fiveVoltTolerant,
  },
  if (b.radios.isNotEmpty)
    'radios': {for (final e in b.radios.entries) e.key.wire: e.value},
  'pins': {
    for (final g in b.gpios)
      '$g': {
        'caps': [for (final c in b.pins[g]!.caps) c.wire],
        if (b.analogNoWifi(g)) 'analogNoWifi': true,
        'adc': ?(b.pins[g]!.adcUnit == null
            ? null
            : [b.pins[g]!.adcUnit, b.pins[g]!.adcChannel]),
        'touch': ?b.pins[g]!.touch,
        'dac': ?b.pins[g]!.dac,
        'port': ?b.pins[g]!.port,
        'why': ?b.pins[g]!.why,
      },
  },
  'buses': {
    'i2c': [
      for (final i in b.buses.i2c) {'sda': i.sda, 'scl': i.scl},
    ],
    'spi': [
      for (final s in b.buses.spi)
        {'mosi': s.mosi, 'miso': s.miso, 'sck': s.sck, 'ss': ?s.ss},
    ],
    'uart': [
      for (final u in b.buses.uart)
        {
          'port': u.port,
          'tx': u.tx,
          'rx': u.rx,
          if (u.console) 'console': true,
        },
    ],
  },
  'header': [
    for (final r in b.physical.rows)
      {
        'id': r.id,
        'side': r.side,
        'pins': [
          for (final e in r.pins)
            e.isGap
                ? {'gap': true}
                : {
                    'number': e.number,
                    'label': e.label,
                    'gpio': ?e.gpio,
                    'power': ?e.power?.wire,
                  },
        ],
      },
  ],
  if (b.toolchains.arduino case final a?)
    'arduino': {'fqbn': a.fqbn, 'core': a.core, 'artifact': a.artifact},
  'flash': [
    for (final m in b.flash.methods)
      {'method': m.method, 'chip': ?m.chip, 'entry': ?m.entry, 'note': ?m.note},
  ],
  'simulatePaths': [
    for (final p in b.simulate.paths)
      {
        'path': p.path.wire,
        'fidelity': p.fidelity.wire,
        'model': ?p.model,
        'ready': p.ready,
      },
  ],
  if (b.simulate.why != null) 'simulateWhy': b.simulate.why,
  'omniFirmware': {
    'supported': b.firmware.supported,
    'profile': ?b.firmware.profile,
    'fqbn': ?b.firmwareFqbn,
    'why': ?b.firmware.why,
  },
};
