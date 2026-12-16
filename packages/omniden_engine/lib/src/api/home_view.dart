import 'dart:io';

import 'api_error.dart';
import 'command_args.dart';
import 'device_history.dart' show callerOf, changedByAgent, changedByUser;
import 'engine_core.dart';
import 'error_of.dart';
import 'houses.dart';
import 'mode_commands.dart' show HomeFile;
import 'organize_commands.dart' show favouriteOrderSetting;
import 'room_control.dart' show devicePercent, lightingCategory, toggleIsOn;
import 'smart_home.dart' show EngineCall;
import 'things_runtime.dart' show personDriverId, phoneDriverId;
import '../devices/board.dart' show manifestFor;
import '../devices/device.dart';
import '../devices/device_service.dart' show stateKeyOf;
import '../manifest/capability.dart';
import '../manifest/driver_manifest.dart';
import '../storage/database.dart';

/// Home's sections, in the order a new home shows them.
const homeSections = ['favourites', 'scenes', 'rooms', 'energy', 'activity'];

/// The device setting that keeps a device from being offered as a
/// favourite again once the person said Not now.
const favouriteSuggestionSetting = 'favouriteSuggestion';

/// How many of the last [_suggestionWindow] days a device must have been
/// used on before it is offered as a favourite.
const _suggestionDays = 4;
const _suggestionWindow = Duration(days: 7);

/// The words a widget or a tile shows for a device it cannot reach, on
/// every surface.
const notAnsweringWords = 'Not answering';

final _guarded = RegExp(r'lock|door|garage|gate', caseSensitive: false);
final _contact = RegExp(r'contact|door|window|open', caseSensitive: false);
final _temperature = RegExp(r'temp', caseSensitive: false);

/// What Home and the outside-the-app surfaces show: Favourites with their
/// state in words for widgets and system controls, the summary by kind,
/// the layout of Home's sections, a favourite to suggest, and looking for
/// every lost device at once.
class HomeView {
  HomeView(this._core, this._home, this._call);

  final EngineCore _core;
  final Directory _home;
  final EngineCall _call;

  Map<String, CommandHandler> get commands => {
    'favourite.tiles': tiles,
    'favourite.toggle': toggle,
    'home.kinds': kinds,
    'home.allOff': allOff,
    'home.layout': layout,
    'home.layout.set': setLayout,
    'favourite.suggestion': suggestion,
    'favourite.suggestion.dismiss': dismissSuggestion,
    'device.findAll': findAll,
    'automation.draft.save': saveDraft,
    'automation.draft.list': listDrafts,
    'automation.draft.remove': removeDraft,
  };

  DriverManifest? _manifest(Device d) => manifestFor(_core.registry, d);

  /// The devices of [house], without the people and phones every house
  /// shares.
  Future<List<Device>> _devices(String house) async => [
    for (final d in await DriftDeviceStore(_core.db).all())
      if (d.driverId != personDriverId &&
          d.driverId != phoneDriverId &&
          _core.houses.thingIn(d.id, house))
        d,
  ];

  bool _online(Device d) {
    final window = _core.onlineWindowOf(d);
    return window == null || d.isOnline(DateTime.now(), window);
  }

  /// The toggle a tile switches: power, else the first toggle that reports.
  static CapabilitySpec? _switch(DriverManifest? m) {
    if (m == null) return null;
    final toggles = [
      for (final c in m.capabilities)
        if (c.type == CapabilityType.toggle) c,
    ];
    return toggles.where((c) => c.id == 'power').firstOrNull ??
        toggles.where((c) => c.stateJsonPath != null).firstOrNull ??
        toggles.firstOrNull;
  }

  /// Whether switching [d] opens or closes a way in, so the phone must be
  /// unlocked first: a lock, a door, a garage or a gate, or a high-risk
  /// switch.
  static bool needsUnlock(Device d, DriverManifest? m) {
    final s = _switch(m);
    if (s == null) return false;
    return s.highRisk ||
        _guarded.hasMatch(s.id) ||
        _guarded.hasMatch(s.label) ||
        _guarded.hasMatch(m!.category);
  }

  static String _kindOf(Device d, DriverManifest? m) {
    if (m == null) return 'device';
    if (needsUnlock(d, m)) return 'lock';
    return switch (m.category) {
      lightingCategory => 'light',
      'power' => 'plug',
      'media' => 'media',
      'sensor' || 'weather' => 'sensor',
      'microcontroller' => 'board',
      'computer' => 'computer',
      'tag' => 'tag',
      _ => _switch(m) == null ? 'sensor' : 'switch',
    };
  }

