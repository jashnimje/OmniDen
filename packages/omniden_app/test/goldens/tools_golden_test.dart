import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/diagram_calls.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/ui/automations/diagram/run_view.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_core.dart' show SimSource;
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/simulator_page.dart';
import 'package:omniden_app/ui/tools/terminal_screen.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:omniden_app/ui/tv/tv_controller.dart';
import 'package:omniden_app/ui/tv/tv_mirror.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_list_page.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';

import '../diagram_fixtures.dart';
import '../fake_engine.dart';
import '../mirror/tv_mirror_test.dart' show FakeDecoder;
import 'golden_harness.dart';

/// Batch 4 of docs/design/ui-system-design.md: the full-screen tools on
/// `ToolPage`, each with its canvas edge to edge and one bar at the
/// bottom, in both themes on a phone and the workbench and the simulator
/// at the two wider windows; the workbench's list of circuits, its New
/// circuit and program sheets.

/// A real engine in a home of its own, for the workbench's circuits.
class _Bench {
  late Directory home;
  late OmniEngine engine;
  late EngineClient client;

  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    home = await Directory.systemTemp.createTemp('omni_golden_bench');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
    client = InProcessEngineClient(engine);
  });

  Future<Map<String, Object?>> call(
    WidgetTester tester,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    late Map<String, Object?> r;
    await tester.runAsync(() async => r = await client.call(command, args));
    return r;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
  }
}

/// Lets the engine answer and the screen catch up.
Future<void> _settle(WidgetTester tester, {int rounds = 30}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// A button lighting an LED through a resistor, with a lesson's program.
Future<String> _circuit(WidgetTester tester, _Bench b) async {
  final r = await b.call(tester, 'sim.new', {
    'name': 'Button and LED',
    'board': 'uno',
  });
  final id = '${(r['circuit'] as Map)['id']}';
  for (final (kind, part, hole) in [
    ('resistor', 'r1', 'e10'),
    ('led', 'led1', 'a14'),
    ('button', 'btn1', 'e20'),
  ]) {
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': kind,
      'part': part,
      'hole': hole,
    });
  }
  await b.call(tester, 'sim.wire', {'id': id, 'from': 'board.D9', 'to': 'a10'});
  await b.call(tester, 'sim.wire', {
    'id': id,
    'from': 'b15',
    'to': 'board.GND',
  });
  await b.call(tester, 'sim.program', {'id': id, 'lesson': 'uno-02'});
  return id;
}

Future<Future<void> Function()?> _workbench(
  WidgetTester tester,
  Size size,
  Brightness b, {
  String? select,
  bool program = false,
}) async {
  final bench = _Bench();
  await bench.open(tester);
  final id = await _circuit(tester, bench);
  await pumpGoldenScreen(
    tester,
    bench.client,
    WorkbenchPage(id: id),
    size: size,
    brightness: b,
    overrides: [workbenchSimHostProvider.overrideWithValue(LocalSimHost.new)],
    settle: false,
  );
  await _settle(tester);
  if (select != null) {
    final canvas =
        tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState;
    canvas.widget.controller.select(select);
    await _settle(tester, rounds: 5);
  }
  if (program) {
    await tester.tap(find.byKey(const ValueKey('workbench-more')));
    await _settle(tester, rounds: 10);
    await tester.tap(find.byKey(const ValueKey('workbench-more-program')));
    await _settle(tester, rounds: 20);
  }
  return () => bench.close(tester);
}

/// The saved circuits, and New circuit's sheet over them.
Future<Future<void> Function()?> _list(
  WidgetTester tester,
  Size size,
  Brightness b,
) async {
  final bench = _Bench();
  await bench.open(tester);
  await _circuit(tester, bench);
  await bench.call(tester, 'sim.new', {'name': 'Night light', 'board': 'nano'});
  await pumpGoldenScreen(
    tester,
    bench.client,
    const WorkbenchListPage(),
    size: size,
    brightness: b,
    overrides: [workbenchSimHostProvider.overrideWithValue(LocalSimHost.new)],
    settle: false,
  );
  await _settle(tester);
  return () => bench.close(tester);
}

SimSource _sample(String id) => SimSource(
  circuit: File('assets/samples/$id/circuit.yaml').readAsStringSync(),
  hex: File('assets/samples/$id/uno.hex').readAsStringSync(),
);

Future<Future<void> Function()?> _simulator(
  WidgetTester tester,
  Size size,
  Brightness b,
) async {
  final c = SimController(_sample('button_debounce'), host: LocalSimHost.new);
  await pumpGoldenScreen(
    tester,
    FakeEngine(),
    SimulatorPage(controller: c, title: 'Read a button'),
    size: size,
    brightness: b,
  );
  return () async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump();
  };
}

