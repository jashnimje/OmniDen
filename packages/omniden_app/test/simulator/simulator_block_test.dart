import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/simulator/simulator_page.dart';
import 'package:omniden_app/ui/theme.dart';

String _asset(String path) => File('assets/samples/$path').readAsStringSync();

SimSource _sample(String id) =>
    SimSource(circuit: _asset('$id/circuit.yaml'), hex: _asset('$id/uno.hex'));

/// Shows [controller]'s block on a tall phone-width screen, in [brightness].
Future<void> _pump(
  WidgetTester tester,
  SimController controller, {
  Brightness brightness = Brightness.dark,
}) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(brightness: brightness),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SimulatorBlock(controller: controller),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Runs simulated time forward, a screen frame at a time.
Future<void> _run(WidgetTester tester, Duration d) async {
  final frames = d.inMicroseconds ~/ 16667 + 1;
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
}

String _drawing(WidgetTester tester) =>
    tester.getSemantics(find.byKey(const ValueKey('sim-breadboard'))).label;

/// Takes the block down and stops the run, so no timer outlives the test.
Future<void> _done(WidgetTester tester, SimController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  await tester.pump();
}

void main() {
  late SimController c;

  testWidgets('it draws the circuit and the LED lights when the program '
      'drives its pin', (tester) async {
    c = SimController(_sample('blink'), host: LocalSimHost.new);
    await _pump(tester, c);
    expect(find.byKey(const ValueKey('simulator-block')), findsOneWidget);
    expect(find.byKey(const ValueKey('sim-breadboard')), findsOneWidget);
    expect(_drawing(tester), contains('LED 1 off'));

    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _run(tester, const Duration(milliseconds: 200));
    expect(c.parts['led1']!['brightness'] as num, greaterThan(0.5));
    expect(_drawing(tester), contains('LED 1 lit'));
    expect(c.serialText, contains('Blink started'));
    expect(find.byKey(const ValueKey('sim-last-line')), findsOneWidget);
    // Half a second on, half off: dark again at 0.7 s.
    await _run(tester, const Duration(milliseconds: 500));
    expect(_drawing(tester), contains('LED 1 off'));
    expect(c.problems, isEmpty);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await tester.pump();
    await _done(tester, c);
  });

  testWidgets('holding the button reaches the program', (tester) async {
    c = SimController(_sample('button_debounce'), host: LocalSimHost.new);
    await _pump(tester, c);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _run(tester, const Duration(milliseconds: 100));
    expect(c.serialText, contains('Press the button'));
    expect(c.serialText, isNot(contains('presses')));

    final hold = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('sim-press-btn'))),
    );
    await _run(tester, const Duration(milliseconds: 120));
    expect(c.parts['btn']!['pressed'], isTrue);
    await hold.up();
    await _run(tester, const Duration(milliseconds: 120));
    expect(c.serialText, contains('presses: 1'));
    expect(find.text('Serial: presses: 1'), findsOneWidget);
    await _done(tester, c);
  });

  testWidgets('the LCD shows the text the program writes', (tester) async {
    c = SimController(_sample('lcd_i2c'), host: LocalSimHost.new);
    await _pump(tester, c);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _run(tester, const Duration(milliseconds: 1500));
    final lines = (c.parts['lcd']!['lines'] as List).cast<String>();
    expect(lines.first, startsWith('Hello, Omni Den'));
    expect(lines[1], startsWith('Up 1 s'));
    expect(_drawing(tester), contains('"Hello, Omni Den"'));
    await _done(tester, c);
  });

  testWidgets('an LED with no resistor shows a problem and lights the part', (
    tester,
  ) async {
    c = SimController(
      SimSource(
        circuit: '''
format: 1
title: No resistor
board: uno
parts:
  - {id: led1, kind: led}
nets:
  - [board.D2, led1.anode]
  - [led1.cathode, board.GND]
''',
        hex: _asset('blink/uno.hex'),
      ),
      host: LocalSimHost.new,
    );
    await _pump(tester, c);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _run(tester, const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('sim-problems')), findsOneWidget);
    final codes = c.problems.map((p) => p.code).toSet();
    expect(codes, contains('led_overcurrent'));
    final row = find.byKey(const ValueKey('sim-problem-led_overcurrent'));
    expect(row, findsOneWidget);
    await tester.tap(row);
    await tester.pump();
    expect(c.selected?.where, contains('led1'));
    expect(c.problemsAt('led1'), isNotEmpty);
    await _done(tester, c);
  });

  testWidgets('the schematic, the full screen, the meter and the logic view', (
    tester,
  ) async {
    c = SimController(_sample('ldr_light'), host: LocalSimHost.new);
    await _pump(tester, c, brightness: Brightness.light);
    await tester.tap(find.byKey(const ValueKey('sim-view-schematic')));
    await tester.pump();
    expect(find.byKey(const ValueKey('sim-schematic')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sim-full-screen')));
    await tester.pumpAndSettle();
    expect(find.byType(SimulatorPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sim-run')).last);
    await _run(tester, const Duration(milliseconds: 1200));
    expect(find.byKey(const ValueKey('sim-serial-lines')), findsOneWidget);

    // The light level control reaches the program's analog reading.
    final before = c.serialText;
    c.control('ldr', 'lux', 20000);
    await _run(tester, const Duration(milliseconds: 1100));
    expect(c.serialText.length, greaterThan(before.length));

    await tester.tap(find.byKey(const ValueKey('sim-tool-meter')));
    await tester.pump();
    final a0 = c.netOf('board.A0')!;
    c.setProbe(NetProbe(a0.index));
    await tester.pump();
    final reading = tester
        .widget<Text>(find.byKey(const ValueKey('sim-meter-reading')))
        .data!;
    expect(reading, endsWith(' V'));
    c.setProbe(const PartProbe('r1'));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sim-meter-reading'))).data,
      endsWith('mA'),
    );

    await tester.tap(find.byKey(const ValueKey('sim-tool-logic')));
    await tester.pump();
    expect(find.byKey(const ValueKey('sim-logic')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sim-run')).last);
    await tester.pump();
    await _done(tester, c);
  });
}
