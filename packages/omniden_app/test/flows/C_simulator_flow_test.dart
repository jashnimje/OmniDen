// ignore_for_file: file_names
// A sample in the simulator, on the real app shell: from Make to Samples to
// the button sample, every control of the simulator block (run and pause,
// step, start again, speed, the two views, pressing the button), then full
// screen with the serial monitor sending, the plotter, the logic view
// choosing pins and the meter reading what is tapped.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/simulator/simulator_page.dart';
import 'package:omniden_app/ui/tools/samples_page.dart';

import 'C_harness.dart';

String _time(WidgetTester tester) =>
    tester.widget<Text>(byKey('sim-time').last).data!;

/// Runs simulated time forward a screen frame at a time.
Future<void> _run(WidgetTester tester, Duration d) async {
  for (var i = 0; i < d.inMilliseconds ~/ 17 + 1; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
}

String _drawing(WidgetTester tester) =>
    tester.getSemantics(byKey('sim-breadboard').last).label;

void main() {
  testWidgets('a sample in the simulator, with every control and the serial '
      'monitor sending', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester);
    await openTab(tester, 'Make');
    await tapKey(tester, 'tools-samples');
    await until(tester, find.byType(SamplesPage));
    await tester.enterText(byKey('samples-search'), 'button');
    await settle(tester);
    await tapKey(tester, 'sample-button_debounce');
    await tapKey(tester, 'sample-simulate', rounds: 30);
    await until(tester, byKey('simulator-block'), rounds: 120);

    // The block runs at once: the time moves and the program greets.
    await _run(tester, const Duration(milliseconds: 300));
    expect(_time(tester), isNot('0:00.000'));
    expect(find.text('Serial: Press the button'), findsOneWidget);

    // Pause holds the time still.
    await tester.tap(byKey('sim-run'));
    await tester.pump();
    final paused = _time(tester);
    await _run(tester, const Duration(milliseconds: 200));
    expect(_time(tester), paused);

    // Step moves it on a little, and Start again takes it back to nothing.
    await tester.tap(byKey('sim-step'));
    await settle(tester, rounds: 2);
    expect(_time(tester), isNot(paused));
    await tester.tap(byKey('sim-reset'));
    await settle(tester, rounds: 2);
    expect(_time(tester), '0:00.000');

    // A slower speed is picked from the menu and shown on the bar.
    await tester.tap(byKey('sim-speed'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('sim-speed-0.5'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: byKey('sim-speed'), matching: find.text('0.5x')),
      findsOneWidget,
    );

    // The schematic and back to the breadboard.
    await tester.tap(byKey('sim-view-schematic'));
    await tester.pump();
    expect(byKey('sim-schematic'), findsOneWidget);
    await tester.tap(byKey('sim-view-breadboard'));
    await tester.pump();
    expect(byKey('sim-breadboard'), findsOneWidget);

    // Run again, and a held press counts.
    await tester.tap(byKey('sim-run'));
    await _run(tester, const Duration(milliseconds: 300));
    await reach(tester, byKey('sim-press-btn'));
    final hold = await tester.startGesture(
      tester.getCenter(byKey('sim-press-btn')),
    );
    await _run(tester, const Duration(milliseconds: 250));
    expect(_drawing(tester), contains('pressed'));
    await hold.up();
    await _run(tester, const Duration(milliseconds: 250));
    expect(find.text('Serial: presses: 1'), findsOneWidget);

    // Full screen: the serial monitor shows the same text and sends a line.
    await tapKey(tester, 'sim-full-screen', rounds: 20);
    expect(find.byType(SimulatorPage), findsOneWidget);
    await tapKey(tester, 'sim-tool-serial');
    expect(
      find.descendant(
        of: byKey('sim-serial-lines'),
        matching: find.textContaining('presses: 1', findRichText: true),
      ),
      findsWidgets,
    );
    await tester.enterText(byKey('sim-serial-input'), 'hello board');
    await tester.tap(byKey('sim-serial-send'));
    await _run(tester, const Duration(milliseconds: 100));
    expect(
      find.descendant(
        of: byKey('sim-serial-lines'),
        matching: find.textContaining('hello board', findRichText: true),
      ),
      findsWidgets,
    );

    // The plotter, then the logic view with a pin chip that toggles.
    await tapKey(tester, 'sim-tool-plotter');
    expect(byKey('plotter'), findsOneWidget);
    await tapKey(tester, 'sim-tool-logic');
    expect(byKey('sim-logic'), findsOneWidget);
    final chip = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('sim-logic-pin-'),
    );
    expect(chip, findsWidgets);
    bool selected(Finder f) => tester.widget<OmniFilterChip>(f.first).selected;
    final before = selected(chip);
    await tester.tap(chip.first);
    await settle(tester, rounds: 2);
    expect(selected(chip), isNot(before));

    // The meter reads what is tapped on the drawing.
    await tapKey(tester, 'sim-tool-meter');
    final hint = tester.widget<Text>(byKey('sim-meter-reading')).data;
    final drawing = tester.getRect(byKey('sim-breadboard').last);
    var read = false;
    for (var y = 0.2; y < 0.95 && !read; y += 0.1) {
      for (var x = 0.1; x < 0.95 && !read; x += 0.1) {
        await tester.tapAt(
          Offset(
            drawing.left + drawing.width * x,
            drawing.top + drawing.height * y,
          ),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        read = tester.widget<Text>(byKey('sim-meter-reading')).data != hint;
      }
    }
    expect(read, isTrue, reason: 'a tap on the drawing probes something');
    expect(
      tester.widget<Text>(byKey('sim-meter-reading')).data,
      anyOf(endsWith(' V'), endsWith('mA'), startsWith('Floating')),
    );

    // Back closes the full screen and leaves the block running.
    await systemBack(tester);
    expect(find.byType(SimulatorPage), findsNothing);
    expect(byKey('simulator-block'), findsOneWidget);
    await app.close(tester);
  });
}
