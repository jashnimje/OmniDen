import 'dart:convert';

import 'api_error.dart';
import 'command_args.dart';
import 'engine_core.dart';
import 'houses.dart' show HouseKind;
import 'versions.dart' show RemovedAutomationStore, removedKeptFor;
import '../devices/board.dart' show isBoardDriver;
import '../devices/device.dart';
import '../storage/database.dart';

/// The kinds of thing Recently removed keeps besides automations, each with
/// the command that removes it. Automations, scenes and links have their own
/// store ([RemovedAutomationStore]) and come back with `automation.unremove`.
enum RemovedKind {
  room('room.remove'),
  pin('board.pin.remove'),
  area('zone.area.remove'),
  value('var.remove'),
  movingScene('lights.effect.remove'),
  template('automation.template.remove'),
  webhook('webhook.remove'),
  broker('mqtt.broker.remove');

  const RemovedKind(this.removeCommand);

  final String removeCommand;

  static RemovedKind? parse(Object? name) =>
      values.where((k) => k.name == name).firstOrNull;
}

/// The kinds `removed.list` gives an automation, by how it was made.
const automationKinds = {'automation', 'scene', 'link'};

/// The command that puts a removed thing back.
const restoreCommand = 'removed.restore';

/// One removed thing, kept for [removedKeptFor] with what it needs to come
/// back as it was: the thing and what used it.
class RemovedThing {
  const RemovedThing({
    required this.kind,
    required this.id,
    required this.name,
    required this.removedAt,
    required this.data,
    this.house,
  });

  final RemovedKind kind;
  final String id;
  final String name;
  final String? house;
  final DateTime removedAt;

  /// What it was. Never shown: a webhook's is its token's hash.
  final Map<String, Object?> data;

  DateTime get keptUntil => removedAt.add(removedKeptFor);
}

/// What a kind keeps before its remove runs, or null when there is nothing
/// to remove.
typedef _Keep = ({
  String id,
  String name,
  String? house,
  Map<String, Object?> data,
});

/// The recently removed things that are not automations, in a table of
/// their own. A second removal of one thing replaces the first.
class RemovedThingStore {
  RemovedThingStore(this._db);

  final OmniDatabase _db;

  static const _table = 'removed_things';

  /// Makes the table when it is missing, every time: made inside a
  /// transaction that rolls back (a dry-run import), it is gone again.
  Future<void> _ensure() => _db.customStatement(
    'CREATE TABLE IF NOT EXISTS $_table ('
    'kind TEXT NOT NULL, thing_id TEXT NOT NULL, name TEXT NOT NULL, '
    'house TEXT, removed_at TEXT NOT NULL, data_json TEXT NOT NULL, '
    'PRIMARY KEY (kind, thing_id))',
  );

  Future<void> add(RemovedThing r) async {
    await _ensure();
    await _db.customStatement(
      'INSERT OR REPLACE INTO $_table (kind, thing_id, name, house, '
      'removed_at, data_json) VALUES (?, ?, ?, ?, ?, ?)',
      [
        r.kind.name,
        r.id,
        r.name,
        r.house,
        r.removedAt.toUtc().toIso8601String(),
        jsonEncode(r.data),
      ],
    );
  }

  /// Every row, newest first, the expired ones too.
  Future<List<RemovedThing>> _rows() async {
    await _ensure();
    final rows = await _db
        .customSelect('SELECT * FROM $_table ORDER BY removed_at DESC')
        .get();
    return [
      for (final r in rows)
        if (RemovedKind.parse(r.read<String>('kind')) case final kind?)
          RemovedThing(
            kind: kind,
            id: r.read<String>('thing_id'),
            name: r.read<String>('name'),
            house: r.read<String?>('house'),
            removedAt: DateTime.parse(r.read<String>('removed_at')),
            data: Map<String, Object?>.from(
              jsonDecode(r.read<String>('data_json')) as Map,
            ),
          ),
    ];
  }

  /// What is kept as at [now], newest first. [expired] is told of each row
  /// past [removedKeptFor], before it is dropped.
  Future<List<RemovedThing>> all(
    DateTime now, {
    Future<void> Function(RemovedThing r)? expired,
  }) async {
    final rows = await _rows();
    final cut = now.subtract(removedKeptFor);
    for (final r in rows.where((r) => r.removedAt.isBefore(cut))) {
      await expired?.call(r);
      await forget(r.kind, r.id);
    }
    return [
      for (final r in rows)
        if (!r.removedAt.isBefore(cut)) r,
    ];
  }

