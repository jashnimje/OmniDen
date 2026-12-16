import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'api_error.dart';
import 'automation_view.dart' show thingsDriven, thingsIn;
import 'clock_words.dart' show callHour12, clockWords;
import 'command_args.dart';
import 'device_history.dart' show callerOf;
import 'engine_core.dart';
import 'home_commands.dart' show houseLocation;
import 'room_control.dart' show lightingCategory;
import 'scene_capture.dart' show capturedActions;
import 'stored_flows.dart' show StoredFlows;
import 'smart_home.dart' show EngineCall;
import 'things_runtime.dart' show personDriverId;
import 'versions.dart' show TurnedOffByRemoval;
import '../devices/board.dart' show manifestFor;
import '../devices/device.dart';
import '../devices/device_service.dart' show stateKeyOf;
import '../manifest/capability.dart';
import '../manifest/driver_manifest.dart';
import '../storage/database.dart';

/// What an automation held off by the removal of thing [id] says it needs,
/// naming the thing as it was called ("Needs Old desk, which was removed").
String removedThingNeed(String id, String? name) =>
    'Needs ${name ?? id.replaceAll('_', ' ')}, which was removed';

/// What a rule still needs from the home before it can run: one entry per
/// step that needs it, with the step's path, the words and what fixes it.
/// A rule with needs is saved off.
List<Map<String, Object?>> ruleNeeds(
  Map<String, Object?> rule, {
  required bool hasLocation,
  required bool hasPeople,
}) {
  final out = <Map<String, Object?>>[];
  void need(String path, String what) => out.add({
    'path': path,
    'need': what,
    'words': switch (what) {
      'location' => "Needs the home's location",
      _ => "Needs someone's phone to say where they are",
    },
    'fix': what == 'location' ? 'home-location' : 'places',
  });
  bool usesPeople(Object? item) {
    final text = jsonEncode(item);
    return item is Map &&
        (item.containsKey('people') || text.contains('.home"'));
  }

  // A sun condition inside not, anyOf or allOf needs the location too.
  bool usesSun(Object? item) => switch (item) {
    Map() => item.containsKey('sun') || item.values.any(usesSun),
    List() => item.any(usesSun),
    _ => false,
  };

  for (final group in const ['when', 'onlyIf']) {
    final items = rule[group];
    if (items is! List) continue;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      if (!hasLocation && usesSun(item)) need('$group[$i]', 'location');
      if (!hasPeople && usesPeople(item)) need('$group[$i]', 'people');
    }
  }
  // A step's own conditions: an if, or a keep's while.
  final steps = rule['then'];
  if (!hasLocation && steps is List) {
    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      if (step is! Map) continue;
      final conditions = [
        step['if'],
        if (step['keep'] case final Map keep) keep['while'],
      ];
      if (usesSun(conditions)) need('then[$i]', 'location');
    }
  }
  return out;
}

final _motion = RegExp(r'motion|occupan|presence', caseSensitive: false);
final _contact = RegExp(r'contact|door|window|open', caseSensitive: false);

/// The engine's additions around automations: Undo for a scene run,
/// saving a rule that still needs something as off, putting one device in
/// another's place, the automations offered after an add, and the devices
/// found on the network since setup.
class AutomationExtras {
  AutomationExtras(
    this._core,
    this._home,
    this._call, {
    bool Function(DriverManifest manifest, CapabilitySpec capability)?
    capabilityHighRisk,
  }) : _highRisk = capabilityHighRisk ?? ((_, c) => c.highRisk);

  final EngineCore _core;

  /// Whether a capability needs the user's approval, as a flow step: Undo
  /// keeps none of those, so it can never run one, for an agent or anyone.
  final bool Function(DriverManifest manifest, CapabilitySpec capability)
  _highRisk;
  final Directory _home;
  final EngineCall _call;

  File get _undoFile => File('${_home.absolute.path}/scene_undo.json');

