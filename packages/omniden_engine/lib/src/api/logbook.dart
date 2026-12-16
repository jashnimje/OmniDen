import 'dart:convert';

import 'package:drift/drift.dart';

import 'api_error.dart';
import 'command_args.dart';
import 'engine_core.dart';
import 'history_words.dart';
import 'house_things.dart' show houseModeThing, houseNameOf, securityThing;
import 'houses.dart' show houseThingOf;
import 'things_runtime.dart' show personDriverId, phoneDriverId, placeDriverId;
import '../devices/device.dart';
import '../storage/database.dart';

/// What a logbook entry is about.
const logbookKinds = ['device', 'automation', 'person', 'mode', 'security'];

/// The most entries one logbook read gives.
const logbookMost = 200;

/// How many lines Home's Activity shows, and the most it may ask for.
const activityShown = 5;
const activityMost = 20;

/// The most logbook pages Home's Activity reads for one day. A day with
/// more than this many changes is counted as at least that many.
const _activityPages = 10;

/// The home logbook: one timeline, newest first, of devices changing,
/// automations running, people arriving and leaving, and the house and
/// security modes changing, each in plain words.
///
/// `logbook.list {kinds?, device?, person?, automation?, since?, before?,
/// skip?, limit?, house?, day?, utcOffsetMinutes?, nextUtcOffsetMinutes?}`:
/// entries are `{at, kind, title, text, ...}`, with the `device`, `person`,
/// `automation` (and its `run` and `outcome`) they are about. Times are whole seconds, so a page goes on from `next`
/// (`{before, skip}`): the entries before `before`, skipping the first
/// `skip`, which the last page already had. A change with no plain words
/// (a raw key, the reading that only says how presence was known) is left
/// out, as Activity leaves it out.
class LogbookCommands {
  LogbookCommands(this._core);

  final EngineCore _core;

  Map<String, CommandHandler> get commands => {
    'logbook.list': list,
    'home.activity': activity,
  };

  static const _chunk = 500;
  static const _chunks = 20;