  /// The row of [kind] and [id] kept as at [now], or null. [expired] is
  /// told of each row past [removedKeptFor], as [all] tells it.
  Future<RemovedThing?> get(
    RemovedKind kind,
    String id,
    DateTime now, {
    Future<void> Function(RemovedThing r)? expired,
  }) async => (await all(
    now,
    expired: expired,
  )).where((r) => r.kind == kind && r.id == id).firstOrNull;

  Future<void> forget(RemovedKind kind, String id) async {
    await _ensure();
    await _db.customStatement(
      'DELETE FROM $_table WHERE kind = ? AND thing_id = ?',
      [kind.name, id],
    );
  }

  /// Drops every row, or with [house] the rows removed from that house.
  Future<void> clear({String? house}) async {
    await _ensure();
    await (house == null
        ? _db.customStatement('DELETE FROM $_table')
        : _db.customStatement('DELETE FROM $_table WHERE house = ?', [house]));
  }
}

/// What the engine keeps of the parts it owns that are not in the
/// database, for the kinds that come back through them. Set by the engine.
class RemovedParts {
  RemovedParts({
    required this.zones,
    required this.webhook,
    required this.putBackWebhook,
    required this.hasBroker,
    required this.keepBroker,
    required this.putBackBroker,
    required this.forgetBroker,
    required this.template,
    required this.putBackTemplate,
  });

  /// Every place as the zone it is (`zone.list`, every house).
  final Future<Map<String, Object?>> Function() zones;

  /// The webhook [id] as it is stored, or null.
  final Map<String, Object?>? Function(String id) webhook;
  final Future<void> Function(Map<String, Object?> stored) putBackWebhook;

  /// Whether there is a broker [id].
  final bool Function(String id) hasBroker;

  /// The broker [id] (the default broker when null) as it is stored, with
  /// `id` and `isDefault`, its password kept aside; or null.
  final Future<Map<String, Object?>?> Function(String? id) keepBroker;
  final Future<void> Function(Map<String, Object?> stored) putBackBroker;

  /// Drops the password kept aside for a removed broker.
  final Future<void> Function(String id) forgetBroker;

  /// The saved template [id] as it is stored, or null.
  final Map<String, Object?>? Function(String id) template;
  final Future<void> Function(Map<String, Object?> stored) putBackTemplate;
}

/// Recently removed for every kind, as Decision 7 of
/// docs/design/ui-system-design.md has it: removing a room, a board's pin, a
/// place's area on the map, a saved value, a moving scene, a saved template,
/// a webhook or an MQTT broker keeps it, with what used it, for 30 days.
///
/// - Each remove command answers `restorable`, `kind`, `keptUntil`, a
///   `message`, and `undo`: the command and args that put it back.
/// - `board.pin.remove {id, pin}`: takes one pin off a board.
/// - `zone.area.remove {id}`: takes the circle on the map off a place.
/// - `removed.list {house?, kind?}`: every kind, automations included,
///   newest first.
/// - `removed.restore {kind, id}`: puts one back. An automation, a scene or a
///   link goes back through `automation.unremove`.
class RemovedThings {
  RemovedThings(this._core, this._handle, this._parts);

  final EngineCore _core;
  final Future<Map<String, Object?>> Function(
    String command,
    Map<String, Object?> args,
  )
  _handle;
  final RemovedParts _parts;

  RemovedThingStore get _store => RemovedThingStore(_core.db);

  /// [commands] with every remove command keeping what it removes, and the
  /// commands of this class added.
  Map<String, CommandHandler> wrap(Map<String, CommandHandler> commands) {
    final all = {...commands, ..._own};
    for (final kind in RemovedKind.values) {
      final remove = all[kind.removeCommand];
      if (remove != null) all[kind.removeCommand] = _keeping(kind, remove);
    }
    return all;
  }

  Map<String, CommandHandler> get _own => {
    'board.pin.remove': _pinRemove,
    'zone.area.remove': _areaRemove,
    'removed.list': list,
    restoreCommand: restore,
  };

