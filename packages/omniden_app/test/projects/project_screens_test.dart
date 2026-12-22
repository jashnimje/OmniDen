import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/automations/rule_editor.dart';
import 'package:omniden_app/ui/projects/code_page.dart';
import 'package:omniden_app/ui/projects/log_page.dart';
import 'package:omniden_app/ui/projects/my_parts_page.dart';
import 'package:omniden_app/ui/projects/new_project_page.dart';
import 'package:omniden_app/ui/projects/photo_convert.dart';
import 'package:omniden_app/ui/projects/plan_page.dart';
import 'package:omniden_app/ui/projects/project_actions.dart';
import 'package:omniden_app/ui/projects/project_home_page.dart';
import 'package:omniden_app/ui/projects/project_page.dart';
import 'package:omniden_app/ui/projects/project_parts_page.dart';
import 'package:omniden_app/ui/projects/projects_section.dart';
import 'package:omniden_app/ui/projects/tasks_page.dart';
import 'package:omniden_app/ui/projects/tests_page.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_engine/omniden_engine.dart';

import 'heic_sample.dart';
import '../flows/C_harness.dart'
    show byKey, phoneFakes, FlowRadio, reach, settle, tapKey, until;

/// A one-pixel PNG.
const _png = [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, //
  84, 120, 218, 99, 252, 207, 192, 80, 15, 0, 4, 133, 1, 128, 132, 169, //
  140, 33, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130, //
];

/// A board on a USB port that prints the blink lesson's lines.
class _Board implements SerialLink {
  _Board() {
    Timer(const Duration(milliseconds: 20), () {
      for (final l in ['Hello from the Uno.', 'Blink 1', 'Blink 2']) {
        if (!_out.isClosed) _out.add(utf8.encode('$l\r\n'));
      }
    });
  }

  final _out = StreamController<List<int>>();

  @override
  Stream<List<int>> get input => _out.stream;

  @override
  Future<void> write(List<int> bytes) async {}

  @override
  Future<void> setLines({bool? dtr, bool? rts}) async {}

  @override
  Future<void> setBaud(int baud) async {}

  @override
  Future<void> close() async {
    if (!_out.isClosed) await _out.close();
  }
}

class _Links implements SerialLinks {
  @override
  Future<List<String>> ports() async => ['usb:2341:0043'];

  @override
  Future<SerialLink> open(String path, int baud) async => _Board();
}

/// The engine, with every command the screens send kept.
class _Recorder implements EngineClient {
  _Recorder(this.inner);

  final EngineClient inner;
  final sent = <(String, Map<String, Object?>)>[];

  /// Commands whose replies wait until the completer finishes, so a test
  /// can close a page while the engine is still answering.
  final held = <String, Completer<void>>{};

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    sent.add((command, args));
    final reply = inner.call(command, args);
    await held[command]?.future;
    return reply;
  }

  @override
  Stream<Map<String, Object?>> get events => inner.events;

  /// The arguments of the last [command] sent, or null.
  Map<String, Object?>? last(String command) {
    for (final c in sent.reversed) {
      if (c.$1 == command) return c.$2;
    }
    return null;
  }
}

/// A real engine in a home of its own, with a page on it.
class _Bench {
  late Directory home;
  late OmniEngine engine;
  late _Recorder client;
  final shared = <(List<int>, String)>[];

  /// What the photo picker gives, and the HEIC converter, when a test
  /// sets them.
  List<int> photo = _png;
  String photoName = 'p.png';
  PhotoConverter? converter;
  ({List<int> bytes, String name})? file;

  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    home = await Directory.systemTemp.createTemp('omni_project_screens');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      serialLinks: _Links(),
    );
    client = _Recorder(InProcessEngineClient(engine));
  });

  Future<Map<String, Object?>> call(
    WidgetTester tester,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    late Map<String, Object?> r;
    await tester.runAsync(() async => r = await engine.handle(command, args));
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  List<Override> get overrides => [
    if (converter case final c?) photoConverterProvider.overrideWithValue(c),
    engineConnectionProvider.overrideWithValue(client),
    ...phoneFakes(FlowRadio()),
    projectPhotoPickerProvider.overrideWithValue(
      () async => (bytes: photo, name: photoName),
    ),
    projectFilePickerProvider.overrideWithValue(() async => file),
    projectShareProvider.overrideWithValue((bytes, name, mime) async {
      shared.add((bytes, name));
    }),
  ];

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(412, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: omniTheme(brightness: Brightness.dark),
          scaffoldMessengerKey: messengerKey,
          home: _Root(page: page),
        ),
      ),
    );
    await settle(tester, rounds: 20);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 3);
    await tester.runAsync(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
  }

  /// The project as the engine has it now.
  Future<Map<String, Object?>> project(
    WidgetTester tester, [
    String id = 'p1',
  ]) async =>
      ((await call(tester, 'project.show', {'id': id}))['project'] as Map)
          .cast<String, Object?>();
}

