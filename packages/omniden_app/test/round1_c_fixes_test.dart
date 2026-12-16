import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/ui/learn/code_view.dart';
import 'package:omniden_app/ui/learn/learn_data.dart';
import 'package:omniden_app/ui/learn/lesson_build.dart';
import 'package:omniden_app/ui/learn/lesson_page.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_core.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/simulator/simulator_page.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/service/ble.dart';
import 'package:omniden_app/tools/ble/adverts.dart';
import 'package:omniden_app/ui/tools/serial_ports_page.dart';
import 'package:omniden_app/ui/tools/terminal_screen.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/workbench/part_props.dart';
import 'package:omniden_app/ui/workbench/program_sheet.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart';

import 'fake_engine.dart';
import 'screen_harness.dart';

/// A port whose open waits on [opening], and that counts its closes.
class _SlowSource extends TerminalSource {
  _SlowSource({this.baudError});

  final opening = Completer<String?>();
  final String? baudError;
  final incomingOut = StreamController<List<int>>.broadcast();
  var closes = 0;
  var closedAfterOpen = false;
  var opened = false;

  @override
  Future<String?> open(int baud) async {
    final r = await opening.future;
    opened = true;
    return r;
  }

  @override
  Stream<List<int>> get incoming => incomingOut.stream;

  @override
  Stream<String> get ended => const Stream.empty();

  @override
  Future<String?> send(List<int> bytes) async => null;

  @override
  bool get hasBaud => true;

  @override
  bool get canReset => false;

  @override
  Future<String?> setBaud(int baud) async => baudError;

  @override
  Future<String?> reset() async => null;

  @override
  Future<void> close() async {
    closes++;
    if (opened) closedAfterOpen = true;
  }
}

Finder _key(String k) => find.byKey(ValueKey(k));

/// A radio that counts how often it was asked to get ready.
class _CountingRadio implements BleRadio {
  var prepared = 0;

  @override
  Future<BleReady> prepare() async {
    prepared++;
    return BleReady.ready;
  }

  @override
  Stream<BleAdvert> scan() => const Stream.empty();

  @override
  Future<BleUartLink> connectUart(String id) => throw StateError('none');
}