  /// The reply a remove adds so its Undo can put the thing back.
  static Map<String, Object?> undoReply(
    String kind,
    String id,
    DateTime keptUntil, {
    String command = restoreCommand,
    Map<String, Object?>? args,
  }) => {
    'restorable': true,
    'kind': kind,
    'keptUntil': keptUntil.toUtc().toIso8601String(),
    'message':
        'Removed. You can put it back from Recently removed for '
        '${removedKeptFor.inDays} days.',
    'undo': {
      'command': command,
      'args': args ?? {'kind': kind, 'id': id},
    },
  };

  CommandHandler _keeping(RemovedKind kind, CommandHandler remove) =>
      (args) async {
        final kept = await _keep(kind, args);
        final removed = await remove(args);
        if (kept == null || !_didRemove(removed)) return removed;
        final now = DateTime.now();
        await _store.add(
          RemovedThing(
            kind: kind,
            id: kept.id,
            name: kept.name,
            house: kept.house,
            removedAt: now,
            data: kept.data,
          ),
        );
        return {
          ...removed,
          ...undoReply(kind.name, kept.id, now.add(removedKeptFor)),
        };
      };

  /// Whether a remove's reply says it removed something: `removed` is true
  /// or the id it removed.
  static bool _didRemove(Map<String, Object?> reply) {
    final r = reply['removed'];
    return r == true || (r is String && r.isNotEmpty);
  }

  Future<_Keep?> _keep(RemovedKind kind, Map<String, Object?> args) async {
    switch (kind) {
      case RemovedKind.room:
        final id = stringArg(args, 'id');
        final room = await DriftRoomStore(_core.db).get(id);
        if (room == null) return null;
        return (
          id: id,
          name: room.name,
          house: await _core.houses.houseOf(HouseKind.room, id),
          data: {
            'room': {'id': room.id, 'name': room.name, 'order': room.order},
            'devices': [
              for (final d in await DriftDeviceStore(_core.db).all())
                if (d.room == id) {'id': d.id, 'order': ?d.order},
            ],
          },
        );
      case RemovedKind.value:
        final name = stringArg(args, 'name');
        final store = DriftGlobalStore(_core.db);
        if (!(await store.all()).containsKey(name)) return null;
        return (
          id: name,
          name: name,
          house: await _core.houses.houseOf(HouseKind.variable, name),
          data: {'value': await store.get(name)},
        );
      case RemovedKind.pin:
        final board = await _board(stringArg(args, 'id'));
        final pin = stringArg(args, 'pin');
        final spec = _pinsOf(board)[pin];
        if (spec == null) return null;
        return (
          id: '${board.id}.$pin',
          name: '${_pinLabel(pin, spec)} on ${board.name}',
          house: _core.houses.thingHouses[board.id],
          data: {'board': board.id, 'pin': pin, 'spec': spec},
        );
      case RemovedKind.area:
        final zone = await _zone(stringArg(args, 'id'));
        if (zone == null || zone['geo'] == null) return null;
        return (
          id: '${zone['id']}',
          name: 'The area of ${zone['name'] ?? zone['id']}',
          house: _core.houses.thingHouses['${zone['place']}'],
          data: {'geo': zone['geo']},
        );
      case RemovedKind.movingScene:
        final id = stringArg(args, 'id');
        final effect = await _effect(id);
        if (effect == null) return null;
        return (
          id: id,
          name: '${effect['name'] ?? id}',
          house: null,
          data: {
            for (final e in effect.entries)
              if (e.key != 'playing') e.key: e.value,
          },
        );
      case RemovedKind.template:
        final id = stringArg(args, 'id');
        final template = _parts.template(id);
        if (template == null) return null;
        return (
          id: id,
          name: '${template['name'] ?? id}',
          house: null,
          data: template,
        );
      case RemovedKind.webhook:
        final id = stringArg(args, 'id');
        final hook = _parts.webhook(id);
        if (hook == null) return null;
        return (id: id, name: '${hook['name'] ?? id}', house: null, data: hook);
      case RemovedKind.broker:
        // With no broker named, mqtt.broker.remove removes the default one,
        // so that is the one kept.
        final named = optStringArg(args, 'broker') ?? optStringArg(args, 'id');
        final broker = await _parts.keepBroker(named);
        if (broker == null) return null;
        final id = '${broker['id']}';
        return (
          id: id,
          name: '${broker['name'] ?? id}',
          house: null,
          data: broker,
        );
    }
  }