/// The phone's decoder, stood in for: it turns any HEIC into a JPEG that
/// still carries where it was taken, as a camera's EXIF does, so the test
/// can see the engine take it out.
class _JpegWithLocation implements PhotoConverter {
  @override
  Future<Uint8List> toJpeg(Uint8List heif) async {
    expect(isHeifPhoto(heif), isTrue);
    final p = img.Image(width: 64, height: 48);
    p.exif.gpsIfd.setGpsLocation(latitude: 12.97, longitude: 77.59);
    return img.encodeJpg(p);
  }
}

/// A device with no HEIC decoder.
class _CannotConvert implements PhotoConverter {
  const _CannotConvert();

  @override
  Future<Uint8List> toJpeg(Uint8List heif) async =>
      throw const PhotoConvertException(cannotReadHeic);
}

class _Root extends StatefulWidget {
  const _Root({required this.page});

  final Widget page;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => widget.page));
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: Text('root', key: ValueKey('root'))),
  );
}

/// [until] with room for a busy machine: other suites may share the cores.
Future<void> _until(WidgetTester tester, Finder f, {int rounds = 600}) =>
    until(tester, f, rounds: rounds < 600 ? 600 : rounds);

/// Pumps until [f] finds nothing, for a removal the engine answers later.
Future<void> _untilGone(WidgetTester tester, Finder f) async {
  for (var i = 0; i < 600 && f.evaluate().isNotEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(f, findsNothing);
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await reach(tester, byKey(key));
  await tester.enterText(byKey(key), text);
  await settle(tester, rounds: 2);
}

Future<void> _prompt(WidgetTester tester, String text) async {
  await _until(tester, byKey('prompt-field'));
  await tester.enterText(byKey('prompt-field'), text);
  await settle(tester, rounds: 2);
  await tapKey(tester, 'prompt-save', rounds: 20);
}

Future<void> _confirm(WidgetTester tester) =>
    tapKey(tester, 'confirm', rounds: 20);

/// Back to the root, then New project again.
Future<void> _newAgain(WidgetTester tester) async {
  await settle(tester, rounds: 20);
  final nav = Navigator.of(
    tester.element(find.byKey(const ValueKey('root'), skipOffstage: false)),
  );
  nav.popUntil((r) => r.isFirst);
  await settle(tester, rounds: 20);
  unawaited(
    nav.push(MaterialPageRoute<void>(builder: (_) => const NewProjectPage())),
  );
  await settle(tester, rounds: 20);
}

void main() {
  late _Bench b;

  Future<void> start(
    WidgetTester tester,
    Widget Function() page, {
    Map<String, Object?> project = const {'lesson': 'uno-02'},
  }) async {
    b = _Bench();
    await b.open(tester);
    await b.call(tester, 'project.new', project);
    await b.pump(tester, page());
  }

  testWidgets('the project page: every row, the stages, the next step and '
      'the More menu', (tester) async {
    await start(tester, () => const ProjectPage(id: 'p1'));
    expect(find.text('Blink and fade your own LED on pin 9'), findsWidgets);
    expect(byKey('project-goal'), findsOneWidget);
    for (final row in [
      'plan',
      'parts',
      'code',
      'tests',
      'tasks',
      'log',
      'home',
    ]) {
      await tapKey(tester, 'project-row-$row', rounds: 20);
      expect(byKey('project-goal'), findsNothing, reason: row);
      await tester.pageBack();
      await settle(tester, rounds: 20);
    }
    for (final stage in ['plan', 'code', 'simulate', 'board', 'done']) {
      await tapKey(tester, 'project-stage-$stage', rounds: 20);
      expect(byKey('project-goal'), findsNothing, reason: stage);
      await tester.pageBack();
      await settle(tester, rounds: 20);
    }
    // The next step goes to the plan, its first task.
    await tapKey(tester, 'project-next-go', rounds: 20);
    expect(find.byType(PlanPage), findsOneWidget);
    await tester.pageBack();
    await settle(tester, rounds: 20);

    await tapKey(tester, 'project-more');
    await tapKey(tester, 'project-more-rename');
    await _prompt(tester, 'LED by the door');
    expect((await b.project(tester))['name'], 'LED by the door');
    // The first share asks for the licence. Backing out shares nothing.
    await tapKey(tester, 'project-more');
    await tapKey(tester, 'project-more-export', rounds: 20);
    expect(find.text('Share it under a licence?'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester, rounds: 20);
    expect(b.shared, isEmpty);
    await tapKey(tester, 'project-more');
    await tapKey(tester, 'project-more-export', rounds: 20);
    await tapKey(tester, 'share-licence-open_hardware', rounds: 30);
    expect(b.shared.single.$2, 'led_by_the_door.zip');
    expect((await b.project(tester))['licence'], 'open_hardware');
    // Asked once: the next share goes straight out.
    await tapKey(tester, 'project-more');
    await tapKey(tester, 'project-more-export', rounds: 30);
    expect(find.text('Share it under a licence?'), findsNothing);
    expect(b.shared, hasLength(2));
    await tapKey(tester, 'project-more');
    await tapKey(tester, 'project-more-delete');
    await _confirm(tester);
    expect(byKey('root'), findsOneWidget);
    final list = await b.call(tester, 'project.list');
    expect(list['projects'], isEmpty);
    await b.close(tester);
  });

  testWidgets('an untrusted project trusts from its banner', (tester) async {
    b = _Bench();
    await b.open(tester);
    await b.call(tester, 'project.new', {'lesson': 'uno-02'});
    final zip = await b.call(tester, 'project.export', {'id': 'p1'});
    await b.call(tester, 'project.import', {'data': zip['data']});
    await b.pump(tester, const ProjectPage(id: 'p2'));
    expect(byKey('project-untrusted'), findsOneWidget);
    await tester.tap(find.text('Trust it'));
    await settle(tester, rounds: 20);
    await _untilGone(tester, byKey('project-untrusted'));
    expect((await b.project(tester, 'p2'))['trusted'], isTrue);
    await b.close(tester);
  });

  testWidgets('the plan: goal, licence, and a requirement of every check '
      'kind added, changed and removed', (tester) async {
    await start(tester, () => const PlanPage(id: 'p1'));
    await tapKey(tester, 'plan-goal');
    await _prompt(tester, 'Blink by the door');
    expect((await b.project(tester))['goal'], 'Blink by the door');
    await tapKey(tester, 'plan-licence');
    await tapKey(tester, 'licence-share_alike', rounds: 20);
    expect((await b.project(tester))['licence'], 'share_alike');
    await tapKey(tester, 'plan-licence');
    await tapKey(tester, 'licence-none', rounds: 20);
    expect((await b.project(tester))['licence'], isNull);

    // One of each kind, through the sheet's fields.
    final kinds = <String, Future<void> Function()>{
      'serial': () => _type(tester, 'req-first', 'ready\nset'),
      'plot': () async {
        await _type(tester, 'req-first', 'volts');
        await _type(tester, 'req-min', '3');
        await _type(tester, 'req-max', '4');
      },
      'pin': () async {
        await _type(tester, 'req-first', 'D9');
        await _type(tester, 'req-second', '100');
        await tapKey(tester, 'req-level-low');
        await _type(tester, 'req-prompt', 'It is off');
      },
      'meter': () async {
        await _type(tester, 'req-first', 'board.5V, board.GND');
        await _type(tester, 'req-min', '4.5');
        await _type(tester, 'req-max', '5.5');
        await _type(tester, 'req-prompt', 'Measure the supply');
      },
      'web': () async {
        await _type(tester, 'req-first', '/');
        await _type(tester, 'req-second', 'ok');
      },
      'mqtt': () => _type(tester, 'req-first', 'home/light'),
      'display': () async {
        await _type(tester, 'req-first', 'lcd1');
        await _type(tester, 'req-second', 'Hello');
      },
      'manual': () => _type(tester, 'req-prompt', 'It looks tidy'),
      'none': () async {},
    };
    for (final MapEntry(key: kind, value: fill) in kinds.entries) {
      await tapKey(tester, 'plan-add');
      await _type(tester, 'req-text', 'The $kind one');
      await tapKey(tester, 'req-kind');
      await tapKey(tester, 'check-kind-$kind');
      await fill();
      if (kind != 'none') await _type(tester, 'req-run', '2000');
      await tapKey(tester, 'req-save', rounds: 20);
      final reqs = ((await b.project(tester))['requirements'] as List)
          .cast<Map>();
      final made = reqs.last;
      expect(made['text'], 'The $kind one', reason: kind);
      expect((made['check'] as Map?)?['kind'], kind == 'none' ? null : kind);
    }
    final last =
        ((await b.project(tester))['requirements'] as List).last as Map;
    await tapKey(tester, 'plan-req-${last['id']}');
    await _type(tester, 'req-text', 'Changed');
    await tapKey(tester, 'req-save', rounds: 20);
    expect(
      ((await b.project(tester))['requirements'] as List).last['text'],
      'Changed',
    );
    await tapKey(tester, 'plan-req-${last['id']}');
    await tester.tap(find.text('Remove'));
    await settle(tester, rounds: 10);
    await _confirm(tester);
    expect(
      ((await b.project(tester))['requirements'] as List).map(
        (r) => (r as Map)['id'],
      ),
      isNot(contains(last['id'])),
    );
    await b.close(tester);
  });

  testWidgets('the plan with no requirements offers to add one', (
    tester,
  ) async {
    await start(
      tester,
      () => const PlanPage(id: 'p1'),
      project: const {'board': 'uno'},
    );
    await tapKey(tester, 'plan-add-empty');
    expect(byKey('req-text'), findsOneWidget);
    await b.close(tester);
  });

  testWidgets('tests: run in the simulator, and on the board by port, by '
      'reading and by what was seen', (tester) async {
    b = _Bench();
    await b.open(tester);
    await b.call(tester, 'project.new', {'lesson': 'uno-01'});
    await b.call(tester, 'project.require.add', {
      'id': 'p1',
      'text': 'Five volts',
      'check': {
        'kind': 'meter',
        'measure': 'volts',
        'between': ['board.5V', 'board.GND'],
        'min': 4.5,
        'max': 5.5,
        'prompt': 'Measure it',
      },
    });
    await b.call(tester, 'project.require.add', {
      'id': 'p1',
      'text': 'It looks right',
      'check': {'kind': 'manual', 'prompt': 'Look'},
    });
    await b.pump(tester, const TestsPage(id: 'p1'));
    await tapKey(tester, 'tests-run', rounds: 10);
    await _until(tester, byKey('tests-summary'), rounds: 400);
    expect(b.client.last('project.test'), containsPair('id', 'p1'));
    expect(b.client.last('project.test'), isNot(contains('port')));

    await tapKey(tester, 'test-r1');
    await tapKey(tester, 'check-sim', rounds: 10);
    await _until(tester, byKey('check-result'), rounds: 400);
    await _until(tester, byKey('check-port-0'));
    await tapKey(tester, 'check-port-0', rounds: 10);
    // A board check listens for the board's start and the check's run, in
    // real time.
    Map r1 = const {};
    for (var i = 0; i < 300 && r1['board'] == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      r1 = ((await b.project(tester))['requirements'] as List).first as Map;
    }
    expect((r1['board'] as Map)['passed'], isTrue);
    expect(b.client.last('project.test')!['port'], 'usb:2341:0043');
    await tester.tapAt(const Offset(10, 10));
    await settle(tester, rounds: 20);

    await tapKey(tester, 'test-r2');
    await _type(tester, 'check-reading', '5');
    await tapKey(tester, 'check-reading-go', rounds: 20);
    await _until(tester, find.text('Passed'));
    expect(b.client.last('project.test')!['reading'], 5);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester, rounds: 20);

    await tapKey(tester, 'test-r3');
    await tapKey(tester, 'check-seen', rounds: 20);
    await _until(tester, find.text('Passed'));
    await tapKey(tester, 'check-not-seen', rounds: 20);
    await _until(tester, find.textContaining('Failed'));
    expect(b.client.last('project.test')!['seen'], isFalse);
    await b.close(tester);
  });

  testWidgets('code: save a version, open one and put it on the bench', (
    tester,
  ) async {
    await start(tester, () => const CodePage(id: 'p1'));
    expect(byKey('code-version-1'), findsOneWidget);
    await tapKey(tester, 'code-save');
    await _prompt(tester, 'Faster blink');
    // The same code as version 1 saves nothing new.
    expect(byKey('code-version-2'), findsNothing);
    final circuit = (await b.project(tester))['circuit'];
    await b.call(tester, 'sim.program', {
      'id': circuit,
      'sketch': 'void setup() {}\nvoid loop() {}\n',
    });
    await tapKey(tester, 'code-save');
    await _prompt(tester, 'Empty');
    await _until(tester, byKey('code-version-2'));
    await tapKey(tester, 'code-version-1', rounds: 20);
    expect(byKey('code-source'), findsOneWidget);
    await tapKey(tester, 'code-use', rounds: 20);
    expect(b.client.last('project.code.use'), containsPair('version', 1));
    await b.close(tester);
  });

  testWidgets('a version saved while the page closes refreshes no gone page', (
    tester,
  ) async {
    await start(tester, () => const CodePage(id: 'p1'));
    final circuit = (await b.project(tester))['circuit'];
    await b.call(tester, 'sim.program', {
      'id': circuit,
      'sketch': 'void setup() {}\nvoid loop() {}\n',
    });
    final hold = b.client.held['project.code.save'] = Completer<void>();
    await tapKey(tester, 'code-save');
    await _prompt(tester, 'Empty');
    Navigator.of(tester.element(byKey('code-version-1'))).pop();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CodePage), findsNothing);
    hold.complete();
    await settle(tester, rounds: 10);
    expect(tester.takeException(), isNull);
    expect(b.client.last('project.code.save'), containsPair('label', 'Empty'));
    await b.close(tester);
  });

  testWidgets('code with no version offers to save one', (tester) async {
    await start(
      tester,
      () => const CodePage(id: 'p1'),
      project: const {'board': 'uno'},
    );
    await tapKey(tester, 'code-save-empty');
    expect(byKey('prompt-field'), findsOneWidget);
    await b.close(tester);
  });

  testWidgets('tasks: tick, add at a stage, change and remove', (tester) async {
    await start(tester, () => const TasksPage(id: 'p1'));
    await tapKey(tester, 'task-check-t1');
    expect(
      ((await b.project(tester))['tasks'] as List).first['done'],
      isNotNull,
    );
    await tapKey(tester, 'tasks-add');
    await _prompt(tester, 'Buy a box');
    await tapKey(tester, 'task-stage-final', rounds: 20);
    final tasks = ((await b.project(tester))['tasks'] as List).cast<Map>();
    expect(tasks.last['text'], 'Buy a box');
    expect(tasks.last['stage'], 'final');
    final t = tasks.last['id'];
    await tapKey(tester, 'task-more-$t');
    await tapKey(tester, 'task-rename');
    await _prompt(tester, 'Buy a case');
    expect(
      ((await b.project(tester))['tasks'] as List).last['text'],
      'Buy a case',
    );
    await tapKey(tester, 'task-more-$t');
    await tapKey(tester, 'task-remove');
    await _confirm(tester);
    expect(
      ((await b.project(tester))['tasks'] as List).map((x) => (x as Map)['id']),
      isNot(contains(t)),
    );
    await b.close(tester);
  });

  testWidgets('a HEIC photo from the picker reaches the engine as JPEG, and '
      'the engine takes its location out', (tester) async {
    b = _Bench()
      ..photo = heicSample
      ..photoName = 'IMG_0001.HEIC'
      ..converter = _JpegWithLocation();
    await b.open(tester);
    await b.call(tester, 'project.new', {'board': 'uno'});
    await b.pump(tester, const LogPage(id: 'p1'));
    await tapKey(tester, 'log-more-l1');
    await tapKey(tester, 'log-photo', rounds: 30);
    await _until(tester, byKey('log-thumb-ph1'));
    final sent = b.client.last('project.photo.add')!;
    final bytes = base64Decode('${sent['data']}');
    expect(isHeifPhoto(bytes), isFalse);
    final arrived = img.decodeJpg(bytes)!;
    expect(arrived.exif.gpsIfd.hasGPSLatitude, isTrue, reason: 'as converted');
    // The kept photo has no location.
    final kept = await b.call(tester, 'project.photo', {
      'id': 'p1',
      'photo': 'ph1',
    });
    final stored = img.decodeJpg(base64Decode('${kept['data']}'))!;
    expect(stored.exif.gpsIfd.hasGPSLatitude, isFalse);
    expect(stored.exif.isEmpty, isTrue);
    expect(kept['file'], 'ph1.jpg');
    await b.close(tester);
  });

  testWidgets('a HEIC photo this device cannot read says so, and nothing '
      'is sent', (tester) async {
    b = _Bench()
      ..photo = heicSample
      ..converter = const _CannotConvert();
    await b.open(tester);
    await b.call(tester, 'project.new', {'board': 'uno'});
    await b.pump(tester, const LogPage(id: 'p1'));
    await tapKey(tester, 'log-more-l1');
    await tapKey(tester, 'log-photo', rounds: 30);
    expect(find.textContaining('cannot read HEIC'), findsOneWidget);
    expect(b.client.last('project.photo.add'), isNull);
    await b.close(tester);
  });

  testWidgets('the build log: add, a photo, open it, change, remove', (
    tester,
  ) async {
    await start(tester, () => const LogPage(id: 'p1'));
    await tapKey(tester, 'log-add');
    await _prompt(tester, 'Soldered the header');
    await tapKey(tester, 'log-more-l2');
    await tapKey(tester, 'log-photo', rounds: 20);
    await _until(tester, byKey('log-thumb-ph1'));
    await tapKey(tester, 'log-thumb-ph1', rounds: 20);
    await _until(tester, byKey('photo-image'));
    await tapKey(tester, 'photo-remove');
    await _confirm(tester);
    await _untilGone(tester, byKey('log-thumb-ph1'));
    await tapKey(tester, 'log-more-l2');
    await tapKey(tester, 'log-edit');
    await _prompt(tester, 'Soldered both headers');
    expect(
      ((await b.project(tester))['log'] as List).last['text'],
      'Soldered both headers',
    );
    await tapKey(tester, 'log-more-l2');
    await tapKey(tester, 'log-remove');
    await _confirm(tester);
    await _untilGone(tester, byKey('log-l2'));
    await b.close(tester);
  });

  testWidgets('parts: add from the catalogue and of your own, edit, take off, '
      'share the order, mark bought and open My parts', (tester) async {
    await start(tester, () => const ProjectPartsPage(id: 'p1'));
    await tapKey(tester, 'parts-add');
    await tapKey(tester, 'part-kind-button', rounds: 20);
    await _until(tester, byKey('part-button'));
    await tapKey(tester, 'parts-add');
    await reach(tester, find.text('A part of my own'));
    await tester.tap(find.text('A part of my own'));
    await settle(tester, rounds: 10);
    await _prompt(tester, 'Battery clip');
    await _until(tester, byKey('part-item:battery_clip'));
    await tapKey(tester, 'part-button');
    await tester.tap(find.byTooltip('More How many it needs'));
    await settle(tester, rounds: 2);
    await _type(tester, 'part-price', '0.2');
    await _type(tester, 'part-supplier', 'Parts Co');
    await _type(tester, 'part-number', 'BTN-6');
    await _type(tester, 'part-note', 'Tactile');
    await tapKey(tester, 'part-save', rounds: 20);
    final set = b.client.last('project.part.set')!;
    expect(set['kind'], 'button');
    expect(set['price'], 0.2);
    expect(set['supplierPart'], 'BTN-6');
    await tapKey(tester, 'part-remove-item:battery_clip');
    await _confirm(tester);
    await _untilGone(tester, byKey('part-item:battery_clip'));
    await tapKey(tester, 'parts-share-order', rounds: 20);
    expect(b.shared.single.$2, 'order.csv');
    await tapKey(tester, 'parts-bought', rounds: 20);
    await _until(tester, byKey('parts-all-here'));
    await tapKey(tester, 'parts-mine', rounds: 20);
    expect(find.byType(MyPartsPage), findsOneWidget);
    await b.close(tester);
  });

  testWidgets('My parts: add, one more, one fewer, edit and take off', (
    tester,
  ) async {
    b = _Bench();
    await b.open(tester);
    await b.pump(tester, const MyPartsPage());
    expect(byKey('my-parts-none'), findsOneWidget);
    await tapKey(tester, 'my-parts-add-empty');
    await tapKey(tester, 'part-kind-led', rounds: 20);
    await tapKey(tester, 'part-save', rounds: 20);
    await _until(tester, byKey('my-part-led'));
    await tapKey(tester, 'my-part-more-led');
    await tapKey(tester, 'my-part-more-led');
    await tapKey(tester, 'my-part-less-led');
    var parts = await b.call(tester, 'parts.list');
    expect(((parts['parts'] as List).single as Map)['count'], 2);
    await tapKey(tester, 'my-parts-add');
    await tapKey(tester, 'part-kind-uno', rounds: 20);
    await tapKey(tester, 'part-save', rounds: 20);
    await _until(tester, byKey('my-part-uno'));
    await tapKey(tester, 'my-part-led');
    await _type(tester, 'part-supplier', 'Parts Co');
    await tapKey(tester, 'part-save', rounds: 20);
    parts = await b.call(tester, 'parts.list');
    final led = (parts['parts'] as List).cast<Map>().firstWhere(
      (p) => p['kind'] == 'led',
    );
    expect(led['supplier'], 'Parts Co');
    await tapKey(tester, 'my-part-led');
    await tester.tap(find.text('Take it off').first);
    await settle(tester, rounds: 10);
    await _confirm(tester);
    await _untilGone(tester, byKey('my-part-led'));
    await b.close(tester);
  });

  testWidgets('in your home: the plan, and Set up with no board to pick', (
    tester,
  ) async {
    await start(tester, () => const ProjectHomePage(id: 'p1'));
    expect(byKey('home-pin-led1'), findsOneWidget);
    await tapKey(tester, 'home-apply');
    expect(find.text('Which board is it'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester, rounds: 20);
    await tapKey(tester, 'home-link');
    expect(find.text('Which board is it'), findsOneWidget);
    await b.close(tester);
  });

  testWidgets('in your home: each behaviour requirement offered as an '
      'automation, with Make it and Not now', (tester) async {
    b = _Bench();
    await b.open(tester);
    await b.call(tester, 'driver.register', {
      'manifest': {
        'schemaVersion': 1,
        'id': 'test_light',
        'name': 'Test light',
        'category': 'light',
        'transport': {'type': 'virtual'},
        'capabilities': [
          {
            'id': 'power',
            'type': 'toggle',
            'label': 'Power',
            'command': {'set': 'power', 'value': '{{value}}'},
            'stateJsonPath': r'$.power',
          },
        ],
      },
    });
    await b.call(tester, 'device.add', {
      'id': 'lamp',
      'name': 'Lamp',
      'driver': 'test_light',
    });
    await b.call(tester, 'project.new', {'lesson': 'uno-06'});
    await b.call(tester, 'project.require.add', {
      'id': 'p1',
      'text': 'at 7 pm turn on Lamp',
    });
    await b.call(tester, 'project.home.link', {'id': 'p1', 'device': 'lamp'});
    final plan = await b.call(tester, 'project.home', {'id': 'p1'});
    final ids = [
      for (final s in plan['suggestions'] as List) '${(s as Map)['id']}',
    ];
    expect(ids, hasLength(2));
    await b.pump(tester, const ProjectHomePage(id: 'p1'));
    await _until(tester, byKey('home-suggestions'));
    expect(
      find.text('From A button turns the LED on: at 7 pm turn on Lamp'),
      findsOneWidget,
    );
    // Not now puts the second away, and the page reads it again.
    await tapKey(tester, 'home-suggestion-not-now-${ids[1]}', rounds: 20);
    expect(b.client.last('suggest.dismiss'), containsPair('id', ids[1]));
    for (
      var i = 0;
      i < 600 && byKey('home-suggestion-${ids[1]}').evaluate().isNotEmpty;
      i++
    ) {
      await settle(tester, rounds: 1);
    }
    expect(byKey('home-suggestion-${ids[0]}'), findsOneWidget);
    expect(byKey('home-suggestion-${ids[1]}'), findsNothing);
    // Make it opens the rule editor on the rule.
    await tapKey(tester, 'home-suggestion-make-${ids[0]}', rounds: 30);
    expect(find.byType(RuleEditorPage), findsOneWidget);
    await b.close(tester);
  });

  testWidgets('new project: blank on a board, from a lesson, a sample and a '
      'file', (tester) async {
    b = _Bench();
    await b.open(tester);
    await b.pump(tester, const NewProjectPage());
    await tapKey(tester, 'new-board');
    await tapKey(tester, 'new-board-esp32', rounds: 10);
    await _type(tester, 'new-name', 'Plant watering');
    await _type(tester, 'new-goal', 'Water the basil when it is dry');
    await tapKey(tester, 'new-project-start', rounds: 30);
    await _until(tester, find.byType(ProjectPage));
    var p = await b.project(tester);
    expect(p['name'], 'Plant watering');
    expect(p['boards'], ['esp32']);
    expect(p['goal'], 'Water the basil when it is dry');

    for (final (start, pick, item) in [
      ('lesson', 'new-lesson', 'new-lesson-uno-05'),
      ('sample', 'new-sample', 'new-sample-blink'),
    ]) {
      await _newAgain(tester);
      await tapKey(tester, 'new-from-$start');
      await tapKey(tester, pick);
      await tapKey(tester, item, rounds: 10);
      await tapKey(tester, 'new-project-start', rounds: 40);
      await _until(tester, find.byType(ProjectPage));
    }
    final list = await b.call(tester, 'project.list');
    expect(
      (list['projects'] as List).map((x) => (x as Map)['name']),
      containsAll([
        'Plant watering',
        'Control the LED from the serial monitor',
        'Blink an LED',
      ]),
    );

    // A circuit file.
    final made = await b.call(tester, 'sim.new', {'lesson': 'uno-02'});
    final text = await b.call(tester, 'sim.save', {
      'id': (made['circuit'] as Map)['id'],
    });
    b.file = (bytes: utf8.encode('${text['text']}'), name: 'led.json');
    await tester.pageBack();
    await settle(tester, rounds: 10);
    Navigator.of(tester.element(byKey('root')))
        .push(MaterialPageRoute<void>(builder: (_) => const NewProjectPage()));
    await settle(tester, rounds: 10);
    await tapKey(tester, 'new-from-file');
    await tapKey(tester, 'new-file');
    await tapKey(tester, 'new-project-start', rounds: 30);
    await _until(tester, find.byType(ProjectPage));
    expect(b.client.last('project.new')!['text'], contains('"board"'));
    await b.close(tester);
  });

  testWidgets('Make\'s section and the list of every project', (tester) async {
    b = _Bench();
    await b.open(tester);
    for (final n in ['One', 'Two', 'Three', 'Four', 'Five']) {
      await b.call(tester, 'project.new', {'board': 'uno', 'name': n});
    }
    await b.pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MakeProjectsSection())),
    );
    expect(byKey('project-continue-card'), findsOneWidget);
    expect(find.text('Five'), findsOneWidget);
    await tapKey(tester, 'project-continue', rounds: 20);
    expect(find.byType(ProjectPage), findsOneWidget);
    await tester.pageBack();
    await settle(tester, rounds: 10);
    await tapKey(tester, 'project-p4', rounds: 20);
    expect(find.text('Four'), findsWidgets);
    await tester.pageBack();
    await settle(tester, rounds: 10);
    await tapKey(tester, 'make-my-parts', rounds: 20);
    expect(find.byType(MyPartsPage), findsOneWidget);
    await tester.pageBack();
    await settle(tester, rounds: 10);
    await tapKey(tester, 'make-project-new', rounds: 20);
    expect(find.byType(NewProjectPage), findsOneWidget);
    await tester.pageBack();
    await settle(tester, rounds: 10);
    await tapKey(tester, 'make-projects-all', rounds: 20);
    expect(find.byType(ProjectsPage), findsOneWidget);
    await tapKey(tester, 'projects-new', rounds: 20);
    expect(find.byType(NewProjectPage), findsOneWidget);
    await tester.pageBack();
    await settle(tester, rounds: 10);
    await tapKey(tester, 'project-p1', rounds: 20);
    expect(find.text('One'), findsWidgets);
    await b.close(tester);
  });

  testWidgets('the list with no project offers New project', (tester) async {
    b = _Bench();
    await b.open(tester);
    await b.pump(tester, const ProjectsPage());
    await tapKey(tester, 'projects-new-empty', rounds: 20);
    expect(find.byType(NewProjectPage), findsOneWidget);
    await b.close(tester);
  });
}