  Future<Map<String, Object?>> list(Map<String, Object?> args) async {
    final kinds = _kinds(args['kinds']);
    final limit = optIntArg(args, 'limit') ?? 50;
    if (limit < 1 || limit > logbookMost) {
      throw ApiError('invalid', 'limit must be 1 to $logbookMost');
    }
    final skip = optIntArg(args, 'skip') ?? 0;
    if (skip < 0 || skip > 1000) {
      throw ApiError('invalid', 'skip must be 0 to 1000');
    }
    var since = optDateArg(args, 'since');
    var before = optDateArg(args, 'before');
    // One day, as YYYY-MM-DD: from its midnight to the next. The day is
    // the caller's: a phone sends its offset from UTC that day
    // (`utcOffsetMinutes`), since the hub may keep another time zone.
    // Without it the day is the hub's own. A day the clocks change in has
    // another offset at its end (`nextUtcOffsetMinutes`, the offset at the
    // next midnight), and is 23 or 25 hours long.
    int? offsetArg(String name) {
      final minutes = optIntArg(args, name);
      if (minutes != null && minutes.abs() > 14 * 60) {
        throw ApiError('invalid', '$name must be -840 to 840');
      }
      return minutes;
    }

    final offset = offsetArg('utcOffsetMinutes');
    final nextOffset = offsetArg('nextUtcOffsetMinutes') ?? offset;
    if (optStringArg(args, 'day') case final String day) {
      final start = DateTime.tryParse(day);
      if (start == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) {
        throw ApiError('invalid', 'day must be YYYY-MM-DD');
      }
      DateTime midnight(int dayOf, int? offset) => offset == null
          ? DateTime(start.year, start.month, dayOf)
          : DateTime.utc(
              start.year,
              start.month,
              dayOf,
            ).subtract(Duration(minutes: offset));
      // `since` is exclusive and times are whole seconds, so the day starts
      // a second before midnight to keep an entry at 00:00:00.
      since = midnight(start.day, offset).subtract(const Duration(seconds: 1));
      final end = midnight(start.day + 1, nextOffset);
      // A page's cursor (`before`) inside the day goes on from there.
      before = before != null && before.isBefore(end) ? before : end;
    }
    final room = optStringArg(args, 'room');
    final device = optStringArg(args, 'device');
    final person = optStringArg(args, 'person');
    final automation = optStringArg(args, 'automation');
    final house = _core.houses.resolve(args['house']);
    final want = limit + skip;
    await _core.history.settle();

    final devices = {
      for (final d in await DriftDeviceStore(_core.db).all()) d.id: d,
    };
    if (device != null && !devices.containsKey(device)) {
      throw ApiError('not_found', 'no device $device');
    }
    if (person != null && devices[person]?.driverId != personDriverId) {
      throw ApiError('not_found', 'no person $person');
    }
    // A room shows what its devices did, and no automation runs.
    final inRoom = room == null
        ? null
        : {
            for (final d in devices.values)
              if (d.room == room) d.id,
          };
    if (room != null &&
        !(await DriftRoomStore(_core.db).all()).any((r) => r.id == room)) {
      throw ApiError('not_found', 'no room $room');
    }
    final flows = await DriftFlowStore(_core.db).all();
    final names = {
      for (final f in flows)
        if (f.json['id'] is String)
          f.json['id'] as String: '${f.json['name'] ?? f.json['id']}',
    };
    final places = {
      for (final d in devices.values)
        if (d.driverId == placeDriverId) d.id: d.name,
    };

    final entries = <_Entry>[];
    final wantsHistory =
        automation == null && kinds.any((k) => k != 'automation');
    var historyDone = !wantsHistory;
    if (wantsHistory) {
      final id = device ?? person;
      for (var page = 0; page < _chunks; page++) {
        final rows = await _historyRows(id, since, before, page * _chunk);
        for (final r in rows) {
          if (inRoom != null && !inRoom.contains(r.read<String>('device_id'))) {
            continue;
          }
          final e = _ofHistory(r, devices, names, places, kinds, house);
          if (e != null) entries.add(e);
        }
        if (rows.length < _chunk) {
          historyDone = true;
          break;
        }
        if (entries.length >= want) break;
      }
    }
    var runsDone = true;
    if (kinds.contains('automation') &&
        device == null &&
        person == null &&
        room == null) {
      final rows = await _runRows(automation, since, before, want);
      runsDone = rows.length < want;
      for (final r in rows) {
        final e = _ofRun(r, names, house);
        if (e != null) entries.add(e);
      }
    }
    entries.sort(_Entry.newestFirst);
    final page = entries.skip(skip).take(limit).toList();
    final more = entries.length > want || !historyDone || !runsDone;
    Map<String, Object?>? next;
    if (more && page.isNotEmpty) {
      final oldest = page.last.at;
      final same = page.reversed
          .takeWhile((e) => e.at.isAtSameMomentAs(oldest))
          .length;
      // Asking up to the end of the oldest second skips none of it.
      final carried =
          before != null &&
              oldest.add(const Duration(seconds: 1)).isAtSameMomentAs(before)
          ? skip
          : 0;
      next = {
        'before': oldest.add(const Duration(seconds: 1)).toIso8601String(),
        'skip': same + (page.length == same ? carried : 0),
      };
    }
    return {
      'entries': [for (final e in page) e.json],
      'next': ?next,
    };
  }