  /// `{id, pin}`: takes the named pin [pin] off board [id], as `board.pins`
  /// with the pin left out. Automations that use it fail until it is back.
  Future<Map<String, Object?>> _pinRemove(Map<String, Object?> args) async {
    final board = await _board(stringArg(args, 'id'));
    final pin = stringArg(args, 'pin');
    final pins = _pinsOf(board);
    if (!pins.containsKey(pin)) {
      throw ApiError('not_found', '${board.name} has no pin $pin');
    }
    final saved = await _call('board.pins', {
      'id': board.id,
      'pins': {...pins}..remove(pin),
    });
    return {...saved, 'removed': true, 'id': board.id, 'pin': pin};
  }

  /// `{id}`: the place [id] stops having a circle on the map. Wi-Fi and a
  /// beacon keep telling it as before.
  Future<Map<String, Object?>> _areaRemove(Map<String, Object?> args) async {
    final id = stringArg(args, 'id');
    final zone = await _zone(id);
    if (zone == null) throw ApiError('not_found', 'There is no place $id');
    if (zone['geo'] == null) return {'removed': false, 'id': id};
    await _call('zone.save', {
      'zone': _zoneSpec(zone)..remove('geo'),
      'house': ?_core.houses.thingHouses['${zone['place']}'],
    });
    return {'removed': true, 'id': id};
  }

  /// `{house?, kind?}`: every removed thing that can be put back, newest
  /// first. Given a house (by id or name), the ones removed from it, and
  /// those of no house.
  Future<Map<String, Object?>> list(Map<String, Object?> args) async {
    final house = _core.houses.resolve(args['house']);
    final only = optStringArg(args, 'kind');
    bool inHouse(String? h) => house == null || h == null || h == house;
    final now = DateTime.now();
    final rows = <Map<String, Object?>>[
      for (final r in await RemovedAutomationStore(_core.db).all(now))
        if (inHouse(r.house))
          {
            'kind': _automationKind(r.record.source),
            'id': r.id,
            'name': r.name,
            'removedAt': r.removedAt.toUtc().toIso8601String(),
            'keptUntil': r.keptUntil.toUtc().toIso8601String(),
            'house': ?r.house,
            'undo': {
              'command': 'automation.unremove',
              'args': {'id': r.id},
            },
          },
      for (final r in await _store.all(now, expired: _expired))
        if (inHouse(r.house))
          {
            'kind': r.kind.name,
            'id': r.id,
            'name': r.name,
            'removedAt': r.removedAt.toUtc().toIso8601String(),
            'keptUntil': r.keptUntil.toUtc().toIso8601String(),
            'house': ?r.house,
            'undo': {
              'command': restoreCommand,
              'args': {'kind': r.kind.name, 'id': r.id},
            },
          },
    ]..sort((a, b) => '${b['removedAt']}'.compareTo('${a['removedAt']}'));
    return {
      'removed': [
        for (final r in rows)
          if (only == null || r['kind'] == only) r,
      ],
      'keptDays': removedKeptFor.inDays,
    };
  }

  static String _automationKind(String source) => switch (source) {
    'scene' => 'scene',
    'link' => 'link',
    _ => 'automation',
  };

  Future<void> _expired(RemovedThing r) async {
    if (r.kind == RemovedKind.broker) await _parts.forgetBroker(r.id);
  }

  /// `{kind, id}`: puts the removed thing back as it was.
  Future<Map<String, Object?>> restore(Map<String, Object?> args) async {
    final name = stringArg(args, 'kind');
    final id = stringArg(args, 'id');
    if (automationKinds.contains(name)) {
      return _call('automation.unremove', {'id': id});
    }
    final kind = RemovedKind.parse(name);
    if (kind == null) {
      throw ApiError(
        'invalid',
        'kind must be one of '
            '${[...automationKinds, for (final k in RemovedKind.values) k.name].join(', ')}',
      );
    }
    final r = await _store.get(kind, id, DateTime.now(), expired: _expired);
    if (r == null) {
      throw ApiError(
        'not_found',
        'There is no removed ${kind.name} $id to put back. Removed things '
            'are kept for ${removedKeptFor.inDays} days',
      );
    }
    final back = await _putBack(r);
    await _store.forget(kind, id);
    return {'kind': kind.name, 'id': id, 'name': r.name, ...back};
  }

