// A walk through the workbench on the phone, with a screenshot at each
// step: the parts library and every part placed, the board picker, Layers,
// the tools, writing code and running it, a lesson's web page, MQTT and
// Bluetooth in the Network tool, and the bench in dark, at tablet size
// and at 200 % text. Run it on the emulator:
//
//   flutter test integration_test/workbench_walk_test.dart -d emulator-5554
//
// and pull the shots with
// `adb pull /storage/emulated/0/Download/OmniDen/wb-shots`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:omniden_app/ui/workbench/part_library.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_sim/omniden_sim.dart' show boards;

import 'smoke_app.dart';
import 'wb_shots.dart';

WorkbenchController _c(WidgetTester tester) => (tester.state(
  find.byType(WorkbenchCanvas),
) as WorkbenchCanvasState).widget.controller;

Finder _key(String k) => find.byKey(ValueKey(k));

/// Opens circuit [id] from the workbench list.
Future<void> _open(SmokeApp app, WidgetTester tester, String id) async {
  await app.tapKey('workbench-circuit-$id');
  await app.waitFor(find.byType(WorkbenchCanvas), seconds: 30);
  await app.waitUntil(() => _c(tester).ready, what: 'the bench opened');
  await app.settle();
}

/// Lets the bench run for [seconds] of real time.
Future<void> _runFor(SmokeApp app, int seconds) async {
  await app.real(() => Future<void>.delayed(Duration(seconds: seconds)));
  await app.settle();
}

Future<void> _tools(SmokeApp app, String tool) async {
  // The keyboard down, and the tools at their top, where the picker is.
  FocusManager.instance.primaryFocus?.unfocus();
  await app.settle();
  if (_key('workbench-tools-panel').evaluate().isEmpty) {
    await app.tapKey('workbench-tools');
  }
  await app.tester.drag(_key('workbench-tools-panel'), const Offset(0, 3000));
  await app.settle();
  await app.tapKey('workbench-tool-$tool');
}

