import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/tools/samples/sample_index.dart';
import 'package:omniden_app/ui/simulator/part_names.dart';
import 'package:omniden_app/ui/simulator/sample_simulator.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/sim_panels.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/theme.dart';

String _asset(String path) => File('assets/samples/$path').readAsStringSync();

SimSource _sample(String id) =>
    SimSource(circuit: _asset('$id/circuit.yaml'), hex: _asset('$id/uno.hex'));

final _samples = parseSampleIndex(_asset('index.json'));

Sample _byId(String id) => _samples.firstWhere((s) => s.id == id);

Future<void> _pumpBar(WidgetTester tester, SimController c) =>
    tester.pumpWidget(
      MaterialApp(
        theme: omniTheme(),
        home: Scaffold(body: SimRunBar(controller: c)),
      ),
    );

Future<void> _done(WidgetTester tester, SimController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  await tester.pump();
}

void main() {
  group('a sample opens on a board the simulator runs', () {
    test(
      'the Uno before an ESP32 listed first, with no boards of your own',
      () {
        final blink = _byId('blink');
        expect(blink.boards.first, isNot('uno'));
        expect(defaultSampleBoard(blink, const []), 'uno');
      },
    );

    test('your own board first when the simulator runs it', () {
      final blink = _byId('blink');
      // An ESP32 of yours runs the sample's source on the interpreter, so
      // it opens on your ESP32.
      expect(defaultSampleBoard(blink, const ['esp32']), 'esp32');
      expect(defaultSampleBoard(blink, const ['uno', 'esp32']), 'uno');
      // A board the simulator has not got gives way to one it runs.
      expect(defaultSampleBoard(blink, const ['teensy']), 'uno');
    });

    test('a sample with no board that simulates keeps its first board', () {
      final wifi = _samples.firstWhere((s) => !s.boards.any(canSimulate));
      expect(defaultSampleBoard(wifi, const ['uno']), wifi.boards.first);
    });

    test('a board in the home reads as its sample board', () {
      expect(
        sampleBoardOf({
          'settings': {'board': 'picow'},
        }),
        'pico_w',
      );
      expect(
        sampleBoardOf({
          'settings': {'board': 'uno'},
        }),
        'uno',
      );
      expect(sampleBoardOf({'settings': <String, Object?>{}}), isNull);
    });
  });

  testWidgets('the meter names a net by the pin a person knows, never by '
      'an id', (tester) async {
    final c = SimController(_sample('blink'), host: LocalSimHost.new);
    final net = c.netOf('led1.anode')!;
    // The circuit's own name for this net is the id "r1.b".
    expect(net.name, contains('.'));
    expect(netName(net, c.circuit), 'LED 1 anode');
    expect(netName(c.netOf('board.D2')!, c.circuit), 'D2');
    await _done(tester, c);
  });

  testWidgets('a program that stopped offers to run again from the start, '
      'not Pause', (tester) async {
    final c = SimController(_sample('blink'), host: LocalSimHost.new);
    c.run();
    await tester.pump();
    c.halted = 'the program jumped outside its memory';
    await _pumpBar(tester, c);
    expect(find.byTooltip('Pause'), findsNothing);
    expect(find.byTooltip('Run again from the start'), findsOneWidget);
    await _done(tester, c);
  });

  testWidgets('code that does not compile stops the run, shows Run and '
      'puts the error in view', (tester) async {
    final c = SimController(
      SimSource(
        circuit: _asset('blink/circuit.yaml'),
        sketch: 'void setup() {\n  pinMode(2, OUTPUT)\n}\nvoid loop() {}\n',
      ),
      host: LocalSimHost.new,
    );
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: omniTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SimulatorBlock(controller: c, autoRun: true),
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(c.sketchProblem, isNotNull);
    expect(c.running, isFalse);
    expect(c.wantsRun, isFalse);
    expect(find.byTooltip('Pause'), findsNothing);
    expect(find.byKey(const ValueKey('sim-sketch-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('sim-halted')), findsNothing);
    await _done(tester, c);
  });

  group('a hold press', () {
    late List<String> log;

    Future<void> pump(WidgetTester tester) async {
      log = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                HoldPress(
                  onPress: (_) => log.add('down'),
                  onRelease: (_) => log.add('up'),
                  child: const SizedBox(
                    key: ValueKey('hold'),
                    height: 200,
                    width: 200,
                  ),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('is not made by a scroll that starts on it', (tester) async {
      await pump(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('hold'))),
      );
      await g.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(log, isEmpty);
    });

    testWidgets('holds while the finger stays down', (tester) async {
      await pump(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('hold'))),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(log, ['down']);
      await g.up();
      await tester.pump();
      expect(log, ['down', 'up']);
    });

    testWidgets('a quick tap still holds long enough to be seen', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('hold')));
      expect(log, ['down']);
      await tester.pump(HoldPress.shortest ~/ 2);
      expect(log, ['down']);
      await tester.pump(HoldPress.shortest);
      expect(log, ['down', 'up']);
    });
  });
}
