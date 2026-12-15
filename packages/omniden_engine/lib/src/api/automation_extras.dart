import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'api_error.dart';
import 'automation_view.dart' show thingsDriven, thingsIn;
import 'command_args.dart';
import 'device_history.dart' show callerOf;
import 'engine_core.dart';
import 'home_commands.dart' show houseLocation;
import 'room_control.dart' show lightingCategory;
import 'scene_capture.dart' show capturedActions;
import 'stored_flows.dart' show StoredFlows;
import 'smart_home.dart' show EngineCall;
import 'things_runtime.dart' show personDriverId;
import '../devices/board.dart' show manifestFor;
import '../devices/device.dart';
import '../devices/device_service.dart' show stateKeyOf;
import '../manifest/capability.dart';
import '../manifest/driver_manifest.dart';
import '../storage/database.dart';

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

  for (final group in const ['when', 'onlyIf']) {
    final items = rule[group];
    if (items is! List) continue;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      if (!hasLocation && item.containsKey('sun')) {
        need('$group[$i]', 'location');
      }
      if (!hasPeople && usesPeople(item)) need('$group[$i]', 'people');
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
  AutomationExtras(this._core, this._home, this._call);

  final EngineCore _core;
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

  Future<void> _writeUndo(Map<String, Object?> json) async {
    final temp = File('${_undoFile.path}.$pid.tmp');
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
        highRisk: (c) => c.highRisk,
      );
      before[deviceId] = {
        'state': device.state,
        'restore': restore,
        // What Undo checks has not changed since: every state a person
        // sets on it, as well as each state the scene changes.
        'watch': [
          for (final c in manifest.capabilities)
            if (c.stateJsonPath != null &&
                const {
                  CapabilityType.toggle,
                  CapabilityType.level,
                  CapabilityType.colorTemp,
                }.contains(c.type))
              stateKeyOf(c.stateJsonPath),
        ],
      };
    }
    final result = await run(args);
    final devices = <String, Object?>{};
    for (final e in before.entries) {
      final now = await DriftDeviceStore(_core.db).get(e.key);
      if (now == null) continue;
      devices[e.key] = {...e.value, 'after': now.state};
    }
    final undo = await _readUndo();
    undo[id] = {
      'at': DateTime.now().toUtc().toIso8601String(),
      'devices': devices,
    };
    await _writeUndo(undo);
    return {...result, 'canUndo': devices.isNotEmpty};
  }

  static String _same(Object? v) => jsonEncode(v);

  /// `{id}`: puts back each device the scene's last run changed, to its
  /// state just before the run, unless it changed again since.
  Future<Map<String, Object?>> undoScene(Map<String, Object?> args) async {
    final id = stringArg(args, 'id');
    final undo = await _readUndo();
    final run = undo[id];
    if (run is! Map || run['devices'] is! Map) {
      throw ApiError('not_found', 'There is no run of $id to undo');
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
      final before = Map<String, Object?>.from(kept['state'] as Map? ?? {});
      final after = Map<String, Object?>.from(kept['after'] as Map? ?? {});
      final changed = {
        for (final k in {...before.keys, ...after.keys})
          if (_same(before[k]) != _same(after[k])) k,
      };
      if (changed.isEmpty) continue;
      final watch = {...changed, ...?(kept['watch'] as List?)?.cast<String>()};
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
      'message': restored.isEmpty
          ? 'Nothing to put back'
          : 'Put back ${[for (final r in restored) r['name']].join(', ')}',
    };
  }

  // Rules that still need something.

  Future<({bool location, bool people})> _has(Map<String, Object?> args) async {
    final house = _core.houses.target(args);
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
    return {
      ...listed,
      'automations': [
        for (final a in items.cast<Map<String, Object?>>())
          if (specs[a['id']] case final Map<String, Object?> spec)
            {
              ...a,
              'needs': [
                for (final n in ruleNeeds(
                  spec,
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
            '$name on at 7:00 on weekdays',
            'Turns $name on at 7:00, Monday to Friday.',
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
        idea('$name off at 23:00', 'Turns $name off at 23:00 every day.', {
          'when': [
            {'time': '23:00'},
          ],
          'then': [set(device.id, false)],
        }),
      );
    }
    return {'device': device.id, 'ideas': out.take(2).toList()};
  }

  /// A light in [d]'s room, else any light.
  Future<Device?> _lightNear(Device d) async {
    final lights = [
      for (final l in await DriftDeviceStore(_core.db).all())
        if (_manifest(l)?.category == lightingCategory &&
            _manifest(l)?.capability('power') != null)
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

  /// The capabilities [record] uses on [thing].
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
    final can = {
      for (final c in _manifest(to)?.capabilities ?? const <CapabilitySpec>[])
        c.id,
    };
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
  /// with the automations that would change.
  Future<Map<String, Object?>> offers(Map<String, Object?> args) async {
    final device = await _core.device(stringArg(args, 'id'));
    final m = _manifest(device);
    final can = {
      for (final c in m?.capabilities ?? const <CapabilitySpec>[]) c.id,
    };
    final stored = {
      for (final d in await DriftDeviceStore(_core.db).all()) d.id: d,
    };
    final candidates = <String>{};
    final now = DateTime.now();
    for (final d in stored.values) {
      if (d.id == device.id) continue;
      final window = _core.onlineWindowOf(d);
      final lost = window != null && !d.isOnline(now, window);
      if (lost && _manifest(d)?.category == m?.category) candidates.add(d.id);
    }
    final records = await DriftFlowStore(_core.db).all();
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
          if (_usedOn(r, from).every(can.contains))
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

  /// `{}`: what a look on the network finds that is not in the home yet,
  /// each with a line to show once: "Found a light called Hallway".
  Future<Map<String, Object?>> found(Map<String, Object?> args) async {
    final reply = await _call('thing.add', {'windowMs': 3000});
    if (reply['ok'] != true) return {'found': const []};
    final out = <Map<String, Object?>>[];
    for (final g in (reply['groups'] as List? ?? const [])) {
      if (g is! Map) continue;
      for (final c in (g['candidates'] as List? ?? const [])) {
        if (c is! Map || c['knownAs'] != null) continue;
        final add = c['add'] is Map ? c['add'] as Map : c;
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