  /// [d]'s state in a few words, as a tile reads it: "On, 60%", "Off",
  /// "21.5 °C", "Not answering".
  String words(Device d, DriverManifest? m, {bool? online}) {
    if (!(online ?? _online(d))) return notAnsweringWords;
    final on = _on(d, m);
    if (on != null) {
      if (!on) return 'Off';
      final level = m!.capability('brightness') ?? m.capability('dimmer');
      final value = level == null
          ? null
          : d.state[stateKeyOf(level.stateJsonPath)];
      return value is num
          ? 'On, ${devicePercent(level!, value).round()}%'
          : 'On';
    }
    return reading(d, m) ?? 'Not read yet';
  }

  static bool? _on(Device d, DriverManifest? m) {
    final s = _switch(m);
    if (s == null || s.stateJsonPath == null) return null;
    return toggleIsOn(s, d.state[stateKeyOf(s.stateJsonPath)]);
  }

  /// The first reading [d] reports, with its unit.
  static String? reading(Device d, DriverManifest? m) {
    if (m == null) return null;
    for (final c in m.capabilities) {
      if (c.type != CapabilityType.sensor || c.stateJsonPath == null) continue;
      final v = d.state[stateKeyOf(c.stateJsonPath)];
      if (v == null) continue;
      final unit =
          '${d.state['unit_of_measurement'] ?? d.state['unit'] ?? _unitIn(c.label)}';
      return switch (v) {
        final bool b => b ? 'On' : 'Off',
        final num n => unit.isEmpty ? _number(n) : '${_number(n)} $unit',
        _ => '$v',
      };
    }
    return null;
  }

  /// "W" from "Power use (W)".
  static String _unitIn(String label) =>
      RegExp(r'\(([^)]+)\)$').firstMatch(label)?.group(1) ?? '';

  static String _number(num n) =>
      n % 1 == 0 ? '${n.round()}' : n.toStringAsFixed(1);

  Map<String, Object?> _tile(Device d) {
    final m = _manifest(d);
    final online = _online(d);
    final s = _switch(m);
    return {
      'id': d.id,
      'name': d.name,
      'room': ?(d.room == null ? null : _core.roomNames[d.room] ?? d.room),
      'kind': _kindOf(d, m),
      'icon': ?m?.icon,
      'online': online,
      'on': ?_on(d, m),
      'words': words(d, m, online: online),
      'canToggle': online && s != null,
      'needsUnlock': needsUnlock(d, m),
    };
  }

  static int _favouriteOrder(Device d) =>
      switch (d.settings[favouriteOrderSetting]) {
        final int n => n,
        _ => 1 << 30,
      };

  /// `{ids?, house?}`: Home's Favourites in Home's order, or the devices
  /// [ids] names in that order, each with its state in words, whether it
  /// is on, whether it can be switched now and whether the phone must be
  /// unlocked first. This is what the widgets and the system's device
  /// controls draw.
  Future<Map<String, Object?>> tiles(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    final devices = await _devices(house);
    final ids = args['ids'];
    if (ids != null && (ids is! List || ids.any((i) => i is! String))) {
      throw ApiError('invalid', 'ids must be a list of device ids');
    }
    final byId = {for (final d in devices) d.id: d};
    final chosen = ids == null
        ? (devices.where((d) => d.favourite).toList()..sort(
            (a, b) => _favouriteOrder(a).compareTo(_favouriteOrder(b)) != 0
                ? _favouriteOrder(a).compareTo(_favouriteOrder(b))
                : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          ))
        : [for (final id in (ids as List).cast<String>()) ?byId[id]];
    return {
      'source': ids == null ? 'favourites' : 'chosen',
      'tiles': [for (final d in chosen) _tile(d)],
    };
  }

  /// `{id, on?, unlocked?}`: switches a tile on or off, the other way
  /// round when [on] is not given. A lock or a door switches only with
  /// `unlocked: true`, which a widget or system control sends after the
  /// phone was unlocked.
  Future<Map<String, Object?>> toggle(Map<String, Object?> args) async {
    final device = await _core.device(stringArg(args, 'id'));
    final m = _manifest(device);
    final s = _switch(m);
    if (s == null) {
      throw ApiError('invalid', '${device.name} has nothing to switch');
    }
    if (needsUnlock(device, m) && args['unlocked'] != true) {
      throw ApiError(
        'needs_unlock',
        'Unlock the phone first to switch ${device.name}',
      );
    }
    final on = args['on'];
    if (on != null && on is! bool) {
      throw ApiError('invalid', 'on must be true or false');
    }
    final want = on as bool? ?? !(_on(device, m) ?? false);
    try {
      final result = await _core.devices.invoke(device.id, s.id, {
        'value': want,
      }, by: callerOf(args));
      return {'tile': _tile(result.device)};
    } on Object catch (e) {
      throw toggleError(device.name, apiErrorOf(e));
    }
  }

