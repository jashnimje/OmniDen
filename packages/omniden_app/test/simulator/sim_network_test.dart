import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_core.dart' show SimSource;
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/sim_network.dart';
import 'package:omniden_app/ui/simulator/simulator_page.dart';
import 'package:omniden_app/ui/theme.dart';

SimSource _lesson(String dir) => SimSource(
  circuit: File('../../lessons/esp32/$dir/circuit.yaml').readAsStringSync(),
  sketch: File('../../lessons/esp32/$dir/sketch/sketch.ino').readAsStringSync(),
);

Future<void> _page(WidgetTester tester, SimController c) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(),
      home: SimulatorPage(controller: c, title: 'A web page on the board'),
    ),
  );
  await tester.pump();
}

Future<void> _run(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 17) {
    await tester.pump(const Duration(milliseconds: 17));
  }
}

void main() {
  test('the board\'s place on the network, in a line', () {
    expect(
      networkStatus({'joined': true, 'wifi': 'Home', 'ip': '192.168.1.100'}),
      'On Home at 192.168.1.100.',
    );
    expect(
      networkStatus({'access_point': 'Den setup', 'mdns': 'den'}),
      'Its own network Den setup at 192.168.4.1, named den.local.',
    );
    expect(
      networkStatus({
        'networks': ['Home'],
      }),
      'Not on Wi-Fi yet. It can join Home.',
    );
    expect(networkStatus({}), contains('has no Wi-Fi network'));
  });

  testWidgets('the full-screen simulator has the Network tool for a board '
      'with a radio, and its browser opens the board\'s page', (tester) async {
    final c = SimController(_lesson('07-web-page'), host: LocalSimHost.new);
    expect(c.hasNetwork, isTrue);
    await _page(tester, c);
    c.run();
    await _run(tester, 2500);
    await tester.ensureVisible(find.byKey(const ValueKey('sim-tool-network')));
    await tester.tap(find.byKey(const ValueKey('sim-tool-network')));
    await tester.pump();
    expect(find.byKey(const ValueKey('sim-network-wifi')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('sim-browser-go')));
    await tester.tap(find.byKey(const ValueKey('sim-browser-go')));
    await _run(tester, 300);
    expect(
      tester
          .widget<SelectableText>(
            find.byKey(const ValueKey('sim-browser-text')),
          )
          .data,
      contains('The light is off.'),
    );
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('an Uno has no Network tool', (tester) async {
    final c = SimController(
      SimSource(
        circuit: File('assets/samples/blink/circuit.yaml').readAsStringSync(),
        hex: File('assets/samples/blink/uno.hex').readAsStringSync(),
      ),
      host: LocalSimHost.new,
    );
    expect(c.hasNetwork, isFalse);
    await _page(tester, c);
    expect(find.byKey(const ValueKey('sim-tool-serial')), findsOneWidget);
    expect(find.byKey(const ValueKey('sim-tool-network')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