  Future<Map<String, Object?>> _putBack(RemovedThing r) async {
    final data = r.data;
    switch (r.kind) {
      case RemovedKind.room:
        final room = Map<String, Object?>.from(data['room'] as Map);
        final rooms = DriftRoomStore(_core.db);
        if (await rooms.get(r.id) != null) {
          throw ApiError('exists', 'A room ${r.id} is there again');
        }
        final house = r.house ?? _core.houses.defaultId;
        final roomHouses = await _core.houses.housesOf(HouseKind.room);
        final clash = (await rooms.all())
            .where(
              (o) =>
                  (roomHouses[o.id] ?? house) == house &&
                  o.name.trim().toLowerCase() == r.name.trim().toLowerCase(),
            )
            .firstOrNull;
        if (clash != null) {
          throw ApiError(
            'exists',
            'A room called ${clash.name} was added since. Rename it first',
          );
        }
        await rooms.put(
          Room(id: r.id, name: r.name, order: (room['order'] as num).toInt()),
        );
        if (_core.houses.byId(house) != null) {
          await _core.houses.put(HouseKind.room, r.id, house);
        }
        final devices = {
          for (final d in await DriftDeviceStore(_core.db).all()) d.id: d,
        };
        final moved = <String>[];
        // Only the devices still in no room: one put somewhere else since
        // stays where it was put.
        for (final d in (data['devices'] as List).cast<Map>()) {
          final device = devices['${d['id']}'];
          if (device == null || device.room != null) continue;
          final order = d['order'];
          await _core.devices.updateDevice(
            device.id,
            (old) => old.placed(
              room: r.id,
              order: order is num ? order.toInt() : old.order,
            ),
          );
          moved.add(device.id);
        }
        await _core.loadRooms();
        _changed('room', r.id);
        return {'devices': moved};
      case RemovedKind.value:
        final store = DriftGlobalStore(_core.db);
        if ((await store.all()).containsKey(r.id)) {
          throw ApiError(
            'exists',
            '${r.id} has a value again, set since it was cleared',
          );
        }
        await _core.flows.setGlobal(r.id, data['value']);
        if (r.house case final h? when _core.houses.byId(h) != null) {
          await _core.houses.put(HouseKind.variable, r.id, h);
        }
        return {'value': data['value']};
      case RemovedKind.pin:
        final board = await _board('${data['board']}');
        final pin = '${data['pin']}';
        final pins = _pinsOf(board);
        if (pins.containsKey(pin)) {
          throw ApiError('exists', '${board.name} has a pin $pin again');
        }
        return _call('board.pins', {
          'id': board.id,
          'pins': {...pins, pin: data['spec']},
        });
      case RemovedKind.area:
        final zone = await _zone(r.id);
        if (zone == null) {
          throw ApiError('not_found', 'The place ${r.id} was removed since');
        }
        if (zone['geo'] != null) {
          throw ApiError('exists', '${zone['name']} has an area again');
        }
        return _call('zone.save', {
          'zone': {..._zoneSpec(zone), 'geo': data['geo']},
          'house': ?_core.houses.thingHouses['${zone['place']}'],
        });
      case RemovedKind.movingScene:
        if (await _effect(r.id) != null) {
          throw ApiError('exists', 'A moving scene ${r.id} is there again');
        }
        return _call('lights.effect.save', {...data, 'id': r.id});
      case RemovedKind.template:
        if (_parts.template(r.id) != null) {
          throw ApiError('exists', 'A template ${r.id} is there again');
        }
        await _parts.putBackTemplate(data);
        return const {};
      case RemovedKind.webhook:
        if (_parts.webhook(r.id) != null) {
          throw ApiError('exists', 'A webhook ${r.id} is there again');
        }
        await _parts.putBackWebhook(data);
        return const {};
      case RemovedKind.broker:
        if (_parts.hasBroker(r.id)) {
          throw ApiError('exists', 'A broker ${r.id} is there again');
        }
        await _parts.putBackBroker(data);
        return const {};
    }
  }

