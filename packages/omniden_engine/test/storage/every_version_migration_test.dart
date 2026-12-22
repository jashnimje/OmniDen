import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/houses.dart' show houseMigration;
import 'package:omniden_engine/src/learn/lesson_progress.dart'
    show LessonProgressStore;
import 'package:omniden_engine/src/projects/my_parts.dart' show PartStore;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// A column as drift created it, and the schema version that added it.
typedef _Column = (int since, String ddl);

/// A table as drift created it at each version: its columns in declared
/// order, the version that added it, and what closes its CREATE.
class _Table {
  const _Table(this.name, this.since, this.columns, {this.tail = ''});

  final String name;
  final int since;
  final List<_Column> columns;
  final String tail;

  String createAt(int version) =>
      'CREATE TABLE "$name" (${[for (final (s, ddl) in columns)
        if (s <= version) ddl].join(', ')}$tail)';
}

const _bool = 'INTEGER NOT NULL DEFAULT';

/// Every table and index the engine has had, reconstructed from each
/// version of `database.dart`: no column was ever reordered or dropped, so
/// a version's table is today's with the later columns left out.
const _tables = [
  _Table('driver_manifests', 1, [
    (1, '"id" TEXT NOT NULL'),
    (1, '"manifest_json" TEXT NOT NULL'),
    (1, '"updated_at" INTEGER NOT NULL'),
    (6, '"by_agent" $_bool 0 CHECK ("by_agent" IN (0, 1))'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('devices', 1, [
    (1, '"id" TEXT NOT NULL'),
    (1, '"name" TEXT NOT NULL'),
    (1, '"driver_id" TEXT NOT NULL'),
    (1, '"host" TEXT NOT NULL'),
    (1, '"port" INTEGER NULL'),
    (1, '"room" TEXT NULL'),
    (1, '"stable_id" TEXT NULL'),
    (1, '"settings_json" TEXT NOT NULL DEFAULT \'{}\''),
    (1, '"state_json" TEXT NOT NULL DEFAULT \'{}\''),
    (1, '"last_seen" INTEGER NULL'),
    (5, '"favourite" $_bool 0 CHECK ("favourite" IN (0, 1))'),
    (5, '"position" INTEGER NULL'),
    (7, '"house" TEXT NULL'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('flows', 2, [
    (2, '"id" TEXT NOT NULL'),
    (2, '"flow_json" TEXT NOT NULL'),
    (2, '"enabled" $_bool 1 CHECK ("enabled" IN (0, 1))'),
    (2, '"approved" $_bool 1 CHECK ("approved" IN (0, 1))'),
    (3, '"trusted" $_bool 0 CHECK ("trusted" IN (0, 1))'),
    (4, '"source" TEXT NOT NULL DEFAULT \'graph\''),
    (4, '"spec_json" TEXT NULL'),
    (2, '"updated_at" INTEGER NOT NULL'),
    (7, '"house" TEXT NULL'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('zones', 2, [
    (2, '"id" TEXT NOT NULL'),
    (2, '"zone_json" TEXT NOT NULL'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('global_variables', 2, [
    (2, '"name" TEXT NOT NULL'),
    (2, '"value_json" TEXT NOT NULL'),
    (2, '"updated_at" INTEGER NOT NULL'),
    (7, '"house" TEXT NULL'),
  ], tail: ', PRIMARY KEY ("name")'),
  _Table('execution_log', 2, [
    (2, '"id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT'),
    (2, '"run_id" TEXT NOT NULL'),
    (2, '"flow_id" TEXT NOT NULL'),
    (2, '"outcome" TEXT NOT NULL'),
    (2, '"started_at" INTEGER NOT NULL'),
    (2, '"trace_json" TEXT NOT NULL'),
  ]),
  _Table('board_describes', 3, [
    (3, '"device_id" TEXT NOT NULL'),
    (3, '"describe_json" TEXT NOT NULL'),
    (3, '"seen_at" INTEGER NOT NULL'),
  ], tail: ', PRIMARY KEY ("device_id")'),
  _Table('rooms', 5, [
    (5, '"id" TEXT NOT NULL'),
    (5, '"name" TEXT NOT NULL'),
    (5, '"position" INTEGER NOT NULL DEFAULT 0'),
    (7, '"house" TEXT NULL'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('device_history', 5, [
    (5, '"id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT'),
    (5, '"device_id" TEXT NOT NULL'),
    (5, '"key" TEXT NOT NULL'),
    (5, '"value_json" TEXT NOT NULL'),
    (5, '"at" INTEGER NOT NULL'),
    (5, '"changed_by" TEXT NULL'),
  ]),
  _Table('houses', 7, [
    (7, '"id" TEXT NOT NULL'),
    (7, '"name" TEXT NOT NULL'),
    (7, '"position" INTEGER NOT NULL DEFAULT 0'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('history_rollups', 8, [
    (8, '"device_id" TEXT NOT NULL'),
    (8, '"key" TEXT NOT NULL'),
    (8, '"span" TEXT NOT NULL'),
    (8, '"start" INTEGER NOT NULL'),
    (8, '"samples" INTEGER NOT NULL'),
    (8, '"numbers" INTEGER NOT NULL DEFAULT 0'),
    (8, '"min_value" REAL NULL'),
    (8, '"max_value" REAL NULL'),
    (8, '"sum_value" REAL NULL'),
    (8, '"last_json" TEXT NOT NULL'),
    (8, '"last_at" INTEGER NOT NULL'),
  ], tail: ', PRIMARY KEY ("device_id", "key", "span", "start")'),
  _Table('lesson_progress_records', 9, [
    (9, '"lesson_id" TEXT NOT NULL'),
    (9, '"progress_json" TEXT NOT NULL'),
    (9, '"updated_at" INTEGER NOT NULL'),
  ], tail: ', PRIMARY KEY ("lesson_id")'),
  _Table('sim_circuit_records', 10, [
    (10, '"id" TEXT NOT NULL'),
    (10, '"name" TEXT NOT NULL'),
    (10, '"board" TEXT NOT NULL'),
    (10, '"doc_json" TEXT NOT NULL'),
    (10, '"program_json" TEXT NULL'),
    (10, '"from_ref" TEXT NULL'),
    (10, '"history_at" INTEGER NOT NULL DEFAULT 0'),
    (10, '"created_at" INTEGER NOT NULL'),
    (10, '"updated_at" INTEGER NOT NULL'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('sim_edit_records', 10, [
    (10, '"circuit_id" TEXT NOT NULL'),
    (10, '"seq" INTEGER NOT NULL'),
    (10, '"edit_json" TEXT NOT NULL'),
  ], tail: ', PRIMARY KEY ("circuit_id", "seq")'),
  _Table('project_records', 11, [
    (11, '"id" TEXT NOT NULL'),
    (11, '"name" TEXT NOT NULL'),
    (11, '"circuit_id" TEXT NULL'),
    (11, '"doc_json" TEXT NOT NULL'),
    (11, '"trusted" $_bool 1 CHECK ("trusted" IN (0, 1))'),
    (11, '"created_at" INTEGER NOT NULL'),
    (11, '"updated_at" INTEGER NOT NULL'),
  ], tail: ', PRIMARY KEY ("id")'),
  _Table('project_code_records', 11, [
    (11, '"project_id" TEXT NOT NULL'),
    (11, '"program" TEXT NOT NULL DEFAULT \'main\''),
    (11, '"number" INTEGER NOT NULL'),
    (11, '"source" TEXT NOT NULL'),
    (11, '"label" TEXT NULL'),
    (11, '"note" TEXT NULL'),
    (11, '"reason" TEXT NOT NULL'),
    (11, '"created_at" INTEGER NOT NULL'),
  ], tail: ', PRIMARY KEY ("project_id", "program", "number")'),
  _Table('part_stock_records', 11, [
    (11, '"kind" TEXT NOT NULL'),
    (11, '"name" TEXT NULL'),
    (11, '"count" INTEGER NOT NULL DEFAULT 0'),
    (11, '"price" REAL NULL'),
    (11, '"supplier" TEXT NULL'),
    (11, '"supplier_part" TEXT NULL'),
    (11, '"note" TEXT NULL'),
    (11, '"updated_at" INTEGER NOT NULL'),
  ], tail: ', PRIMARY KEY ("kind")'),
];

/// The schema version the engine is at today.
const _latest = 11;

const _indexes = [
  (5, 'CREATE INDEX device_history_device ON device_history (device_id, id)'),
  (
    8,
    'CREATE INDEX history_rollups_span_start ON history_rollups (span, start)',
  ),
];

/// The schema drift made at [version].
List<String> schemaAt(int version) => [
  for (final t in _tables)
    if (t.since <= version) t.createAt(version),
  for (final (since, ddl) in _indexes)
    if (since <= version) ddl,
];

/// 2026-11-08T00:00:00Z, in the seconds drift keeps a time as.
const _at = 1794096000;

/// Sample rows for a database at [version], in that version's columns.
void _fill(Database raw, int version) {
  raw.execute(
    'INSERT INTO driver_manifests (id, manifest_json, updated_at'
    '${version >= 6 ? ', by_agent' : ''}) VALUES (?, ?, ?'
    '${version >= 6 ? ', 1' : ''})',
    ['my_gadget', '{"id":"my_gadget"}', _at],
  );
  // Before version 5 a device kept its room by name.
  final room = version < 5 ? 'Study' : 'study';
  for (final (id, name, driver) in [
    ('desk_lamp', 'Desk lamp', 'philips_wiz_udp'),
    ('jade', 'Jade', 'person'),
  ]) {
    raw.execute(
      'INSERT INTO devices (id, name, driver_id, host, port, room, stable_id, '
      'settings_json, state_json, last_seen'
      '${version >= 5 ? ', favourite, position' : ''}'
      '${version >= 7 ? ', house' : ''}) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?'
      '${version >= 5 ? ', 1, 2' : ''}${version >= 7 ? ', ?' : ''})',
      [
        id,
        name,
        driver,
        '10.0.0.5',
        38899,
        driver == 'person' ? null : room,
        'a8bb50aabbcc',
        '{"note":"by the window"}',
        '{"state":true,"dimming":80}',
        _at,
        if (version >= 7) driver == 'person' ? null : 'home',
      ],
    );
  }
  if (version >= 2) {
    raw.execute(
      'INSERT INTO flows (id, flow_json, enabled, approved, updated_at'
      '${version >= 3 ? ', trusted' : ''}'
      '${version >= 4 ? ', source, spec_json' : ''}'
      '${version >= 7 ? ', house' : ''}) VALUES (?, ?, 0, 0, ?'
      '${version >= 3 ? ', 1' : ''}'
      '${version >= 4 ? ", 'rule', '{\"name\":\"Evening\"}'" : ''}'
      '${version >= 7 ? ", 'home'" : ''})',
      [
        'evening',
        version == 2
            ? '{"id":"evening","nodes":[],"_trusted":true}'
            : '{"id":"evening","nodes":[]}',
        _at,
      ],
    );
    raw.execute(
      "INSERT INTO zones (id, zone_json) VALUES ('desk', '{\"id\":\"desk\"}')",
    );
    raw.execute(
      'INSERT INTO global_variables (name, value_json, updated_at'
      '${version >= 7 ? ', house' : ''}) VALUES (?, ?, ?'
      '${version >= 7 ? ", 'home'" : ''})',
      ['Mood', '"calm"', _at],
    );
    raw.execute(
      'INSERT INTO execution_log (run_id, flow_id, outcome, started_at, '
      'trace_json) VALUES (?, ?, ?, ?, ?)',
      [
        'r1',
        'evening',
        'ok',
        _at,
        '{"run":"r1","flow":"evening","outcome":"ok",'
            '"startedAt":"2026-11-08T00:00:00.000Z"}',
      ],
    );
  }
  if (version >= 3) {
    raw.execute(
      'INSERT INTO board_describes (device_id, describe_json, seen_at) '
      'VALUES (?, ?, ?)',
      ['desk_lamp', '{"board":"esp32"}', _at],
    );
  }
  if (version >= 5) {
    raw.execute(
      'INSERT INTO rooms (id, name, position${version >= 7 ? ', house' : ''}) '
      "VALUES ('study', 'Study', 0${version >= 7 ? ", 'home'" : ''})",
    );
    for (var i = 0; i < 3; i++) {
      raw.execute(
        'INSERT INTO device_history (device_id, key, value_json, at, '
        'changed_by) VALUES (?, ?, ?, ?, ?)',
        ['desk_lamp', 'dimming', '${(i + 1) * 10}', _at + i * 60, 'user'],
      );
    }
  }
  if (version >= 7) {
    raw.execute(
      "INSERT INTO houses (id, name, position) VALUES ('home', 'Home', 0)",
    );
  }
  if (version >= 8) {
    // Rollups of the history above, as version 8 kept them.
    raw.execute(
      'INSERT INTO history_rollups (device_id, key, span, start, samples, '
      'numbers, min_value, max_value, sum_value, last_json, last_at) '
      "VALUES ('desk_lamp', 'dimming', 'hour', ?, 3, 3, 10, 30, 60, '30', ?)",
      [_at, _at + 120],
    );
  }
  if (version >= 9) {
    raw.execute(
      'INSERT INTO lesson_progress_records (lesson_id, progress_json, '
      "updated_at) VALUES ('blink', '{\"done\":true}', ?)",
      [_at],
    );
    // The parts the learner had, in the row versions 9 and 10 kept them in.
    raw.execute(
      'INSERT INTO lesson_progress_records (lesson_id, progress_json, '
      "updated_at) VALUES ('@kit', '{\"have\":[\"led\",\"button\"]}', ?)",
      [_at],
    );
  }
  if (version >= 10) {
    raw.execute(
      'INSERT INTO sim_circuit_records (id, name, board, doc_json, '
      "created_at, updated_at) VALUES ('c1', 'Porch', 'uno', '{}', ?, ?)",
      [_at, _at],
    );
  }
}

/// Each table's columns as SQLite sees them, without their position, since
/// a column a migration adds goes last. And each index with its columns.
Future<Map<String, Object?>> _shape(OmniDatabase db) async {
  final tables = [
    for (final r
        in await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' "
              "AND name NOT LIKE 'sqlite_%' ORDER BY name",
            )
            .get())
      r.read<String>('name'),
  ];
  final indexes = [
    for (final r
        in await db
            .customSelect(
              "SELECT name, tbl_name FROM sqlite_master WHERE type = 'index' "
              "AND name NOT LIKE 'sqlite_%' ORDER BY name",
            )
            .get())
      (r.read<String>('name'), r.read<String>('tbl_name')),
  ];
  return {
    for (final t in tables)
      t: {
        for (final c
            in await db
                .customSelect(
                  'SELECT * FROM pragma_table_info(?)',
                  variables: [Variable.withString(t)],
                )
                .get())
          c.read<String>('name'): (
            c.read<String>('type'),
            c.read<int>('notnull'),
            c.read<String?>('dflt_value'),
            c.read<int>('pk'),
          ),
      },
    for (final (name, table) in indexes)
      'index $name':
          '$table (${[
            for (final c in await db.customSelect('SELECT name FROM pragma_index_info(?) ORDER BY seqno', variables: [Variable.withString(name)]).get()) c.read<String>('name'),
          ].join(', ')})',
  };
}

void main() {
  late Map<String, Object?> today;

  setUpAll(() async {
    final fresh = OmniDatabase.memory();
    today = await _shape(fresh);
    await fresh.close();
  });

  test('the reconstructed latest schema is what drift creates today', () async {
    final fresh = OmniDatabase.memory();
    addTearDown(fresh.close);
    final made = [
      for (final r
          in await fresh
              .customSelect(
                "SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name "
                "NOT LIKE 'sqlite_%' ORDER BY name",
              )
              .get())
        r.read<String>('sql'),
    ];
    expect(made.toSet(), schemaAt(_latest).toSet());
    expect(made, hasLength(schemaAt(_latest).length));
    expect(fresh.schemaVersion, _latest);
  });

  for (var version = 1; version < _latest; version++) {
    test('a version $version database reaches version $_latest with its '
        'data and every table, column and index of a new one', () async {
      final dir = await Directory.systemTemp.createTemp('omni_migrate_all');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/omniden.sqlite');
      final raw = sqlite3.open(file.path);
      for (final ddl in schemaAt(version)) {
        raw.execute(ddl);
      }
      _fill(raw, version);
      raw.execute('PRAGMA user_version = $version');
      raw.close();

      final db = OmniDatabase.file(file);
      addTearDown(db.close);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.read<int>('user_version'), _latest);
      expect(await _shape(db), today);

      // The data, read through the stores as the engine reads it.
      expect(await DriftManifestStore(db).all(), ['{"id":"my_gadget"}']);
      expect(
        await DriftManifestStore(db).byAgent(),
        version >= 6 ? {'my_gadget'} : isEmpty,
      );
      final lamp = (await DriftDeviceStore(db).get('desk_lamp'))!;
      expect(
        (lamp.name, lamp.driverId, lamp.host, lamp.port, lamp.stableId),
        ('Desk lamp', 'philips_wiz_udp', '10.0.0.5', 38899, 'a8bb50aabbcc'),
      );
      expect(lamp.settings, {'note': 'by the window'});
      expect(lamp.state, {'state': true, 'dimming': 80});
      expect(lamp.lastSeen, DateTime.utc(2026, 11, 8));
      expect(lamp.room, 'study');
      expect((
        lamp.favourite,
        lamp.order,
      ), version >= 5 ? (true, 2) : (false, null));
      expect(
        [for (final r in await DriftRoomStore(db).all()) (r.id, r.name)],
        [('study', 'Study')],
      );

      if (version >= 2) {
        final flow = (await DriftFlowStore(db).get('evening'))!;
        expect(flow.json, {'id': 'evening', 'nodes': <Object?>[]});
        expect((flow.enabled, flow.approved), (false, false));
        expect(flow.trusted, isTrue);
        expect(flow.source, version >= 4 ? FlowRecord.rule : FlowRecord.graph);
        expect(flow.spec, version >= 4 ? {'name': 'Evening'} : isNull);
        expect(await DriftZoneStore(db).all(), [
          {'id': 'desk'},
        ]);
        expect(await DriftGlobalStore(db).all(), {'Mood': 'calm'});
        expect((await ExecutionLogStore(db).recent()).single['run'], 'r1');
      }
      if (version >= 3) {
        expect((await DriftBoardDescribeStore(db).get('desk_lamp'))!.describe, {
          'board': 'esp32',
        });
      }
      final history = await DriftHistoryStore(db).recent('desk_lamp');
      expect([
        for (final e in history) (e.value, e.by),
      ], version >= 5 ? [(30, 'user'), (20, 'user'), (10, 'user')] : isEmpty);
      // The hourly bucket: kept from version 8, else made from the history.
      final hours = await db
          .customSelect(
            "SELECT samples, sum_value FROM history_rollups WHERE span = 'hour'",
          )
          .get();
      expect([
        for (final r in hours)
          (r.read<int>('samples'), r.read<double>('sum_value')),
      ], version >= 5 ? [(3, 60.0)] : isEmpty);
      final lessons = await db
          .customSelect('SELECT lesson_id FROM lesson_progress_records')
          .get();
      expect([
        for (final r in lessons) r.read<String>('lesson_id'),
      ], version >= 9 ? ['blink'] : isEmpty);
      // The lessons' kit is My parts now, one of each kind the learner had,
      // and the lessons still read it.
      final stock = await PartStore(db).all();
      expect([
        for (final s in stock) (s.kind, s.count),
      ], version >= 9 ? [('button', 1), ('led', 1)] : isEmpty);
      expect(
        await LessonProgressStore(db).kit(),
        version >= 9 ? ['button', 'led'] : isEmpty,
      );
      final circuits = await db
          .customSelect('SELECT id FROM sim_circuit_records')
          .get();
      expect([
        for (final r in circuits) r.read<String>('id'),
      ], version >= 10 ? ['c1'] : isEmpty);

      // The house migration the engine runs on open puts each record in
      // the first house, except the person every house shares, once.
      expect(await houseMigration(db), version < 7);
      expect(await houseMigration(db), isFalse);
      final houses = await db.customSelect('SELECT id FROM houses').get();
      expect([for (final r in houses) r.read<String>('id')], ['home']);
      Future<List<(String, String?)>> houseOf(String table, String key) async =>
          [
            for (final r
                in await db
                    .customSelect(
                      'SELECT $key AS k, house FROM $table ORDER BY $key',
                    )
                    .get())
              (r.read<String>('k'), r.read<String?>('house')),
          ];
      expect(await houseOf('devices', 'id'), [
        ('desk_lamp', 'home'),
        ('jade', null),
      ]);
      expect(await houseOf('rooms', 'id'), [('study', 'home')]);
      if (version >= 2) {
        expect(await houseOf('flows', 'id'), [('evening', 'home')]);
        expect(await houseOf('global_variables', 'name'), [('Mood', 'home')]);
      }
    });
  }

  test('a version 4 room name with spaces around it is the same room, and '
      'one of only spaces is no room', () async {
    final dir = await Directory.systemTemp.createTemp('omni_migrate_rooms');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/omniden.sqlite');
    final raw = sqlite3.open(file.path);
    for (final ddl in schemaAt(4)) {
      raw.execute(ddl);
    }
    for (final (id, room) in [
      ('lamp', 'Study'),
      ('desk', ' Study '),
      ('fan', '   '),
      ('tv', '\tLiving room'),
    ]) {
      raw.execute(
        'INSERT INTO devices (id, name, driver_id, host, room) '
        "VALUES (?, ?, 'philips_wiz_udp', '10.0.0.5', ?)",
        [id, id, room],
      );
    }
    raw.execute('PRAGMA user_version = 4');
    raw.close();

    final db = OmniDatabase.file(file);
    addTearDown(db.close);
    expect(
      [for (final r in await DriftRoomStore(db).all()) (r.id, r.name)],
      [('living_room', 'Living room'), ('study', 'Study')],
    );
    expect(
      {for (final d in await DriftDeviceStore(db).all()) d.id: d.room},
      {'desk': 'study', 'fan': null, 'lamp': 'study', 'tv': 'living_room'},
    );
  });
}
