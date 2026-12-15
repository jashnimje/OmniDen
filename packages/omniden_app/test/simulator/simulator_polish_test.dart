import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/simulator/simulator_page.dart';
import 'package:omniden_app/ui/theme.dart';

SimSource _sample(String id) => SimSource(
  circuit: File('assets/samples/$id/circuit.yaml').readAsStringSync(),
  hex: File('assets/samples/$id/uno.hex').readAsStringSync(),
);

Future<void> _pumpPage(WidgetTester tester, SimController c, Size dp) async {
  tester.view.physicalSize = dp * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(),
      home: SimulatorPage(controller: c, title: 'Read a button with debounce'),
    ),
  );
  await tester.pump();
}

Future<void> _done(WidgetTester tester, SimController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  await tester.pump();
}

void main() {
  test('the breadboard drawing ends under its lowest part when nothing '
      'hangs off the board', () {
    final c = SimController(_sample('button_debounce'), host: LocalSimHost.new);
    final l = BreadboardLayout.of(c.circuit, c.wiring);
    final lowest = [
      l.boardRect.bottom,
      l.breadboard!.bottom,
      for (final p in l.parts) p.body.bottom,
    ].reduce((a, b) => a > b ? a : b);
    expect(l.size.height, lessThanOrEqualTo(lowest + 30));
    c.dispose();
  });

  testWidgets('a long title shrinks to fit a phone instead of being cut', (
    tester,
  ) async {
    final c = SimController(_sample('button_debounce'), host: LocalSimHost.new);
    await _pumpPage(tester, c, const Size(360, 780));
    final title = tester.widget<Text>(find.text('Read a button with debounce'));
    expect(title.style!.fontSize, lessThan(32));
    expect(tester.takeException(), isNull);
    await _done(tester, c);
  });

  testWidgets('on a phone the serial monitor comes after the drawing and '
      'scrolls fully clear of the run bar', (tester) async {
    final c = SimController(_sample('button_debounce'), host: LocalSimHost.new);
    await _pumpPage(tester, c, const Size(412, 915));
    expect(find.byKey(const ValueKey('sim-page-tools')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('sim-serial-send')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final send = tester.getRect(find.byKey(const ValueKey('sim-serial-send')));
    final bar = tester.getRect(find.byKey(const ValueKey('sim-run')));
    expect(send.bottom, lessThanOrEqualTo(bar.top));
    await _done(tester, c);
  });

  testWidgets('on a wide screen the tools sit beside the drawing', (
    tester,
  ) async {
    final c = SimController(_sample('button_debounce'), host: LocalSimHost.new);
    await _pumpPage(tester, c, const Size(1280, 800));
    final drawing = tester.getRect(
      find.byKey(const ValueKey('sim-page-drawing')),
    );
    final tools = tester.getRect(find.byKey(const ValueKey('sim-page-tools')));
    expect(tools.left, greaterThanOrEqualTo(drawing.right - 1));
    expect(find.byKey(const ValueKey('sim-serial')), findsOneWidget);
    await _done(tester, c);
  });
}