/// Make, from the tab bar on a phone or the rail on a tablet.
Future<void> _make(SmokeApp app) async {
  if (_key('tab-make').evaluate().isNotEmpty) return app.openTab('make');
  await app.tap(
    find.descendant(of: _key('shell-rail'), matching: find.text('Make')),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('walk: the workbench from empty, every part and the tools', (
    tester,
  ) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    final shots = Shots(tester);
    await app.launch(firstRunDone: true);
    await app.openTab('make');
    await app.tapKey('make-workbench');
    await shots.take('01-list-empty');
    await app.tapKey('workbench-new-empty');
    await app.waitFor(find.byType(WorkbenchCanvas), seconds: 30);
    await app.waitUntil(() => _c(tester).ready, what: 'the bench opened');
    await app.settle();
    await shots.take('02-bench-empty');
    await app.tapKey('workbench-add');
    await shots.take('03-library');
    for (final e in libraryEntries) {
      await app.type('workbench-library-search', e.name);
      await tester.tap(_key('workbench-part-${e.kind}'));
      await app.settle();
    }
    expect(_c(tester).doc!.parts, hasLength(libraryEntries.length));
    await shots.take('04-all-parts-library-open');
    await app.tapKey('workbench-library-close');
    await app.tapKey('workbench-more');
    await app.tapKey('workbench-more-fit');
    await shots.take('05-all-parts-fit');
    _c(tester).clearSelection();
    await app.settle();
    await app.tapKey('workbench-more');
    await app.tapKey('workbench-more-board');
    await shots.take('06-board-picker');
    for (final b in boards.keys) {
      expect(_key('workbench-board-$b'), findsOneWidget);
    }
    await app.back();
    await app.tapKey('workbench-layers-open');
    await shots.take('07-layers');
    await app.tapKey('workbench-layers-open');
    await app.tapKey('workbench-tools');
    await shots.take('08-tools');
    await app.tapKey('workbench-tools');
    await app.tapKey('workbench-tool-wire');
    await shots.take('09-wire-tool');
  });

  testWidgets('walk: code, a sample and the network on ESP32 benches', (
    tester,
  ) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    final shots = Shots(tester);
    String idOf(Map<String, Object?> r) => '${(r['circuit']! as Map)['id']}';
    final empty = idOf(await app.ok('sim.new', {'board': 'esp32'}));
    final web = idOf(await app.ok('sim.new', {'lesson': 'esp32-07'}));
    final mqtt = idOf(await app.ok('sim.new', {'lesson': 'esp32-08'}));
    final ble = idOf(await app.ok('sim.new', {'lesson': 'esp32-09'}));
    final noParts = idOf(await app.ok('sim.new', {'lesson': 'uno-01'}));
    await app.launch(firstRunDone: true);
    await app.openTab('make');
    await app.tapKey('make-workbench');

    // A lesson with no parts runs from its bar.
    await _open(app, tester, noParts);
    expect(_key('sim-run'), findsOneWidget);
    await shots.take('20-no-parts-lesson');
    await app.back();

    // Code written on an empty ESP32 bench runs on Done.
    await _open(app, tester, empty);
    await app.tapKey('workbench-more');
    await app.tapKey('workbench-more-code');
    await shots.take('21-code-editor');
    await tester.enterText(
      _key('editor-text'),
      'void setup() {\n  Serial.begin(115200);\n  Serial.println("bench ok");\n'
      '}\n\nvoid loop() {\n  delay(500);\n}\n',
    );
    await app.tapKey('editor-done');
    await _runFor(app, 2);
    expect(_c(tester).sim!.serialText, contains('bench ok'));
    await _tools(app, 'serial');
    await shots.take('22-code-ran-serial');
    await app.back();
    await app.tapKey('workbench-more');
    await app.tapKey('workbench-more-code');
    await tester.enterText(_key('editor-text'), 'void setup() {\n  foo(;\n}\n');
    await app.tapKey('editor-done');
    await _runFor(app, 1);
    await app.waitFor(_key('workbench-code-problem'));
    await shots.take('23-code-error');
    await app.back();

    // The web page lesson: the browser opens the board's page.
    await _open(app, tester, web);
    await app.tapKey('sim-run');
    await _runFor(app, 4);
    await _tools(app, 'network');
    await app.tapKey('sim-browser-go');
    await _runFor(app, 1);
    await app.waitFor(_key('sim-browser-text'));
    await shots.take('24-network-web-page');
    await app.back();
    await app.back();

    // MQTT: the password over serial, then the board on the broker.
    await _open(app, tester, mqtt);
    await app.tapKey('sim-run');
    await _runFor(app, 1);
    await _tools(app, 'serial');
    await app.type('sim-serial-input', 'den-broker-1');
    await app.tapKey('sim-serial-send');
    await _runFor(app, 4);
    await _tools(app, 'network');
    await shots.take('25-network-mqtt');
    await app.back();
    await app.back();

    // Bluetooth LE: the phone connects.
    await _open(app, tester, ble);
    await app.tapKey('sim-run');
    await _runFor(app, 2);
    await _tools(app, 'network');
    await app.tapKey('sim-ble-connect');
    await _runFor(app, 1);
    await shots.take('26-network-ble');
  });

  testWidgets('walk: the bench in dark, at tablet size and at 200 % text', (
    tester,
  ) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    final shots = Shots(tester);
    final r = await app.ok('sim.new', {'lesson': 'esp32-07'});
    final id = '${(r['circuit']! as Map)['id']}';
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearAllTestValues);
    for (final (name, dark, tablet, text) in [
      ('dark-phone', true, false, 1.0),
      ('light-tablet', false, true, 1.0),
      ('dark-tablet', true, true, 1.0),
      ('light-phone-200', false, false, 2.0),
      ('dark-phone-200', true, false, 2.0),
    ]) {
      dispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      dispatcher.textScaleFactorTestValue = text;
      await app.launch(firstRunDone: true);
      if (tablet) {
        tester.view.physicalSize = const Size(2560, 1600);
        tester.view.devicePixelRatio = 2;
        await app.settle();
      }
      await _make(app);
      await app.tapKey('make-workbench');
      await _open(app, tester, id);
      await shots.take('30-$name-bench');
      await app.tapKey('workbench-add');
      await shots.take('31-$name-library');
      await app.tapKey('workbench-add');
      await app.tapKey('workbench-tools');
      await shots.take('32-$name-tools');
      await tester.pumpWidget(const SizedBox());
      await app.settle();
    }
  });
}