  /// Home's Activity: what changed and ran in the house today, kept short.
  ///
  /// `home.activity {day?, utcOffsetMinutes?, nextUtcOffsetMinutes?,
  /// house?, limit?}` reads the day's device changes, whoever made them (a
  /// person, an automation or the device itself), and its automation runs
  /// from the logbook. Each device and each automation is one line: its
  /// newest entry, with `count` for how many it had that day and `text`
  /// saying both ("Turned off by you, 4 changes today"). People, places
  /// and phones are left out, as Home leaves them out. The newest [limit]
  /// lines come back (default [activityShown]) with `changes`, every entry
  /// of the day, `things`, every line, and `complete`, false when the day
  /// had more entries than were read. Without `day` the day is the hub's
  /// today. `omni activity`.
  Future<Map<String, Object?>> activity(Map<String, Object?> args) async {
    final limit = optIntArg(args, 'limit') ?? activityShown;
    if (limit < 1 || limit > activityMost) {
      throw ApiError('invalid', 'limit must be 1 to $activityMost');
    }
    final now = DateTime.now();
    final day =
        optStringArg(args, 'day') ??
        '${now.year}-${_two(now.month)}-${_two(now.day)}';
    final phones = {
      for (final d in await DriftDeviceStore(_core.db).all())
        if (d.driverId == phoneDriverId) d.id,
    };
    final read = {
      'kinds': const ['device', 'automation'],
      'day': day,
      'utcOffsetMinutes': ?args['utcOffsetMinutes'],
      'nextUtcOffsetMinutes': ?args['nextUtcOffsetMinutes'],
      'house': ?args['house'],
      'limit': logbookMost,
    };
    final lines = <String, _Line>{};
    var changes = 0;
    Map<String, Object?>? next;
    for (var page = 0; page < _activityPages; page++) {
      final r = await list({
        ...read,
        if (next != null) ...{'before': next['before'], 'skip': next['skip']},
      });
      for (final e in (r['entries'] as List).cast<Map<String, Object?>>()) {
        final device = e['device'];
        if (device is String && phones.contains(device)) continue;
        changes++;
        // Newest first, so a thing's first entry is its newest.
        lines.putIfAbsent('${e['kind']}:${device ?? e['automation']}', () {
          return _Line(e);
        }).count++;
      }
      next = r['next'] as Map<String, Object?>?;
      if (next == null) break;
    }
    return {
      'day': day,
      'changes': changes,
      'things': lines.length,
      'complete': next == null,
      'entries': [for (final l in lines.values.take(limit)) l.json],
    };
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static List<String> _kinds(Object? raw) {
    if (raw == null) return logbookKinds;
    final list = raw is String
        ? raw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty)
        : raw is List
        ? raw.map((k) => '$k')
        : throw ApiError('invalid', 'kinds must be a list of kinds');
    final kinds = list.toList();
    for (final k in kinds) {
      if (!logbookKinds.contains(k)) {
        throw ApiError(
          'invalid',
          'kinds are ${logbookKinds.join(', ')}, not $k',
        );
      }
    }
    return kinds.isEmpty ? logbookKinds : kinds;
  }