/// A serial port that has said two lines.
class _Port extends TerminalSource {
  final _incoming = StreamController<List<int>>.broadcast();

  @override
  Stream<List<int>> get incoming => _incoming.stream;

  @override
  Stream<String> get ended => const Stream.empty();

  @override
  bool get hasBaud => true;

  @override
  bool get canReset => true;

  @override
  Future<String?> open(int baud) async {
    scheduleMicrotask(
      () => _incoming.add('Ready\ntemp: 21.5 humidity: 40\n'.codeUnits),
    );
    return null;
  }

  @override
  Future<String?> send(List<int> bytes) async => null;

  @override
  Future<String?> setBaud(int baud) async => null;

  @override
  Future<String?> reset() async => null;

  @override
  Future<void> close() => _incoming.close();
}

Future<Future<void> Function()?> _terminal(
  WidgetTester tester,
  Size size,
  Brightness b,
) async {
  await pumpGoldenScreen(
    tester,
    FakeEngine(),
    TerminalScreen(title: 'Desk board', source: _Port()),
    size: size,
    brightness: b,
    overrides: [
      terminalPrefsStoreProvider.overrideWithValue(
        MemoryTerminalPrefsStore(
          const TerminalPrefs(
            timestamps: false,
            saved: [
              (label: 'help', text: 'help'),
              (label: 'status', text: 'status'),
            ],
          ),
        ),
      ),
    ],
  );
  return null;
}

Future<Future<void> Function()?> _runDiagram(
  WidgetTester tester,
  Size size,
  Brightness b,
) async {
  await pumpGoldenScreen(
    tester,
    FakeEngine(),
    DiagramRunPage(
      diagram: Diagram.fromJson(everyPartRun()),
      title: 'Every part',
    ),
    size: size,
    brightness: b,
  );
  return null;
}

Future<Future<void> Function()?> _mirror(
  WidgetTester tester,
  Size size,
  Brightness b,
) async {
  var frames = 0;
  final engine = FakeEngine();
  engine.answerers['tv.mirror.start'] = (args) => {
    'ok': true,
    'session': 'mirror-1',
    'id': args['id'],
    'codec': 'h264',
    'width': 1280,
    'height': 720,
    'socket': '/data/user/0/app/files/omniden/mirror/0123456789abcdef.sock',
    'token': 'ab' * 32,
  };
  engine.answerers['tv.mirror.status'] = (args) => {
    'ok': true,
    'session': args['session'],
    'frames': frames += 30,
    'seconds': frames / 30,
  };
  final tv = TvController(
    client: engine,
    id: 'lounge_tv',
    poll: const Duration(hours: 1),
  );
  await pumpGoldenScreen(
    tester,
    engine,
    TvMirrorPage(
      tv: tv,
      decoder: FakeDecoder(),
      serverFile: () async => '/tmp/scrcpy-server-v5.0.1',
    ),
    size: size,
    brightness: b,
  );
  return () async {
    await tester.pumpWidget(const SizedBox());
    tv.dispose();
  };
}

/// Draws a tool and returns what to close once its golden is taken, inside
/// the test, so no timer outlives the screen.
typedef _Case = Future<Future<void> Function()?> Function(
  WidgetTester tester,
  Size size,
  Brightness b,
);

final _cases = <String, (_Case, {bool wide})>{
  'tool-workbench': (_workbench, wide: true),
  'tool-workbench-selected': (
    (tester, size, b) => _workbench(tester, size, b, select: 'btn1'),
    wide: false,
  ),
  'tool-workbench-program': (
    (tester, size, b) => _workbench(tester, size, b, program: true),
    wide: false,
  ),
  'list-workbench': (_list, wide: true),
  'tool-simulator': (_simulator, wide: true),
  'tool-terminal': (_terminal, wide: false),
  'tool-run-diagram': (_runDiagram, wide: false),
  'tool-tv-mirror': (_mirror, wide: false),
};

void main() {
  setUpGoldens();

  for (final MapEntry(key: name, value: (run, wide: wide)) in _cases.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (tester) async {
        final close = await run(tester, phone, b);
        await expectGolden('${b.name}/$name');
        await close?.call();
      });
    }
    if (wide) {
      for (final (label, size) in [('900', medium), ('1280', large)]) {
        testWidgets('$name, dark, $label dp', (tester) async {
          final close = await run(tester, size, Brightness.dark);
          await expectGolden('wide/$name-$label');
          await close?.call();
        });
      }
    }
  }
}