  /// The commands it adds, and [table] with its wrappers over the ones it
  /// changes.
  Map<String, CommandHandler> wrap(Map<String, CommandHandler> table) {
    CommandHandler inner(String name) =>
        table[name] ?? (_) async => throw ApiError('unknown_command', name);
    final runScene = inner('scene.run');
    final save = inner('automation.save');
    final enable = inner('automation.enable');
    final list = inner('automation.list');
    final words = inner('rule.words');
    final add = inner('thing.add');
    return {
      ...table,
      'scene.run': (args) => _runScene(args, runScene),
      'scene.undo': undoScene,
      'automation.save': (args) => _save(args, save),
      'automation.enable': (args) => _enable(args, enable),
      'automation.list': (args) => _list(args, list),
      'rule.words': (args) => _words(args, words),
      'automation.ideas': ideas,
      'device.replace': replace,
      'device.replace.offers': offers,
      'thing.found': found,
      'thing.add': (args) => _add(args, add),
    };
  }

  // Undo for a scene run (Decision 9).

  Future<Map<String, Object?>> _readUndo() async {
    try {
      final json = jsonDecode(await _undoFile.readAsString());
      if (json is Map) return Map<String, Object?>.from(json);
    } on FileSystemException {
      // No scene has run yet.
    } on FormatException {
      // A damaged file is as if nothing can be undone.
    }
    return {};
  }

  /// Each read and write of [_undoFile] in turn, so two scenes run at once
  /// both keep their Undo.
  Future<void> _undoTurn = Future.value();
  var _undoWrites = 0;