  /// The error a widget or a system control shows under a favourite's
  /// name. Those surfaces show the message as it comes, so a transport's
  /// own text (a broker's exception, an address) becomes words naming the
  /// device and what to do, and the type is kept.
  static ApiError toggleError(String name, ApiError e) => ApiError(
    e.type,
    switch (e.type) {
      'timeout' || 'unavailable' =>
        '$name did not answer. Check that it is on and on this Wi-Fi.',
      'needs_user' || 'pairing_failed' => 'Open $name in Omni Den to pair it.',
      'missing_secret' ||
      'secret_rejected' => 'Open $name in Omni Den to add its key or password.',
      'asleep' => '$name is asleep. Try again when it wakes.',
      'not_found' => '$name is not in this home any more.',
      'device_error' => '$name said no. Open it in Omni Den to see why.',
      _ => 'Could not switch $name. Open it in Omni Den to see why.',
    },
  );

  /// `{house?}`: Home's row of kinds, each with its state and the devices
  /// in it: how many lights are on, whether the doors are shut, the
  /// temperature and today's energy. A kind the house does not have is
  /// left out.
  Future<Map<String, Object?>> kinds(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    final devices = await _devices(house);
    final lights = <Device>[], lit = <String>[];
    final doors = <String>[], open = <String>[];
    String? temperature;
    for (final d in devices) {
      final m = _manifest(d);
      if (m == null) continue;
      if (m.category == lightingCategory) {
        lights.add(d);
        if (_online(d) && _on(d, m) == true) lit.add(d.id);
      }
      for (final c in m.capabilities) {
        if (c.type != CapabilityType.sensor || c.stateJsonPath == null) {
          continue;
        }
        final v = d.state[stateKeyOf(c.stateJsonPath)];
        if (v is bool &&
            (_contact.hasMatch(c.id) || _contact.hasMatch(c.label))) {
          doors.add(d.id);
          if (v) open.add(d.id);
        }
        if (temperature == null &&
            v is num &&
            (_temperature.hasMatch(c.id) || _temperature.hasMatch(c.label)) &&
            _online(d)) {
          final unit =
              '${d.state['unit_of_measurement'] ?? d.state['unit'] ?? '°C'}';
          temperature =
              '${_number(v)}${unit.startsWith('°') ? unit : ' $unit'}';
        }
      }
    }
    final kinds = <Map<String, Object?>>[
      if (lights.isNotEmpty)
        {
          'kind': 'lights',
          'label': lit.isEmpty ? 'Lights, all off' : 'Lights, ${lit.length} on',
          'ids': [for (final d in lights) d.id],
          'on': lit,
        },
      if (doors.isNotEmpty)
        {
          'kind': 'doors',
          'label': open.isEmpty
              ? 'Doors, all shut'
              : open.length == 1
              ? '1 door open'
              : '${open.length} doors open',
          'ids': doors,
          'open': open,
        },
      if (temperature != null)
        {'kind': 'temperature', 'label': temperature, 'ids': const <String>[]},
    ];
    try {
      final energy = await _call('energy.summary', {'days': 1, 'house': house});
      final total = energy['total'];
      final rows = energy['devices'];
      if (energy['ok'] == true &&
          total is Map &&
          rows is List &&
          rows.isNotEmpty) {
        kinds.add({
          'kind': 'energy',
          'label': '${total['todayKwh']} kWh today',
          'ids': [
            for (final r in rows)
              if (r is Map) '${r['id']}',
          ],
        });
      }
    } catch (_) {
      // No plug reports power, so the row has no energy chip.
    }
    return {'kinds': kinds};
  }

  /// `{kind: "lights", house?}`: turns every light in the house off. Each
  /// light that fails is said, and the rest still turn off.
  Future<Map<String, Object?>> allOff(Map<String, Object?> args) async {
    final kind = stringArg(args, 'kind');
    if (kind != 'lights') throw ApiError('invalid', 'kind must be lights');
    final house = _core.houses.target(args);
    final results = <Map<String, Object?>>[];
    for (final d in await _devices(house)) {
      final m = _manifest(d);
      final s = _switch(m);
      if (m?.category != lightingCategory || s == null || _on(d, m) != true) {
        continue;
      }
      try {
        await _core.devices.invoke(d.id, s.id, {
          'value': false,
        }, by: callerOf(args));
        results.add({'id': d.id, 'name': d.name, 'ok': true});
      } catch (e) {
        results.add({
          'id': d.id,
          'name': d.name,
          'ok': false,
          'error': apiErrorOf(e).toJson(),
        });
      }
    }
    return {
      'results': results,
      'off': results.where((r) => r['ok'] == true).length,
    };
  }