void main() {
  group('the terminal', () {
    const saved = TerminalPrefs(
      baud: 9600,
      saved: [(label: 'Ping', text: 'ping')],
    );

    testWidgets('shows the saved commands while the port opens, and a '
        'command saved then keeps the rest of the settings', (tester) async {
      final store = MemoryTerminalPrefsStore(saved);
      final source = _SlowSource();
      await pumpScreen(
        tester,
        FakeEngine(),
        TerminalScreen(title: 'Board', source: source),
        overrides: [terminalPrefsStoreProvider.overrideWithValue(store)],
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ping'), findsOneWidget);
      source.opening.complete(null);
      await tester.pumpAndSettle();
      expect(store.prefs.baud, 9600);
    });

    testWidgets('leaving while the port opens closes what the open made', (
      tester,
    ) async {
      final source = _SlowSource();
      await pumpScreen(
        tester,
        FakeEngine(),
        TerminalScreen(title: 'Board', source: source),
        overrides: [
          terminalPrefsStoreProvider.overrideWithValue(
            MemoryTerminalPrefsStore(saved),
          ),
        ],
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox());
      expect(source.closes, 1);
      source.opening.complete(null);
      await tester.pump();
      await tester.pump();
      expect(source.closedAfterOpen, isTrue);
    });

    testWidgets('a speed the port refused is not saved', (tester) async {
      final store = MemoryTerminalPrefsStore(const TerminalPrefs());
      final source = _SlowSource(baudError: 'The port refused that speed.');
      source.opening.complete(null);
      await pumpScreen(
        tester,
        FakeEngine(),
        TerminalScreen(title: 'Board', source: source),
        overrides: [terminalPrefsStoreProvider.overrideWithValue(store)],
      );
      await tester.tap(_key('term-settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(_key('term-baud-9600'));
      await tester.tap(_key('term-baud-9600'));
      await tester.pumpAndSettle();
      await tester.tap(_key('term-settings-done'));
      await tester.pumpAndSettle();
      expect(find.text('The port refused that speed.'), findsOneWidget);
      expect(store.prefs.baud, 115200);
    });
  });

  group('the Build sheet', () {
    late Map<String, Object?> lesson;
    late Map<String, Object?> pass;
    late Map<String, Object?> wiring;

    setUpAll(() async {
      final home = await Directory.systemTemp.createTemp('omni_build');
      final engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
      );
      lesson = await engine.handle('learn.show', {
        'id': 'uno-06',
        'program': true,
      });
      pass = await engine.handle('learn.verify', {'id': 'uno-06'});
      wiring = await engine.handle('learn.wiring', {'id': 'uno-06'});
      await engine.close();
      await home.delete(recursive: true);
    });

    testWidgets('the sketch note sits under its title at 200 % text', (
      tester,
    ) async {
      final engine = FakeEngine();
      engine.answers['learn.show'] = lesson;
      engine.answers['learn.wiring'] = wiring;
      engine.answers['board.ports'] = {'ok': true, 'ports': <String>[]};
      tester.view.physicalSize = const Size(1236, 2745);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            engineConnectionProvider.overrideWithValue(engine),
            learnSimHostProvider.overrideWithValue(LocalSimHost.new),
          ],
          child: MaterialApp(
            theme: omniTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const LessonPage(id: 'uno-06'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(
        _key('lesson-sketch-note'),
        300,
        maxScrolls: 300,
        scrollable: find.byType(Scrollable).first,
      );
      final title = tester.getRect(
        find
            .descendant(
              of: _key('lesson-sketch'),
              matching: find.text('The whole sketch'),
            )
            .first,
      );
      final note = tester.getRect(_key('lesson-sketch-note'));
      expect(note.top, greaterThanOrEqualTo(title.bottom));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('a pin check that passed on the board offers Omni Den back', (
      tester,
    ) async {
      expect(LessonView(lesson).checkKind, 'pin');
      final engine = FakeEngine();
      engine.answers['board.ports'] = {
        'ok': true,
        'ports': ['usb:2341:0043'],
      };
      engine.answers['learn.verify'] = pass;
      await pumpScreen(
        tester,
        engine,
        Scaffold(body: LessonBuildSheet(lesson: LessonView(lesson))),
      );
      await tester.tap(_key('lesson-flash-go'));
      await tester.pumpAndSettle();
      await tester.tap(_key('confirm'));
      await tester.pumpAndSettle();
      expect(find.text('I saw it'), findsOneWidget);
      await tester.tap(_key('lesson-board-check'));
      await tester.pumpAndSettle();
      expect(engine.callsOf('learn.verify').single.$2['seen'], isTrue);
      expect(find.text('Put Omni Den back'), findsOneWidget);
      expect(find.text('I saw it'), findsNothing);
      expect(find.text('Keep the lesson on it'), findsOneWidget);
    });
  });

  group('the simulator', () {
    String asset(String path) =>
        File('assets/samples/$path').readAsStringSync();

    testWidgets('closing the full screen over a block raises no error', (
      tester,
    ) async {
      final c = SimController(
        SimSource(
          circuit: asset('ldr_light/circuit.yaml'),
          hex: asset('ldr_light/uno.hex'),
        ),
        host: LocalSimHost.new,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: omniTheme(),
          home: Scaffold(
            body: SingleChildScrollView(child: SimulatorBlock(controller: c)),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(_key('sim-full-screen'));
      await tester.pumpAndSettle();
      await tester.tap(_key('sim-tool-meter'));
      await tester.pump();
      c.setProbe(const PartProbe('r1'));
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(c.probe, isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      // A press let go after the controller is gone is ignored.
      c.control('ldr', 'lux', 10);
      c.setProbe(const PartProbe('r1'));
      await tester.pump();
    });

    test('a speed with no time run says so, never NaN', () {
      final text = measureSpeed(
        SimSource(
          circuit: asset('blink/circuit.yaml'),
          sketch: 'void setup() { while (1) }\n',
        ),
        wall: const Duration(milliseconds: 50),
      );
      expect(text, isNot(contains('NaN')));
      expect(text, contains('no speed'));
    });
  });

  group('the workbench controller', () {
    late Directory home;
    late OmniEngine engine;

    Future<WorkbenchController> open(WidgetTester tester) async {
      late WorkbenchController c;
      await tester.runAsync(() async {
        home = await Directory.systemTemp.createTemp('omni_wb');
        engine = await OmniEngine.open(
          home: home,
          secrets: InMemorySecretStore(),
        );
        final r = await engine.handle('sim.new', {'board': 'uno'});
        final id = '${(r['circuit']! as Map)['id']}';
        await engine.handle('sim.place', {
          'id': id,
          'kind': 'led',
          'part': 'led1',
          'hole': 'e10',
        });
        c = WorkbenchController(
          client: InProcessEngineClient(engine),
          id: id,
          host: LocalSimHost.new,
        );
        await c.open();
      });
      return c;
    }

    Future<void> close(WidgetTester tester, WorkbenchController c) =>
        tester.runAsync(() async {
          c.dispose();
          await engine.close();
          await home.delete(recursive: true);
        });

    testWidgets('duplicate with nothing selected never pastes an older clip, '
        'and delete with nothing selected says it did nothing', (tester) async {
      final c = await open(tester);
      await tester.runAsync(() async {
        c.select('led1');
        expect(await c.copySelection(), isTrue);
        c.clearSelection();
        await c.duplicateSelection();
        expect(c.doc!.parts.map((p) => p.id), ['led1']);
        expect(await c.deleteSelection(), isFalse);
      });
      await close(tester, c);
    });

    testWidgets('a wire being drawn from a part an undo removed is dropped', (
      tester,
    ) async {
      final c = await open(tester);
      await tester.runAsync(() async {
        // Placed through the bench, so undo has it to take away.
        expect(await c.place('resistor', const GridPoint(20, 20)), isTrue);
        final r = c.selected.single;
        c.startWire(PinEnd(r, 'a'));
        expect(c.draft, isNotNull);
        await c.undo();
        expect(c.doc!.part(r), isNull);
        expect(c.draft, isNull);
      });
      await close(tester, c);
    });

    testWidgets('closing while it opens starts no simulator', (tester) async {
      late WorkbenchController c;
      await tester.runAsync(() async {
        home = await Directory.systemTemp.createTemp('omni_wb');
        engine = await OmniEngine.open(
          home: home,
          secrets: InMemorySecretStore(),
        );
        final r = await engine.handle('sim.new', {'board': 'uno'});
        c = WorkbenchController(
          client: InProcessEngineClient(engine),
          id: '${(r['circuit']! as Map)['id']}',
          host: LocalSimHost.new,
        );
        final opening = c.open();
        c.dispose();
        await opening;
        expect(c.sim, isNull);
        await engine.close();
        await home.delete(recursive: true);
      });
    });
  });

  testWidgets('the program sheet says when the lessons did not load', (
    tester,
  ) async {
    final engine = FakeEngine();
    engine.answers['learn.list'] = {
      'ok': false,
      'error': {'type': 'internal', 'message': 'broke'},
    };
    final c = WorkbenchController(client: engine, id: 'c1');
    await pumpScreen(
      tester,
      engine,
      Consumer(
        builder: (context, ref, _) => Scaffold(
          body: TextButton(
            key: const ValueKey('open'),
            onPressed: () => showProgramSheet(context, ref, c),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(_key('open'));
    await tester.pumpAndSettle();
    expect(_key('workbench-program-lessons-error'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading the lessons'), findsNothing);
  });

  testWidgets('a value typed without Enter is kept as the props sheet '
      'closes', (tester) async {
    late Directory home;
    late OmniEngine engine;
    late WorkbenchController c;
    await tester.runAsync(() async {
      home = await Directory.systemTemp.createTemp('omni_props');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
      );
      final r = await engine.handle('sim.new', {'board': 'uno'});
      final id = '${(r['circuit']! as Map)['id']}';
      await engine.handle('sim.place', {
        'id': id,
        'kind': 'resistor',
        'part': 'r1',
        'hole': 'e10',
        'props': {'ohms': 220},
      });
      c = WorkbenchController(
        client: InProcessEngineClient(engine),
        id: id,
        host: LocalSimHost.new,
      );
      await c.open();
    });
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
    }

    tester.view.physicalSize = const Size(1200, 2600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(
            InProcessEngineClient(engine),
          ),
        ],
        child: MaterialApp(
          theme: omniTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const ValueKey('open'),
                onPressed: () => showPartProps(context, c, 'r1'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(_key('open'));
    await settle();
    await tester.enterText(
      find
          .descendant(
            of: _key('workbench-prop-ohms-text'),
            matching: find.byType(EditableText),
          )
          .first,
      '4k7',
    );
    await tester.pump();
    // Closed with back, never Enter.
    await tester.binding.handlePopRoute();
    await settle();
    await settle();
    expect(c.doc!.part('r1')!.props['ohms'], 4700);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      c.dispose();
      await engine.close();
      await home.delete(recursive: true);
    });
  });

  testWidgets('line numbers stay on one row at 200 % text', (tester) async {
    final sketch = [for (var i = 1; i <= 120; i++) 'int x$i = $i;'].join('\n');
    await tester.pumpWidget(
      MaterialApp(
        theme: omniTheme(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: SketchCodeView(source: sketch, maxLines: 120),
            ),
          ),
        ),
      ),
    );
    for (final n in ['9', '10', '120']) {
      final number = find.text(n).first;
      final one = tester.getSize(find.text('9').first).height;
      expect(tester.getSize(number).height, one, reason: n);
    }
  });

  testWidgets('the simulated time is shown whole at 200 % text on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1236, 2745);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = SimController(
      SimSource(
        circuit: File('assets/samples/blink/circuit.yaml').readAsStringSync(),
        hex: File('assets/samples/blink/uno.hex').readAsStringSync(),
      ),
      host: LocalSimHost.new,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: omniTheme(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 915),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SimulatorBlock(controller: c),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final time = tester.renderObject<RenderParagraph>(
      find.descendant(of: _key('sim-time'), matching: find.byType(RichText)),
    );
    expect(
      time.size.width,
      greaterThanOrEqualTo(time.getMaxIntrinsicWidth(double.infinity) - 0.5),
    );
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump();
  });

  // The test font draws every letter a full em wide, so the plain size is
  // tried on a wider window, where the labels fit as they do on a phone.
  for (final (scale, chips, width) in [
    (1.0, false, 2100.0),
    (2.0, true, 1236.0),
  ]) {
    testWidgets('the full screen tools at ${scale}x text are '
        '${chips ? 'chips, so no word breaks' : 'one segmented control'}', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 6000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final c = SimController(
        SimSource(
          circuit: File('assets/samples/blink/circuit.yaml').readAsStringSync(),
          hex: File('assets/samples/blink/uno.hex').readAsStringSync(),
        ),
        host: LocalSimHost.new,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: omniTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: SimulatorPage(controller: c),
        ),
      );
      await tester.pump();
      expect(
        find.byType(OmniSegmented<SimTool>),
        chips ? findsNothing : findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is OmniFilterChip &&
              w.key == const ValueKey('sim-tool-plotter'),
        ),
        chips ? findsOneWidget : findsNothing,
      );
      expect(_key('sim-tool-plotter'), findsOneWidget);
      await tester.ensureVisible(_key('sim-tool-plotter'));
      await tester.pump();
      await tester.tap(_key('sim-tool-plotter'));
      await tester.pump();
      expect(_key('sim-tool-plotter'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.pump();
    });
  }

  testWidgets('the parts hint keeps to two lines at 200 % text', (
    tester,
  ) async {
    late Directory home;
    late OmniEngine engine;
    late String id;
    await tester.runAsync(() async {
      home = await Directory.systemTemp.createTemp('omni_hint');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
      );
      final r = await engine.handle('sim.new', {'board': 'uno'});
      id = '${(r['circuit']! as Map)['id']}';
    });
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
    }

    tester.view.physicalSize = const Size(1236, 2745);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(
            InProcessEngineClient(engine),
          ),
          workbenchSimHostProvider.overrideWithValue(LocalSimHost.new),
        ],
        child: MaterialApp(
          theme: omniTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: WorkbenchPage(id: id),
        ),
      ),
    );
    await settle();
    await tester.tap(_key('workbench-add'));
    await settle();
    final hint = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: _key('workbench-add-hint'),
        matching: find.byType(RichText),
      ),
    );
    // One line is its height with all the room it wants.
    final line = hint.getMinIntrinsicHeight(double.infinity);
    expect(hint.size.height, lessThanOrEqualTo(line * 2 + 0.5));
    await tester.pumpWidget(const SizedBox());
    await settle();
    await tester.runAsync(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
  });

  testWidgets('the serial ports page asks for Bluetooth only when the '
      'learner wants paired boards', (tester) async {
    final engine = FakeEngine();
    engine.answers['serial.ports'] = {
      'ok': true,
      'ports': [
        {'path': 'usb:2341:0043', 'kind': 'usb', 'name': 'Uno'},
      ],
    };
    final radio = _CountingRadio();
    await pumpScreen(
      tester,
      engine,
      const SerialPortsPage(),
      overrides: [
        bleRadioProvider.overrideWithValue(radio),
        flashRouteProvider.overrideWithValue(FlashRoute.phone),
      ],
    );
    expect(_key('port-usb:2341:0043'), findsOneWidget);
    expect(radio.prepared, 0);
    await tester.tap(_key('ports-bluetooth'));
    await tester.pumpAndSettle();
    expect(radio.prepared, 1);
    expect(engine.callsOf('serial.ports'), hasLength(2));
    expect(_key('ports-bluetooth'), findsNothing);
  });
}
