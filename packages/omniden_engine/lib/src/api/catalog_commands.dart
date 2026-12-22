import 'package:omniden_catalog/omniden_catalog.dart';

import 'api_error.dart';
import 'command_args.dart';

/// The board catalogue as core commands: every board in `boards/`, one
/// board in full, and whether a board or one of its pins can do something,
/// with the reason when it cannot. Each reads the built-in catalogue and
/// changes nothing.
class CatalogCommands {
  CatalogCommands([Catalog? catalog]) : _catalog = catalog ?? builtInCatalog;

  final Catalog _catalog;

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

  /// `{board, capability?, pin?, wifi?}`: whether the board can do
  /// [capability], a board capability (`wifi`, `dac`), `omni_firmware`,
  /// `simulate` or `flash`, or with `pin` a pin capability (`analog`,
  /// `pwm`). `wifi: false` asks about an analog read with Wi-Fi off. With
  /// no capability, every board capability and the three board-wide ones
  /// (with `pin`, every pin capability), each `{ok, why}`. One capability's
  /// answer is `support: {ok, why}`.
  Future<Map<String, Object?>> support(Map<String, Object?> args) async {
    final b = _board(stringArg(args, 'board'));
    final capability = optStringArg(args, 'capability');
    final pin = optIntArg(args, 'pin');
    final wifiOn = args['wifi'] != false;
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
