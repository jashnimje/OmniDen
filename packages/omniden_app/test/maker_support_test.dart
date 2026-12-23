import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:omniden_app/api/local_sessions.dart';
import 'package:omniden_app/api/session_calls.dart';
import 'package:omniden_app/tools/samples/sample_index.dart';
import 'package:omniden_app/ui/boards/firmware_sheet.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/tools/samples_page.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:omniden_app/ui/workbench/accessible_wiring.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show MakerCap;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart' show BoardEnd, PinEnd, boardById;

import 'fake_engine.dart';
import 'screen_harness.dart';

/// A fake engine whose `catalog.support` is the engine's own handler, on
/// the device [device], so a screen greys from the engine's real answer.
class _SupportEngine extends FakeEngine {
  _SupportEngine(AppPlatform device)
    : _catalog = CatalogCommands(
        support: MakerSupport(device: DeviceInHand(device)),
      );

  final CatalogCommands _catalog;

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    if (!command.startsWith('catalog.')) return super.call(command, args);
    calls.add((command, args));
    try {
      return {'ok': true, ...await _catalog.commands[command]!(args)};
    } on ApiError catch (e) {
      return {'ok': false, 'error': e.toJson()};
    }
  }
}

String _lesson(String dir, String file) =>
    File('../../lessons/$dir/$file').readAsStringSync();

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  test('every capability the app greys is in the catalogue\'s vocabulary, '
      'and the screens ask for all of them at once', () {
    final used = <String>{};
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in RegExp(
        r'MakerCap\.([a-zA-Z]+)',
      ).allMatches(f.readAsStringSync())) {
        used.add(m.group(1)!);
      }
    }
    final names = {for (final c in MakerCap.values) c.name};
    // `values` lists them all, for the one call a screen makes.
    used.remove('values');
    expect(used, isNotEmpty);
    expect(names, containsAll(used), reason: '$used');
    for (final c in [
      MakerCap.run,
      MakerCap.pause,
      MakerCap.stepMs,
      MakerCap.stepInstruction,
      MakerCap.reset,
      MakerCap.speed,
      MakerCap.wifi,
      MakerCap.ble,
      MakerCap.adc,
      MakerCap.pwm,
      MakerCap.touch,
      MakerCap.dac,
      MakerCap.flash,
      MakerCap.build,
      MakerCap.serialMonitor,
    ]) {
      expect(used, contains(c.name), reason: 'a screen greys ${c.wire}');
    }
    final support = MakerSupport();
    for (final board in sampleBoards.keys) {
      for (final c in MakerCap.values) {
        final a = support.answer(board, c);
        expect(
          a.why ?? '',
          isNot(contains('no capability')),
          reason: '$board ${c.wire}',
        );
      }
    }
  });

  group('the session bar', () {
    Future<SimController> pump(WidgetTester tester, SimSource source) async {
      final client = LocalSessions();
      final c = SimController(
        source,
        host: (s) => SessionSimHost(client, s, onClose: client.close),
      );
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: omniTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: SingleChildScrollView(child: SimulatorBlock(controller: c)),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      addTearDown(() => client.calls.clear());
      return c;
    }

    Future<void> done(WidgetTester tester, SimController c) async {
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.pump();
    }

    testWidgets('on a source-only board, stepping by instruction is greyed '
        'with the interpreter\'s reason', (tester) async {
      final c = await pump(
        tester,
        SimSource(
          circuit: _lesson('esp32/01-board-and-pins', 'circuit.yaml'),
          sketch: _lesson('esp32/01-board-and-pins', 'sketch/sketch.ino'),
        ),
      );
      expect(c.target, 'sim.interp');
      const why =
          'The interpreter runs your source, not instructions. Step by ms.';
      final step = tester.widget<OmniIconAction>(_key('sim-step-instruction'));
      expect(step.onPressed, isNull);
      expect(step.why, why);
      expect(find.byTooltip(why), findsOneWidget);
      expect(find.semantics.byHint(why), findsOneWidget);
      await tester.tap(_key('sim-step-instruction'));
      await tester.pump();
      expect(tester.widget<Text>(_key('omni-why-not')).data, why);
      // Stepping by ms still works there.
      expect(
        tester.widget<OmniIconAction>(_key('sim-step')).onPressed,
        isNotNull,
      );
      await done(tester, c);
    });

    testWidgets('on the Uno\'s chip model it steps one instruction', (
      tester,
    ) async {
      final client = LocalSessions();
      final c = SimController(
        SimSource(
          circuit: File('assets/samples/button_debounce/circuit.yaml')
              .readAsStringSync(),
          hex: File('assets/samples/button_debounce/uno.hex')
              .readAsStringSync(),
        ),
        host: (s) => SessionSimHost(client, s, onClose: client.close),
      );
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: omniTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: SingleChildScrollView(child: SimulatorBlock(controller: c)),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(c.target, 'sim.chip');
      final step = tester.widget<OmniIconAction>(_key('sim-step-instruction'));
      expect(step.why, isNull);
      expect(step.onPressed, isNotNull);
      final at = client.calls.length;
      await tester.tap(_key('sim-step-instruction'));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final sent = [
        for (final (cmd, a) in client.calls.skip(at))
          if (cmd == SessionCalls.step) {...a}..remove('session'),
      ];
      expect(sent, [
        {'by': 'instruction', 'count': 1},
      ]);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.pump();
    });

    testWidgets('the Network tool is greyed on an Uno with the board\'s '
        'reason', (tester) async {
      final c = await pump(
        tester,
        SimSource(
          circuit: File('assets/samples/button_debounce/circuit.yaml')
              .readAsStringSync(),
          hex: File('assets/samples/button_debounce/uno.hex')
              .readAsStringSync(),
        ),
      );
      expect(c.networkWhyNot, 'The Uno has no Wi-Fi.');
      expect(c.hasNetwork, isFalse);
      await done(tester, c);
    });
  });

  group('the pin picker', () {
    Future<void> pick(
      WidgetTester tester,
      _SupportEngine engine,
      String board,
    ) async {
      final spec = boardById(board)!;
      await pumpScreen(
        tester,
        engine,
        Scaffold(
          body: WirePickList(
            title: 'Wire to',
            subtitle: 'Pick a pin',
            options: [
              (const PinEnd('led1', 'anode'), 'LED anode'),
              for (final p in ['D2', 'D4', 'D9', 'A0', 'GPIO4', 'GPIO25'])
                if (spec.resolve(p)?.gpio != null)
                  (BoardEnd(p), 'board pin $p'),
            ],
            board: board,
            gpioOf: (p) => spec.resolve(p)?.gpio,
          ),
        ),
      );
    }

    testWidgets('an ESP32-only feature is greyed on an Uno with the '
        'board\'s reason', (tester) async {
      final engine = _SupportEngine(AppPlatform.macos);
      await pick(tester, engine, 'uno');
      final touch = tester.widget<OmniFilterChip>(
        _key('workbench-a11y-cap-touch'),
      );
      expect(touch.onTap, isNull);
      expect(touch.why, 'The Uno has no touch pins.');
      expect(find.byTooltip('The Uno has no touch pins.'), findsOneWidget);
      expect(
        tester.widget<OmniFilterChip>(_key('workbench-a11y-cap-dac')).why,
        'The Uno has no DAC.',
      );
      await tester.ensureVisible(_key('workbench-a11y-cap-touch'));
      await tester.pumpAndSettle();
      await tester.tap(_key('workbench-a11y-cap-touch'));
      await tester.pump();
      expect(
        tester.widget<Text>(_key('omni-why-not')).data,
        'The Uno has no touch pins.',
      );
      // Analog works on an Uno: only its analog pins stay pickable.
      await tester.ensureVisible(_key('workbench-a11y-cap-analog'));
      await tester.pumpAndSettle();
      await tester.tap(_key('workbench-a11y-cap-analog'));
      await tester.pumpAndSettle();
      expect(_key('workbench-a11y-led1.anode'), findsNothing);
      expect(
        tester.widget<OmniListRow>(_key('workbench-a11y-board.A0')).enabled,
        isTrue,
      );
      final d2 = tester.widget<OmniListRow>(_key('workbench-a11y-board.D2'));
      expect(d2.enabled, isFalse);
      expect(d2.onTap, isNull);
      expect(
        find.byTooltip('GPIO 2 on the Uno has no analog.'),
        findsOneWidget,
      );
      // Each pin says what it can do.
      expect(
        tester.widget<OmniListRow>(_key('workbench-a11y-board.D9')).subtitle,
        'digital, PWM',
      );
    });

    testWidgets('on an ESP32, touch picks the touch pins', (tester) async {
      final engine = _SupportEngine(AppPlatform.macos);
      await pick(tester, engine, 'esp32');
      final touch = tester.widget<OmniFilterChip>(
        _key('workbench-a11y-cap-touch'),
      );
      expect(touch.why, isNull);
      await tester.ensureVisible(_key('workbench-a11y-cap-touch'));
      await tester.pumpAndSettle();
      await tester.tap(_key('workbench-a11y-cap-touch'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<OmniListRow>(_key('workbench-a11y-board.GPIO4')).enabled,
        isTrue,
      );
      expect(
        tester.widget<OmniListRow>(_key('workbench-a11y-board.GPIO25')).enabled,
        isFalse,
      );
      // One call for the board and one for its pins, kept for the screen.
      expect(engine.callsOf('catalog.support'), hasLength(2));
    });
  });

  group('the flash buttons', () {
    List<Override> sample() => [
      flashRouteProvider.overrideWithValue(FlashRoute.none),
    ];

    Future<Sample> blink() async =>
        parseSampleIndex(File('assets/samples/index.json').readAsStringSync())
            .first;

    testWidgets('a sample on a device with no flasher for its board is '
        'greyed with the device\'s reason', (tester) async {
      final engine = _SupportEngine(AppPlatform.ios);
      await pumpScreen(
        tester,
        engine,
        SamplePage(sample: await blink()),
        overrides: sample(),
      );
      final b = tester.widget<OmniButton>(_key('sample-flash'));
      expect(b.onPressed, isNull);
      expect(b.why, startsWith('This iPhone has no USB serial of its own.'));
      expect(find.byTooltip(b.why!), findsOneWidget);
      await tester.tap(_key('sample-flash'));
      await tester.pump();
      expect(
        tester.widget<Text>(_key('omni-why-not')).data,
        startsWith('This iPhone has no USB serial'),
      );
      expect(engine.callsOf('board.ports'), isEmpty);
    });

    testWidgets('on a computer the same sample installs', (tester) async {
      final engine = _SupportEngine(AppPlatform.macos);
      await pumpScreen(
        tester,
        engine,
        SamplePage(sample: await blink()),
        overrides: sample(),
      );
      final b = tester.widget<OmniButton>(_key('sample-flash'));
      expect(b.onPressed, isNotNull);
      expect(b.why, isNull);
    });

    testWidgets('the firmware sheet greys writing a Pico W on a Mac', (
      tester,
    ) async {
      final engine = _SupportEngine(AppPlatform.macos);
      engine.answers['board.ports'] = {'ok': true, 'ports': <String>[]};
      await pumpScreen(
        tester,
        engine,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const ValueKey('open'),
                onPressed: () => showFirmwareSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(_key('open'));
      await tester.pumpAndSettle();
      await tester.tap(_key('fw-pico'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('fw-chip-why')).data,
        'This Mac has no BOOTSEL drive writer yet.',
      );
      expect(
        find.text('This Mac has no BOOTSEL drive writer yet.'),
        findsWidgets,
      );
    });
  });
}
