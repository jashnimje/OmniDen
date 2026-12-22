import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/projects/code_page.dart';
import 'package:omniden_app/ui/projects/log_page.dart';
import 'package:omniden_app/ui/projects/my_parts_page.dart';
import 'package:omniden_app/ui/projects/new_project_page.dart';
import 'package:omniden_app/ui/projects/plan_page.dart';
import 'package:omniden_app/ui/projects/project_home_page.dart';
import 'package:omniden_app/ui/projects/project_page.dart';
import 'package:omniden_app/ui/projects/project_parts_page.dart';
import 'package:omniden_app/ui/projects/projects_section.dart';
import 'package:omniden_app/ui/projects/tasks_page.dart';
import 'package:omniden_app/ui/projects/tests_page.dart';
import 'package:omniden_engine/omniden_engine.dart';

import '../fake_engine.dart';
import 'golden_harness.dart';

/// The project pages, in both themes on a phone and the project page wide,
/// drawn from replies a real engine gave for a project from the blink and
/// fade lesson with a requirement passing, a log entry with a photo, and a
/// few parts on hand. The times in them are fixed, so the images do not
/// change by the day.

/// A one-pixel PNG.
const _png = [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, //
  84, 120, 218, 99, 252, 207, 192, 80, 15, 0, 4, 133, 1, 128, 132, 169, //
  140, 33, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130, //
];

const _fixedTime = '2026-12-22T10:00:00.000Z';
const _timeKeys = {'at', 'updated', 'created', 'done'};

/// [v] with every time in it set to [_fixedTime].
Object? _fix(Object? v) => switch (v) {
  final Map m => {
    for (final MapEntry(:key, :value) in m.entries)
      '$key': _timeKeys.contains(key) && value is String
          ? _fixedTime
          : _fix(value),
  },
  final List l => [for (final e in l) _fix(e)],
  _ => v,
};

final _replies = <String, Map<String, Object?>>{};

Future<void> _record() async {
  final home = await Directory.systemTemp.createTemp('omni_golden_projects');
  final engine = await OmniEngine.open(
    home: home,
    secrets: InMemorySecretStore(),
  );
  Future<Map<String, Object?>> call(
    String c, [
    Map<String, Object?> a = const {},
  ]) async {
    final r = await engine.handle(c, a);
    expect(r['ok'], isTrue, reason: '$c: $r');
    return r;
  }

  await call('project.new', {
    'lesson': 'uno-02',
    'goal': 'Blink the LED by the door, then fade it in and out.',
  });
  await call('project.require.add', {
    'id': 'p1',
    'text': 'It runs on 5 V',
    'check': {
      'kind': 'meter',
      'measure': 'volts',
      'between': ['board.5V', 'board.GND'],
      'min': 4.5,
      'max': 5.5,
      'prompt': 'Measure 5V to GND',
    },
  });
  await call('project.require.add', {'id': 'p1', 'text': 'It fits the box'});
  await call('project.test', {'id': 'p1'});
  await call('project.task.set', {'id': 'p1', 'task': 't1', 'done': true});
  final entry = await call('project.log.add', {
    'id': 'p1',
    'text': 'Wired it on the bench.',
  });
  await call('project.photo.add', {
    'id': 'p1',
    'entry': entry['entry'],
    'data': base64Encode(_png),
    'caption': 'The bench',
  });
  await call('project.part.set', {
    'id': 'p1',
    'kind': 'button',
    'count': 2,
    'price': 0.2,
    'supplier': 'Parts Co',
    'supplierPart': 'BTN-6',
  });
  await call('parts.set', {'kind': 'led', 'count': 6, 'price': 0.05});
  await call('parts.set', {'kind': 'resistor', 'count': 20, 'price': 0.01});
  await call('project.new', {'board': 'esp32', 'name': 'Plant watering'});
  for (final (key, command, args) in [
    ('list', 'project.list', const <String, Object?>{}),
    ('show', 'project.show', {'id': 'p1'}),
    ('parts', 'project.parts', {'id': 'p1'}),
    ('order', 'project.order', {'id': 'p1'}),
    ('code', 'project.code', {'id': 'p1'}),
    ('home', 'project.home', {'id': 'p1'}),
    ('stock', 'parts.list', const <String, Object?>{}),
  ]) {
    _replies[key] = (_fix(await call(command, args))! as Map).cast();
  }
  await engine.close();
  await home.delete(recursive: true);
}

FakeEngine _engine() => FakeEngine()
  ..answers['project.list'] = _replies['list']!
  ..answers['project.show'] = _replies['show']!
  ..answers['project.parts'] = _replies['parts']!
  ..answers['project.order'] = _replies['order']!
  ..answers['project.code'] = _replies['code']!
  ..answers['project.home'] = _replies['home']!
  ..answers['parts.list'] = _replies['stock']!
  ..answers['project.photo'] = {'ok': true, 'data': base64Encode(_png)}
  ..answers['learn.list'] = {'ok': true, 'tracks': <Object?>[]};

final _cases = <String, (Widget, {bool wide})>{
  'project-page': (const ProjectPage(id: 'p1'), wide: true),
  'project-plan': (const PlanPage(id: 'p1'), wide: false),
  'project-parts': (const ProjectPartsPage(id: 'p1'), wide: false),
  'project-tests': (const TestsPage(id: 'p1'), wide: false),
  'project-code': (const CodePage(id: 'p1'), wide: false),
  'project-tasks': (const TasksPage(id: 'p1'), wide: false),
  'project-log': (const LogPage(id: 'p1'), wide: false),
  'project-home': (const ProjectHomePage(id: 'p1'), wide: false),
  'project-new': (const NewProjectPage(), wide: false),
  'projects-list': (const ProjectsPage(), wide: false),
  'my-parts': (const MyPartsPage(), wide: false),
};

void main() {
  setUpGoldens();
  setUpAll(_record);

  for (final MapEntry(key: name, value: (page, wide: wide)) in _cases.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (tester) async {
        await pumpGoldenScreen(tester, _engine(), page, brightness: b);
        await expectGolden('${b.name}/$name');
      });
    }
    if (wide) {
      testWidgets('$name, dark, 1280 dp', (tester) async {
        await pumpGoldenScreen(tester, _engine(), page, size: large);
        await expectGolden('wide/$name-1280');
      });
    }
  }
}