  Future<T> _undoLocked<T>(Future<T> Function() body) {
    final result = _undoTurn.then((_) => body());
    _undoTurn = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _writeUndo(Map<String, Object?> json) async {
    final temp = File('${_undoFile.path}.$pid.${_undoWrites++}.tmp');
    await temp.writeAsString(jsonEncode(json), flush: true);
    await temp.rename(_undoFile.path);
  }

  /// Runs a scene after keeping how every device it changes is now, so
  /// `scene.undo` can put them back from any client.
  Future<Map<String, Object?>> _runScene(
    Map<String, Object?> args,
    CommandHandler run,
  ) async {
    final id = stringArg(args, 'id');
    final record = await DriftFlowStore(_core.db).get(id);
    if (record == null || record.source != FlowRecord.scene) return run(args);
    final before = <String, Map<String, Object?>>{};
    for (final deviceId in thingsDriven(record.json)) {
      final device = await DriftDeviceStore(_core.db).get(deviceId);
      final manifest = device == null
          ? null
          : manifestFor(_core.registry, device);
      if (device == null || manifest == null) continue;
      final restore = capturedActions(
        device,
        manifest,
        highRisk: (c) => _highRisk(manifest, c),
      );
      before[deviceId] = {
        'state': device.state,
        'restore': restore,
        // What Undo puts back and checks has not changed since: every
        // state a person sets on it, and each one the Undo steps set. A
        // reading such as watts or signal is left out, as it moves on
        // its own.
        'watch': {
          for (final c in manifest.capabilities)
            if (c.stateJsonPath != null &&
                (const {
                      CapabilityType.toggle,
                      CapabilityType.level,
                      CapabilityType.colorTemp,
                    }.contains(c.type) ||
                    restore.any((s) => s['do'] == '$deviceId.${c.id}')))
              ?stateKeyOf(c.stateJsonPath),
        }.toList(),
      };
    }
    final result = await run(args);
    final devices = <String, Object?>{};
    var changed = false;
    for (final e in before.entries) {
      final now = await DriftDeviceStore(_core.db).get(e.key);
      if (now == null) continue;
      final kept = {...e.value, 'after': now.state};
      devices[e.key] = kept;
      if (_changedKeys(kept).isNotEmpty) changed = true;
    }
    final revision = StoredFlows.revisionOf(StoredFlows.flowJsonOf(record));
    return _undoLocked(() async {
      final undo = await _readUndo();
      // A run that changed nothing (the scene ran twice) keeps the Undo of
      // the run that did, so Undo still puts back how things were before it,
      // as long as the scene is the same one. An edited scene's old Undo
      // could put back what the scene no longer touches.
      final last = undo[id];
      final sameScene = last is Map && last['revision'] == revision;
      if (changed || !sameScene) {
        undo[id] = {
          'at': DateTime.now().toUtc().toIso8601String(),
          'revision': revision,
          'devices': devices,
        };
        await _writeUndo(undo);
      }
      return {...result, 'canUndo': changed || _changedAny(undo[id])};
    });
  }

  /// The state keys of a kept device that the scene's run changed, among
  /// those Undo watches.
  static Set<String> _changedKeys(Map<Object?, Object?> kept) {
    final before = kept['state'] as Map? ?? const {};
    final after = kept['after'] as Map? ?? const {};
    return {
      for (final k in (kept['watch'] as List? ?? const []).cast<String>())
        if (_same(before[k]) != _same(after[k])) k,
    };
  }

  /// Whether a kept run changed any device, so Undo has something to do.
  static bool _changedAny(Object? run) =>
      run is Map &&
      run['devices'] is Map &&
      (run['devices'] as Map).values.any(
        (d) => d is Map && _changedKeys(d).isNotEmpty,
      );

  static String _same(Object? v) => jsonEncode(v);

  /// `{id}`: puts back each device the scene's last run changed, to its
  /// state just before the run, unless it changed again since.
  Future<Map<String, Object?>> undoScene(Map<String, Object?> args) =>
      _undoLocked(() => _undoScene(args));

  Future<Map<String, Object?>> _undoScene(Map<String, Object?> args) async {
    final id = stringArg(args, 'id');
    final undo = await _readUndo();
    final run = undo[id];
    if (run is! Map || run['devices'] is! Map) {
      throw ApiError('not_found', 'There is no run of $id to undo');
    }
    final record = await DriftFlowStore(_core.db).get(id);
    if (record == null ||
        (run['revision'] != null &&
            run['revision'] !=
                StoredFlows.revisionOf(StoredFlows.flowJsonOf(record)))) {
      undo.remove(id);
      await _writeUndo(undo);
      throw ApiError(
        'not_found',
        'The scene changed after its last run, so there is nothing to undo',
      );
    }
    final restored = <Map<String, Object?>>[];
    final skipped = <Map<String, Object?>>[];
    for (final e in (run['devices'] as Map).entries) {
      final deviceId = '${e.key}';
      final kept = e.value as Map;
      final device = await DriftDeviceStore(_core.db).get(deviceId);
      if (device == null) {
        skipped.add({'id': deviceId, 'why': 'It was removed'});
        continue;
      }
      final after = Map<String, Object?>.from(kept['after'] as Map? ?? {});
      if (_changedKeys(kept).isEmpty) continue;
      final watch = (kept['watch'] as List? ?? const []).cast<String>();
      if (watch.any((k) => _same(device.state[k]) != _same(after[k]))) {
        skipped.add({
          'id': deviceId,
          'name': device.name,
          'why': 'It changed again after the scene',
        });
        continue;
      }
      try {
        for (final step in (kept['restore'] as List? ?? const [])) {
          if (step is! Map || step['do'] is! String) continue;
          final ref = step['do'] as String;
          final dot = ref.indexOf('.');
          await _core.devices.invoke(
            ref.substring(0, dot),
            ref.substring(dot + 1),
            Map<String, Object?>.from(step['params'] as Map? ?? const {}),
            by: callerOf(args),
          );
        }
        restored.add({'id': deviceId, 'name': device.name});
      } catch (e) {
        skipped.add({
          'id': deviceId,
          'name': device.name,
          'why': 'It did not answer',
        });
      }
    }
    undo.remove(id);
    await _writeUndo(undo);
    return {
      'id': id,
      'restored': restored,
      'skipped': skipped,
      'message': _undoWords(restored, skipped),
    };
  }

  /// What Undo did, in words: what it put back, and each thing it left and
  /// why, since the person sees only these words.
  static String _undoWords(
    List<Map<String, Object?>> restored,
    List<Map<String, Object?>> skipped,
  ) {
    String left(Map<String, Object?> s) => switch (s['why']) {
      'It was removed' => 'was removed',
      'It changed again after the scene' =>
        'changed again after the scene, so it was left as it is',
      _ => 'did not answer, so it was not put back',
    };
    final parts = [
      if (restored.isNotEmpty)
        'Put back ${[for (final r in restored) r['name']].join(', ')}',
      for (final s in skipped)
        '${s['name'] ?? '${s['id']}'.replaceAll('_', ' ')} ${left(s)}',
    ];
    return parts.isEmpty ? 'Nothing to put back' : parts.join('. ');
  }

  // Rules that still need something.

  /// The house a save is about: the one it names, its rule's, or, for a
  /// rule saved again with no house (`device.replace`), the house it is in.
  String _saveHouse(Map<String, Object?> args) {
    final houses = _core.houses;
    final spec = args['spec'];
    final id = args['id'] ?? (spec is Map ? spec['id'] : null);
    return houses.resolve(args['house']) ??
        houses.resolve(spec is Map ? spec['house'] : null) ??
        (id is String ? houses.flowHouses[id] : null) ??
        houses.target(args);
  }

  Future<({bool location, bool people})> _has(Map<String, Object?> args) async {
    final house = _saveHouse(args);
    final people = (await DriftDeviceStore(
      _core.db,
    ).all()).any((d) => d.driverId == personDriverId);
    return (location: houseLocation(_core, house) != null, people: people);
  }

  Future<List<Map<String, Object?>>> _needsOf(
    Object? spec,
    Map<String, Object?> args,
  ) async {
    if (spec is! Map) return const [];
    final has = await _has(args);
    return ruleNeeds(
      Map<String, Object?>.from(spec),
      hasLocation: has.location,
      hasPeople: has.people,
    );
  }

  /// A rule that still needs something is saved off, and says what.
  Future<Map<String, Object?>> _save(
    Map<String, Object?> args,
    CommandHandler save,
  ) async {
    if (args['form'] != FlowRecord.rule) return save(args);
    final needs = await _needsOf(args['spec'], args);
    if (needs.isEmpty) return save(args);
    final spec = {
      ...Map<String, Object?>.from(args['spec'] as Map),
      'enabled': false,
    };
    final saved = await runZoned(
      () => save({...args, 'spec': spec}),
      zoneValues: {
        if (needs.any((n) => n['need'] == 'location'))
          StoredFlows.savingOffForLocation: true,
      },
    );
    return {...saved, 'enabled': false, 'needs': needs};
  }

  /// Turning on a rule that still needs something says what, and stays off.
  Future<Map<String, Object?>> _enable(
    Map<String, Object?> args,
    CommandHandler enable,
  ) async {
    if (args['enabled'] != false && args['id'] is String) {
      final record = await DriftFlowStore(_core.db).get(args['id'] as String);
      if (record?.source == FlowRecord.rule) {
        final needs = await _needsOf(record!.spec, args);
        if (needs.isNotEmpty) {
          throw ApiError('needs', '${needs.first['words']} to turn it on');
        }
      }
    }
    return enable(args);
  }

  Future<Map<String, Object?>> _list(
    Map<String, Object?> args,
    CommandHandler list,
  ) async {
    final listed = await list(args);
    final items = listed['automations'];
    if (items is! List) return listed;
    final specs = {
      for (final r in await DriftFlowStore(_core.db).all())
        if (r.source == FlowRecord.rule) '${r.json['id']}': r.spec,
    };
    final has = await _has(args);
    final waiting = await TurnedOffByRemoval(_core.db).waiting();
    return {
      ...listed,
      'automations': [
        for (final a in [
          for (final i in items)
            if (i is Map) Map<String, Object?>.from(i),
        ])
          if (specs[a['id']] != null || waiting[a['id']] != null)
            {
              ...a,
              'needs': [
                for (final d in waiting[a['id']] ?? const [])
                  removedThingNeed(d.id, d.name),
                if (specs[a['id']] case final Map spec)
                  for (final n in ruleNeeds(
                    Map<String, Object?>.from(spec),
                    hasLocation: has.location,
                    hasPeople: has.people,
                  ))
                    n['words'],
              ],
            }
          else
            a,
      ],
    };
  }

  Future<Map<String, Object?>> _words(
    Map<String, Object?> args,
    CommandHandler words,
  ) async {
    final result = await words(args);
    return {...result, 'needs': await _needsOf(args['rule'], args)};
  }

  // Automations offered after an add.

  DriverManifest? _manifest(Device d) => manifestFor(_core.registry, d);

  /// `{device}`: two filled-in automations for a device just added, each to
  /// check in the editor and save. A kind with nothing to offer gets none.
  Future<Map<String, Object?>> ideas(Map<String, Object?> args) async {
    final device = await _core.device(stringArg(args, 'device'));
    final m = _manifest(device);
    if (m == null) return {'ideas': const []};
    final power = m.capability('power');
    final name = device.name;
    // As the caller reads the time: "7:00 AM" on a 12-hour clock.
    final morning = clockWords('07:00', hour12: callHour12);
    final night = clockWords('23:00', hour12: callHour12);
    Map<String, Object?> idea(
      String title,
      String why,
      Map<String, Object?> spec,
    ) => {
      'name': title,
      'description': why,
      'spec': {'name': title, ...spec},
    };
    Map<String, Object?> set(String id, bool on) => {
      'do': '$id.power',
      'params': {'value': on},
    };
    final out = <Map<String, Object?>>[];
    final sensors = [
      for (final c in m.capabilities)
        if (c.type == CapabilityType.sensor && c.stateJsonPath != null) c,
    ];
    final motion = sensors
        .where((c) => _motion.hasMatch(c.id) || _motion.hasMatch(c.label))
        .firstOrNull;
    final contact = sensors
        .where((c) => _contact.hasMatch(c.id) || _contact.hasMatch(c.label))
        .firstOrNull;
    if (motion != null) {
      final key = '${device.id}.${stateKeyOf(motion.stateJsonPath)}';
      final light = await _lightNear(device);
      if (light != null) {
        out.add(
          idea(
            '${light.name} on when $name sees someone',
            'Turns ${light.name} on when $name sees someone, and off again '
                'after 5 minutes with nobody seen.',
            {
              'when': [
                {
                  'on': key,
                  'change': {'to': true},
                },
              ],
              'then': [
                set(light.id, true),
                {'wait': 300000},
                set(light.id, false),
              ],
              'mode': 'restart',
            },
          ),
        );
      }
      out.add(
        idea(
          'Tell me when $name sees someone while everyone is out',
          'A notification when $name sees someone and nobody is home.',
          {
            'when': [
              {
                'on': key,
                'change': {'to': true},
              },
            ],
            'onlyIf': [
              {'people': 'all_away'},
            ],
            'then': [
              {
                'notify': {'title': '$name saw someone'},
              },
            ],
          },
        ),
      );
    } else if (contact != null) {
      final key = '${device.id}.${stateKeyOf(contact.stateJsonPath)}';
      out
        ..add(
          idea(
            'Tell me when $name opens',
            'A notification each time it opens.',
            {
              'when': [
                {
                  'on': key,
                  'change': {'to': true},
                },
              ],
              'then': [
                {
                  'notify': {'title': '$name opened'},
                },
              ],
            },
          ),
        )
        ..add(
          idea(
            'Tell me when $name stays open',
            'A notification when it has been open for 10 minutes.',
            {
              'when': [
                {
                  'on': key,
                  'change': {'to': true},
                  'for': 600000,
                },
              ],
              'then': [
                {
                  'notify': {'title': '$name has been open for 10 minutes'},
                },
              ],
            },
          ),
        );
    } else if (power != null && power.type == CapabilityType.toggle) {
      if (m.category == lightingCategory) {
        out.add(
          idea('$name on at sunset', 'Turns $name on when the sun sets.', {
            'when': [
              {'sun': 'sunset'},
            ],
            'then': [set(device.id, true)],
          }),
        );
      } else {
        out.add(
          idea(
            '$name on at $morning on weekdays',
            'Turns $name on at $morning, Monday to Friday.',
            {
              'when': [
                {
                  'time': '07:00',
                  'days': ['mon', 'tue', 'wed', 'thu', 'fri'],
                },
              ],
              'then': [set(device.id, true)],
            },
          ),
        );
      }
      out.add(
        idea('$name off at $night', 'Turns $name off at $night every day.', {
          'when': [
            {'time': '23:00'},
          ],
          'then': [set(device.id, false)],
        }),
      );
    }
    return {'device': device.id, 'ideas': out.take(2).toList()};
  }

  /// A light in [d]'s room, else any light of [d]'s house: an automation
  /// can only use things of its own house.
  Future<Device?> _lightNear(Device d) async {
    final house = _core.houses.thingHouses[d.id];
    final lights = [
      for (final l in await DriftDeviceStore(_core.db).all())
        if (_manifest(l)?.category == lightingCategory &&
            _manifest(l)?.capability('power') != null &&
            (house == null || _core.houses.thingIn(l.id, house)))
          l,
    ];
    return lights
            .where((l) => l.room != null && l.room == d.room)
            .firstOrNull ??
        lights.firstOrNull;
  }

  // One device in another's place.

  /// [json] with every reference to the thing [from] pointing at [to]:
  /// `from` itself and `from.something`.
  static Object? swap(Object? json, String from, String to) => switch (json) {
    final String s when s == from => to,
    final String s when s.startsWith('$from.') =>
      '$to${s.substring(from.length)}',
    final Map<String, Object?> m => {
      for (final e in m.entries) e.key: swap(e.value, from, to),
    },
    final Map m => {
      for (final e in m.entries) '${e.key}': swap(e.value, from, to),
    },
    final List l => [for (final v in l) swap(v, from, to)],
    _ => json,
  };

  /// What an automation may use on [device]: each capability by its id and
  /// by the state key it reports under. A rule reads a state by its key, so
  /// a Home Assistant light's power is `state`, not `power`.
  Set<String> _canDo(Device device) => {
    for (final c
        in _manifest(device)?.capabilities ?? const <CapabilitySpec>[]) ...[
      c.id,
      ?stateKeyOf(c.stateJsonPath),
    ],
  };

  /// The capabilities and state keys [record] uses on [thing].
  static Set<String> _usedOn(FlowRecord record, String thing) {
    final out = <String>{};
    void walk(Object? v) {
      switch (v) {
        case final String s when s.startsWith('$thing.'):
          out.add(s.substring(thing.length + 1).split('.').first);
        case final Map m:
          if (m['deviceId'] == thing && m['capability'] is String) {
            out.add(m['capability'] as String);
          }
          m.values.forEach(walk);
        case final List l:
          l.forEach(walk);
      }
    }

    walk(record.spec ?? record.json);
    return out;
  }

  Future<List<FlowRecord>> _using(String thing) async => [
    for (final r in await DriftFlowStore(_core.db).all())
      if (thingsIn(r.json['nodes']).contains(thing) ||
          jsonEncode(r.spec ?? const {}).contains('"$thing.'))
        r,
  ];

  /// `{from, to, dryRun?}`: every automation and scene that uses [from]
  /// uses [to] instead. With `dryRun` it only says which would change. One
  /// that uses something [to] cannot do is left as it is and named.
  Future<Map<String, Object?>> replace(Map<String, Object?> args) async {
    final from = stringArg(args, 'from');
    final to = await _core.device(stringArg(args, 'to'));
    if (from == to.id) throw ApiError('invalid', 'from and to are the same');
    final can = _canDo(to);
    final changed = <Map<String, Object?>>[];
    final cannot = <Map<String, Object?>>[];
    for (final r in await _using(from)) {
      final name = '${r.json['name'] ?? r.json['id']}';
      final id = '${r.json['id']}';
      final missing = _usedOn(r, from).where((c) => !can.contains(c)).toList();
      if (missing.isNotEmpty) {
        cannot.add({
          'id': id,
          'name': name,
          'why': '${to.name} cannot ${missing.join(', ')}',
        });
        continue;
      }
      if (args['dryRun'] != true) {
        final spec = r.source == FlowRecord.graph
            ? swap(r.json, from, to.id)
            : swap(r.spec, from, to.id);
        final saved = await _call('automation.save', {
          'form': r.source,
          'spec': spec,
          'id': id,
          'replace': true,
          'trusted': r.approved,
        });
        if (saved['ok'] != true) {
          final error = saved['error'];
          cannot.add({
            'id': id,
            'name': name,
            'why': error is Map
                ? '${error['message']}'
                : 'It could not be saved',
          });
          continue;
        }
      }
      changed.add({'id': id, 'name': name});
    }
    final n = changed.length;
    return {
      'from': from,
      'to': to.id,
      'automations': changed,
      'cannot': cannot,
      'dryRun': args['dryRun'] == true,
      'message': args['dryRun'] == true
          ? 'Use ${to.name} in its place in $n automation${n == 1 ? '' : 's'}'
          : '${to.name} is in its place in $n automation${n == 1 ? '' : 's'}',
    };
  }

  /// `{id}`: the devices [id] could stand in for: one of the same kind that
  /// is not answering, or one removed that automations still name, each
  /// with the automations that would change. All of them in [id]'s house,
  /// since an automation can only use things of its own house.
  Future<Map<String, Object?>> offers(Map<String, Object?> args) async {
    final device = await _core.device(stringArg(args, 'id'));
    final m = _manifest(device);
    final can = _canDo(device);
    final houses = _core.houses;
    final house = houses.thingHouses[device.id];
    bool ofHouse(FlowRecord r) =>
        house == null ||
        (houses.flowHouses['${r.json['id']}'] ?? house) == house;
    final stored = {
      for (final d in await DriftDeviceStore(_core.db).all()) d.id: d,
    };
    final candidates = <String>{};
    final now = DateTime.now();
    for (final d in stored.values) {
      if (d.id == device.id) continue;
      if (house != null && !houses.thingIn(d.id, house)) continue;
      final window = _core.onlineWindowOf(d);
      final lost = window != null && !d.isOnline(now, window);
      if (lost && _manifest(d)?.category == m?.category) candidates.add(d.id);
    }
    final records = [
      for (final r in await DriftFlowStore(_core.db).all())
        if (ofHouse(r)) r,
    ];
    for (final r in records) {
      for (final thing in thingsIn(r.json['nodes'])) {
        if (!stored.containsKey(thing) &&
            !_core.builtInThings.containsKey(thing) &&
            thing != device.id) {
          candidates.add(thing);
        }
      }
    }
    final out = <Map<String, Object?>>[];
    for (final from in candidates) {
      final uses = [
        for (final r in await _using(from))
          if (ofHouse(r) && _usedOn(r, from).every(can.contains))
            {'id': r.json['id'], 'name': r.json['name'] ?? r.json['id']},
      ];
      if (uses.isEmpty) continue;
      final name = stored[from]?.name ?? from;
      out.add({
        'from': from,
        'name': name,
        'removed': !stored.containsKey(from),
        'automations': uses,
        'words':
            'Use ${device.name} in place of $name in ${uses.length} '
            'automation${uses.length == 1 ? '' : 's'}',
      });
    }
    return {'id': device.id, 'offers': out};
  }

  // Devices found since setup.

  /// The groups the last look on the network found, from Add or from
  /// `thing.found {scan: true}`.
  List<Object?> _lastFind = const [];

  /// A look on the network (a `thing.add` with nothing to add) is kept, so
  /// Home can mention what it found without looking again.
  Future<Map<String, Object?>> _add(
    Map<String, Object?> args,
    CommandHandler add,
  ) async {
    final result = await add(args);
    final looked = args['candidate'] == null && args['driver'] == null;
    if (looked && result['groups'] is List) {
      _lastFind = result['groups'] as List;
    }
    return result;
  }

  /// `{scan?}`: what the last look on the network found that is not in the
  /// home yet, each with a line to show once: "Found a light called
  /// Hallway". With `scan` it looks again first.
  Future<Map<String, Object?>> found(Map<String, Object?> args) async {
    if (args['scan'] == true) {
      // An agent's look names its methods, none of which opens a USB port.
      await _call('thing.add', {'windowMs': 3000, 'methods': ?args['methods']});
    }
    final known = {
      for (final d in await DriftDeviceStore(_core.db).all()) ...[
        if (d.stableId != null) d.stableId!.toLowerCase(),
        d.host,
      ],
    };
    final out = <Map<String, Object?>>[];
    for (final g in _lastFind) {
      if (g is! Map) continue;
      for (final c in (g['candidates'] as List? ?? const [])) {
        if (c is! Map || c['knownAs'] != null) continue;
        final add = c['add'] is Map ? c['add'] as Map : c;
        // Added since the look.
        if (known.contains('${add['stableId']}'.toLowerCase()) ||
            known.contains(add['host'])) {
          continue;
        }
        final name = '${add['name'] ?? c['name'] ?? g['name'] ?? 'a device'}';
        final kind = switch (g['category']) {
          lightingCategory => 'a light',
          'power' => 'a plug',
          'media' => 'a TV or speaker',
          'sensor' => 'a sensor',
          _ => 'a device',
        };
        out.add({
          'key': '${add['stableId'] ?? add['host'] ?? name}',
          'driver': g['driver'],
          'name': name,
          'words': 'Found $kind called $name',
          'candidate': Map<String, Object?>.from(c),
        });
      }
    }
    return {'found': out};
  }
}