  static int _seconds(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  Future<List<QueryRow>> _historyRows(
    String? id,
    DateTime? since,
    DateTime? before,
    int offset,
  ) => _core.db
      .customSelect(
        'SELECT id, device_id, key, value_json, at, changed_by '
        'FROM device_history WHERE 1 = 1'
        '${id == null ? '' : ' AND device_id = ?'}'
        '${since == null ? '' : ' AND at > ?'}'
        '${before == null ? '' : ' AND at < ?'}'
        ' ORDER BY at DESC, id DESC LIMIT ? OFFSET ?',
        variables: [
          if (id != null) Variable.withString(id),
          if (since != null) Variable.withInt(_seconds(since)),
          if (before != null) Variable.withInt(_seconds(before)),
          Variable.withInt(_chunk),
          Variable.withInt(offset),
        ],
      )
      .get();

  Future<List<QueryRow>> _runRows(
    String? flow,
    DateTime? since,
    DateTime? before,
    int limit,
  ) => _core.db
      .customSelect(
        'SELECT id, flow_id, outcome, started_at, trace_json '
        'FROM execution_log WHERE 1 = 1'
        '${flow == null ? '' : ' AND flow_id = ?'}'
        '${since == null ? '' : ' AND started_at > ?'}'
        '${before == null ? '' : ' AND started_at < ?'}'
        " AND outcome != 'dropped'"
        ' ORDER BY started_at DESC, id DESC LIMIT ?',
        variables: [
          if (flow != null) Variable.withString(flow),
          if (since != null) Variable.withInt(_seconds(since)),
          if (before != null) Variable.withInt(_seconds(before)),
          Variable.withInt(limit),
        ],
      )
      .get();

  _Entry? _ofHistory(
    QueryRow r,
    Map<String, Device> devices,
    Map<String, String> automations,
    Map<String, String> places,
    List<String> kinds,
    String? house,
  ) {
    final id = r.read<String>('device_id');
    final Object? value;
    try {
      value = jsonDecode(r.read<String>('value_json'));
    } on FormatException {
      return null;
    }
    final at = DateTime.fromMillisecondsSinceEpoch(
      r.read<int>('at') * 1000,
      isUtc: true,
    );
    final by = r.readNullable<String>('changed_by');
    final e = HistoryEntry(at, r.read<String>('key'), value, by: by);
    final order = r.read<int>('id');
    final device = devices[id];
    if (device != null) {
      if (house != null && !_core.houses.thingIn(id, house)) return null;
      if (device.driverId == placeDriverId) return null;
      if (device.driverId == personDriverId) {
        if (!kinds.contains('person')) return null;
        final words = personWords(e, places);
        if (words == null) return null;
        return _Entry(at, 'person', order, {
          'title': device.name,
          'text': words,
          'person': id,
        });
      }
      if (!kinds.contains('device')) return null;
      final words = historyWords(
        e,
        _core.registry[device.driverId],
        automations,
      );
      if (words == null) return null;
      return _Entry(at, 'device', order, {
        'title': device.name,
        'text': words,
        'device': id,
        'key': e.key,
        'value': e.value,
        'by': ?by,
      });
    }
    final builtIn = houseThingOf(id, const [houseModeThing, securityThing]);
    if (builtIn == null) return null;
    final (thing, of) = builtIn;
    if (house != null && of != house) return null;
    final houseName = _core.houses.byId(of)?.name;
    if (thing == houseModeThing) {
      if (!kinds.contains('mode') || e.key != 'mode' || value == null) {
        return null;
      }
      final mode = value is String ? houseNameOf(value) : '$value';
      return _Entry(at, 'mode', order, {
        'title': 'House mode',
        'text':
            'Changed to ${mode.isEmpty ? value : mode}'
            '${byWords(by == 'presence' ? null : by, automations)}'
            '${by == 'presence' ? ' as people came and went' : ''}',
        'house': of,
        'houseName': ?houseName,
      });
    }
    if (!kinds.contains('security') || e.key != 'state') return null;
    final words = securityWords(value);
    if (words == null) return null;
    return _Entry(at, 'security', order, {
      'title': 'Security',
      'text': '$words${byWords(by, automations)}',
      'state': value,
      'house': of,
      'houseName': ?houseName,
    });
  }

  _Entry? _ofRun(QueryRow r, Map<String, String> names, String? house) {
    final flow = r.read<String>('flow_id');
    if (house != null &&
        (_core.houses.flowHouses[flow] ?? _core.houses.defaultId) != house) {
      return null;
    }
    Map<String, Object?> trace;
    try {
      trace = Map<String, Object?>.from(
        jsonDecode(r.read<String>('trace_json')) as Map,
      );
    } on Object {
      trace = const {};
    }
    if (trace['dryRun'] == true) return null;
    final outcome = r.read<String>('outcome');
    final reason = trace['reason'] is String ? trace['reason'] as String : null;
    return _Entry(
      DateTime.fromMillisecondsSinceEpoch(
        r.read<int>('started_at') * 1000,
        isUtc: true,
      ),
      'automation',
      r.read<int>('id'),
      {
        'title': names[flow] ?? houseNameOf(flow),
        'text': runWords(outcome, reason: reason),
        'automation': flow,
        'run': ?trace['run'],
        'outcome': outcome,
        if (outcome == 'failed') 'reason': ?reason,
      },
    );
  }
}

class _Entry {
  _Entry(this.at, this.kind, this.order, this.fields);

  final DateTime at;
  final String kind;
  final int order;
  final Map<String, Object?> fields;

  Map<String, Object?> get json => {
    'at': at.toIso8601String(),
    'kind': kind,
    ...fields,
  };

  /// Newest first, and the same order on every read within one second, so
  /// a page's `skip` counts the same entries.
  static int newestFirst(_Entry a, _Entry b) {
    final t = b.at.compareTo(a.at);
    if (t != 0) return t;
    final k = a.kind.compareTo(b.kind);
    return k != 0 ? k : b.order.compareTo(a.order);
  }
}

/// One line of Home's Activity: a thing's newest entry of the day, and how
/// many it had.
class _Line {
  _Line(this.newest);

  final Map<String, Object?> newest;
  var count = 0;

  Map<String, Object?> get json {
    final latest = '${newest['text']}';
    final runs = newest['kind'] == 'automation';
    return {
      ...newest,
      'latest': latest,
      'count': count,
      'text': count == 1
          ? latest
          : '$latest, $count ${runs ? 'runs' : 'changes'} today',
    };
  }
}