  void _changed(String what, String id) =>
      _core.emit({'event': 'removed.restored', 'kind': what, 'id': id});

  /// What a backup keeps of Recently removed, besides automations: every
  /// row of [house], or of every house. A broker's password stays out, as
  /// it does for the brokers themselves.
  Future<List<Map<String, Object?>>> backupJson({String? house}) async => [
    for (final r in await _store.all(DateTime.now(), expired: _expired))
      if (house == null || r.house == null || r.house == house)
        {
          'kind': r.kind.name,
          'id': r.id,
          'name': r.name,
          'house': ?r.house,
          'removedAt': r.removedAt.toUtc().toIso8601String(),
          'data': r.data,
        },
  ];

  /// Takes what a backup keeps of Recently removed. Replacing the home
  /// drops what was removed from the old one first. With [house], the
  /// backup goes into that one house: a replace drops only what was
  /// removed from it, and each row that had a house comes back in it. A
  /// row the backup cannot read is left out. Returns how many it took.
  Future<int> restoreBackup(
    Object? json, {
    required bool replace,
    String? house,
  }) async {
    if (replace) {
      // A broker row going here takes the password it kept aside with it.
      for (final r in await _store.all(DateTime.now(), expired: _expired)) {
        if (r.kind == RemovedKind.broker &&
            (house == null || r.house == house)) {
          await _parts.forgetBroker(r.id);
        }
      }
      await _store.clear(house: house);
    }
    if (json is! List) return 0;
    var taken = 0;
    for (final row in json.whereType<Map>()) {
      final kind = RemovedKind.parse(row['kind']);
      final at = DateTime.tryParse('${row['removedAt']}');
      final data = row['data'];
      if (kind == null || at == null || data is! Map || row['id'] is! String) {
        continue;
      }
      await _store.add(
        RemovedThing(
          kind: kind,
          id: row['id'] as String,
          name: '${row['name'] ?? row['id']}',
          house: row['house'] is String
              ? house ?? row['house'] as String
              : null,
          removedAt: at,
          data: Map<String, Object?>.from(data),
        ),
      );
      taken++;
    }
    return taken;
  }

  /// Why a backup's Recently removed cannot be read, or null.
  static String? backupProblem(Object? json) =>
      json is List ? null : 'removed must be a list';

  Future<Map<String, Object?>> _call(
    String command,
    Map<String, Object?> args,
  ) async {
    final r = await _handle(command, args);
    if (r['ok'] == true) return {...r}..remove('ok');
    final error = r['error'];
    if (error is Map) {
      throw ApiError('${error['type']}', '${error['message']}');
    }
    throw ApiError('failed', '$command failed');
  }

  Future<Device> _board(String id) async {
    final d = await _core.device(id);
    if (_core.registry[d.driverId] case final m? when !isBoardDriver(m)) {
      throw ApiError('invalid', '$id is not a board');
    }
    return d;
  }

  static Map<String, Object?> _pinsOf(Device board) {
    final pins = board.settings['pins'];
    return pins is Map ? Map<String, Object?>.from(pins) : {};
  }

  static String _pinLabel(String name, Object? spec) {
    if (spec is Map && spec['label'] is String) return spec['label'] as String;
    final words = name.replaceAll('_', ' ');
    return words.isEmpty
        ? name
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }

  Future<Map<String, Object?>?> _zone(String id) async {
    final zones = (await _parts.zones())['zones'];
    if (zones is! List) return null;
    for (final z in zones.whereType<Map>()) {
      if (z['id'] == id) return Map<String, Object?>.from(z);
    }
    return null;
  }

  /// [zone] as `zone.save` takes it, without what `zone.list` adds.
  static Map<String, Object?> _zoneSpec(Map<String, Object?> zone) => {
    for (final e in zone.entries)
      if (e.key != 'place' && e.key != 'inside') e.key: e.value,
  };

  Future<Map<String, Object?>?> _effect(String id) async {
    final effects = (await _call('lights.effect.list', const {}))['effects'];
    if (effects is! List) return null;
    for (final e in effects.whereType<Map>()) {
      if (e['id'] == id) return Map<String, Object?>.from(e);
    }
    return null;
  }
}