  HomeFile _file(String house) => HomeFile.house(_home, house);

  /// [house]'s layout: its sections in order and the tiles shown wide.
  Future<Map<String, Object?>> layoutOf(String house) async {
    final saved = (await _file(house).read())['layout'];
    final sections = saved is Map && saved['sections'] is List
        ? [
            for (final s in saved['sections'] as List)
              if (homeSections.contains(s)) '$s',
          ]
        : <String>[];
    return {
      'sections': [
        ...sections,
        for (final s in homeSections)
          if (!sections.contains(s)) s,
      ],
      'wide': saved is Map && saved['wide'] is List
          ? [
              for (final w in saved['wide'] as List)
                if (w is String) w,
            ]
          : const <String>[],
    };
  }

  /// `{house?}`: Home's sections in the person's order and the tiles they
  /// made wide.
  Future<Map<String, Object?>> layout(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    return {...await layoutOf(house), 'house': house};
  }

  /// `{sections?, wide?, house?}`: a new order of Home's sections (every
  /// section, each once) and the device tiles to show wide.
  Future<Map<String, Object?>> setLayout(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    final now = await layoutOf(house);
    final sections = args['sections'];
    if (sections != null) {
      if (sections is! List ||
          sections.length != homeSections.length ||
          sections.toSet().length != homeSections.length ||
          !sections.every(homeSections.contains)) {
        throw ApiError(
          'invalid',
          'sections must name each of ${homeSections.join(', ')} once',
        );
      }
    }
    final wide = args['wide'];
    if (wide != null) {
      if (wide is! List || wide.any((w) => w is! String)) {
        throw ApiError('invalid', 'wide must be a list of device ids');
      }
      final known = {for (final d in await _devices(house)) d.id};
      final unknown = wide.where((w) => !known.contains(w)).toList();
      if (unknown.isNotEmpty) {
        throw ApiError('not_found', 'no device ${unknown.join(', ')}');
      }
    }
    final next = {
      'sections': [
        ...(sections as List?)?.cast<String>() ?? now['sections'] as List,
      ],
      'wide': [...(wide as List?)?.cast<String>() ?? now['wide'] as List],
    };
    await _file(house).update({'layout': next});
    return {...next, 'house': house};
  }

  /// Every house's layout, for a backup.
  Future<Map<String, Object?>> layoutsBackup() async => {
    for (final h in [
      if (_core.houses.all.isEmpty) firstHouseId,
      for (final h in _core.houses.all) h.id,
    ])
      h: {...await layoutOf(h), 'drafts': await _drafts(h)},
  };

  /// Puts back the layouts and drafts a backup holds. A house the backup
  /// names that is not here is left out.
  Future<void> restoreLayouts(Object? json) async {
    if (json is! Map) return;
    final here = {firstHouseId, for (final h in _core.houses.all) h.id};
    for (final e in json.entries) {
      if (!here.contains(e.key) || e.value is! Map) continue;
      final saved = Map<String, Object?>.from(e.value as Map);
      try {
        await setLayout({
          'sections': ?saved['sections'],
          'wide': ?saved['wide'],
          'house': e.key,
        });
      } on ApiError {
        // A layout naming a device that is not in this home is skipped.
      }
      if (saved['drafts'] is List) {
        await _file('${e.key}').update({
          'drafts': [
            for (final d in saved['drafts'] as List)
              if (d is Map && d['id'] is String && d['spec'] is Map) d,
          ],
        });
      }
    }
  }

  // Drafts (Decision 12): an automation left with changes, kept off.

  Future<List<Map<String, Object?>>> _drafts(String house) async {
    final saved = (await _file(house).read())['drafts'];
    return [
      if (saved is List)
        for (final d in saved)
          if (d is Map) Map<String, Object?>.from(d),
    ];
  }

  static final _draftId = RegExp(r'^draft_[a-z0-9_]+$');

  /// `{spec, form?, id?, editing?, house?}`: keeps an unfinished automation
  /// as a draft. It never runs. [editing] names the saved automation it
  /// changes, when it is one. Saving with a draft's [id] replaces it.
  Future<Map<String, Object?>> saveDraft(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    final spec = objectArg(args, 'spec');
    final form = optStringArg(args, 'form') ?? FlowRecord.rule;
    if (!FlowRecord.sources.contains(form)) {
      throw ApiError(
        'invalid',
        'form must be one of ${FlowRecord.sources.join(', ')}',
      );
    }
    final given = optStringArg(args, 'id');
    if (given != null && !_draftId.hasMatch(given)) {
      throw ApiError('invalid', 'a draft id starts with draft_');
    }
    final id = given ?? 'draft_${DateTime.now().microsecondsSinceEpoch}';
    final name = '${spec['name'] ?? ''}'.trim();
    final draft = {
      'id': id,
      'form': form,
      'name': name.isEmpty ? 'Untitled automation' : name,
      'spec': spec,
      'editing': ?optStringArg(args, 'editing'),
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    };
    final drafts = [
      for (final d in await _drafts(house))
        if (d['id'] != id) d,
      draft,
    ];
    await _file(house).update({'drafts': drafts});
    return {'draft': draft};
  }

  /// `{house?}`: the drafts, newest first.
  Future<Map<String, Object?>> listDrafts(Map<String, Object?> args) async {
    final drafts = await _drafts(_core.houses.target(args));
    drafts.sort((a, b) => '${b['savedAt']}'.compareTo('${a['savedAt']}'));
    return {'drafts': drafts};
  }

  /// `{id, house?}`: drops a draft, once it is saved for real or discarded.
  Future<Map<String, Object?>> removeDraft(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    final id = stringArg(args, 'id');
    final drafts = await _drafts(house);
    if (!drafts.any((d) => d['id'] == id)) {
      throw ApiError('not_found', 'no draft $id');
    }
    await _file(house).update({
      'drafts': [
        for (final d in drafts)
          if (d['id'] != id) d,
      ],
    });
    return {'id': id, 'removed': true};
  }

  /// `{house?}`: a device used most days lately that is not a favourite,
  /// as one card's words, or null. Nothing is starred without a tap.
  Future<Map<String, Object?>> suggestion(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    final since = DateTime.now().toUtc().subtract(_suggestionWindow);
    final history = DriftHistoryStore(_core.db);
    ({Device device, int days})? best;
    for (final d in await _devices(house)) {
      if (d.favourite ||
          d.settings[favouriteSuggestionSetting] == 'dismissed') {
        continue;
      }
      final used = await history.recent(d.id, since: since, limit: 500);
      final days = {
        for (final e in used)
          if (e.by == changedByUser)
            '${e.at.toLocal().year}-${e.at.toLocal().month}-${e.at.toLocal().day}',
      }.length;
      if (days >= _suggestionDays && (best == null || days > best.days)) {
        best = (device: d, days: days);
      }
    }
    if (best == null) return {'suggestion': null};
    return {
      'suggestion': {
        'id': best.device.id,
        'name': best.device.name,
        'days': best.days,
        'words': 'Add ${best.device.name} to Favourites?',
        'why': 'Used on ${best.days} of the last 7 days',
      },
    };
  }

  /// `{id}`: Not now on a suggested favourite. It is not offered again.
  Future<Map<String, Object?>> dismissSuggestion(
    Map<String, Object?> args,
  ) async {
    final id = stringArg(args, 'id');
    await _core.device(id);
    await _core.devices.updateDevice(
      id,
      (d) => d.copyWith(
        settings: {...d.settings, favouriteSuggestionSetting: 'dismissed'},
      ),
    );
    return {'id': id, 'dismissed': true};
  }

  /// `{house?}`: Find it on the network for every device that is not
  /// answering, one after another. Each is asked again, which moves one
  /// that changed its address, and the reply says which came back.
  Future<Map<String, Object?>> findAll(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
    final back = <Map<String, Object?>>[];
    final still = <Map<String, Object?>>[];
    for (final d in await _devices(house)) {
      if (_core.onlineWindowOf(d) == null || _online(d)) continue;
      final reply = await _call('device.refresh', {
        'id': d.id,
        if (args['by'] == changedByAgent) 'by': changedByAgent,
      });
      final now = await _core.device(d.id);
      (reply['ok'] == true && _online(now) ? back : still).add({
        'id': d.id,
        'name': d.name,
        if (now.host != d.host) 'host': now.host,
      });
    }
    return {
      'tried': back.length + still.length,
      'back': back,
      'still': still,
      'message': back.length + still.length == 0
          ? 'Every device is answering'
          : back.isEmpty
          ? 'None came back'
          : '${back.length} came back: ${[for (final b in back) b['name']].join(', ')}',
    };
  }
}
