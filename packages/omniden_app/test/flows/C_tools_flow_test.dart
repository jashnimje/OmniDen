// ignore_for_file: file_names
// Each maker tool on the Make tab, opened from the real app shell and doing
// its main job against the test engine: the serial terminal sending a line,
// the Bluetooth scanner hearing a board, a calculator, the board pinouts,
// the network scanner, ping, wake, the speed test and the Wi-Fi channels,
// and both flash sheets with no board plugged in.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/tools/ble/adverts.dart';
import 'package:omniden_app/ui/tools/terminal_screen.dart';

import '../fake_engine.dart' show FakeEngine, pumpApp;
import 'C_harness.dart';

Map<String, Object?> _device(String ip, {String? name}) => {
  'ip': ip,
  'name': ?name,
  'ports': const <int>[],
  'self': false,
  'new': false,
};

/// The app on [engine], on the Make tab.
Future<void> _make(
  WidgetTester tester,
  FakeEngine engine,
  FlowRadio radio,
) async {
  await pumpApp(tester, engine, overrides: phoneFakes(radio));
  await openTab(tester, 'Make');
}

/// Opens a collapsed group on the Make tab.
Future<void> _open(WidgetTester tester, String group) async {
  await reach(tester, byKey(group));
  await tester.tap(
    find.descendant(of: byKey(group), matching: find.byType(InkWell)).first,
  );
  await settle(tester);
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(
    find.descendant(of: byKey(key), matching: find.byType(EditableText)).first,
    text,
  );
  await settle(tester, rounds: 2);
}

void main() {
  late FakeEngine engine;
  late FlowRadio radio;

  setUp(() {
    engine = FakeEngine();
    radio = FlowRadio();
    engine.answers['serial.ports'] = {
      'ok': true,
      'ports': [
        {'path': 'usb:2341:0043', 'kind': 'usb', 'name': 'Uno'},
      ],
    };
    engine.answers['board.ports'] = {'ok': true, 'ports': <String>[]};
  });

  testWidgets('the terminal opens the board\'s port and sends a line', (
    tester,
  ) async {
    await _make(tester, engine, radio);
    await tapKey(tester, 'tools-terminal');
    await tapKey(tester, 'port-usb:2341:0043');
    await until(tester, find.byType(TerminalScreen));
    expect(engine.callsOf('serial.open').single.$2['port'], 'usb:2341:0043');
    await tester.enterText(byKey('term-input'), 'status');
    await tapKey(tester, 'term-send');
    final sent = engine.callsOf('serial.write').single.$2;
    expect(sent['port'], 'usb:2341:0043');
    expect(sent['data'], isNotEmpty);
    // Leaving closes the port.
    await systemBack(tester);
    expect(engine.callsOf('serial.close'), isNotEmpty);
  });

  testWidgets('the Bluetooth scanner lists a board it hears', (tester) async {
    await _make(tester, engine, radio);
    await tapKey(tester, 'tools-ble');
    radio.adverts.add(
      const BleAdvert(id: 'AA:BB', name: 'Desk board', rssi: -50),
    );
    await settle(tester);
    expect(byKey('ble-AA:BB'), findsOneWidget);
    expect(find.text('Desk board'), findsWidgets);
  });

  testWidgets('the LED calculator gives the resistor', (tester) async {
    await _make(tester, engine, radio);
    await _open(tester, 'make-look-up');
    await tapKey(tester, 'tools-calc');
    await tapKey(tester, 'calc-open-led');
    await _type(tester, 'calc-led-supply', '5');
    await _type(tester, 'calc-led-forward', '2');
    await _type(tester, 'calc-led-current', '20');
    expect(
      find.descendant(
        of: byKey('calc-led-result'),
        matching: find.text('150 Ω'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the board pinouts open a board\'s pins', (tester) async {
    await _make(tester, engine, radio);
    await _open(tester, 'make-look-up');
    await tapKey(tester, 'tools-pinouts');
    final board = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('pinout-') &&
          !(w.key! as ValueKey<String>).value.startsWith('pinout-board-'),
    );
    await tester.tap(board.first);
    await settle(tester);
    expect(find.textContaining('GND'), findsWidgets);
  });

  group('the network tools', () {
    testWidgets('the scanner scans and lists what answered', (tester) async {
      engine.answers['net.devices'] = {'ok': true, 'devices': <Object?>[]};
      engine.answers['net.settings'] = {'ok': true};
      engine.answers['net.scan'] = {
        'ok': true,
        'method': 'tcp',
        'macs': false,
        'tookMs': 900,
        'new': 0,
        'devices': [_device('192.168.1.40', name: 'nas')],
      };
      await _make(tester, engine, radio);
      await _open(tester, 'make-network');
      await tapKey(tester, 'tools-net-scan');
      await tapKey(tester, 'net-scan');
      expect(engine.callsOf('net.scan'), hasLength(1));
      expect(find.textContaining('nas'), findsWidgets);
    });

    testWidgets('ping says whether an address answered', (tester) async {
      engine.answers['net.ping'] = {
        'ok': true,
        'method': 'icmp',
        'sent': 4,
        'answered': 0,
      };
      await _make(tester, engine, radio);
      await _open(tester, 'make-network');
      await tapKey(tester, 'tools-net-ping');
      await _type(tester, 'ping-address', '192.168.1.5');
      await tapKey(tester, 'net-ping');
      expect(engine.callsOf('net.ping').single.$2['address'], '192.168.1.5');
      expect(find.text('Did not answer'), findsOneWidget);
    });

    testWidgets('wake sends the magic packet to a saved computer', (
      tester,
    ) async {
      engine.answers['net.settings'] = {
        'ok': true,
        'things': [
          {
            'id': 'study_pc',
            'name': 'Study PC',
            'host': '192.168.1.30',
            'mac': 'AA:BB:CC:DD:EE:FF',
          },
        ],
      };
      await _make(tester, engine, radio);
      await _open(tester, 'make-network');
      await tapKey(tester, 'tools-net-wake');
      await tapKey(tester, 'wake-now-study_pc');
      expect(engine.callsOf('net.wake'), hasLength(1));
    });

    testWidgets('the speed test runs', (tester) async {
      engine.answers['net.speed.history'] = {
        'ok': true,
        'results': <Object?>[],
      };
      engine.answers['net.settings'] = {'ok': true};
      await _make(tester, engine, radio);
      await _open(tester, 'make-network');
      await tapKey(tester, 'tools-net-speed');
      await tapKey(tester, 'speed-run');
      expect(engine.callsOf('net.speed'), hasLength(1));
    });

    testWidgets('the Wi-Fi channels pass the phone\'s scan in and show '
        'the advice', (tester) async {
      engine.answers['net.wifi'] = {
        'ok': true,
        'supported': true,
        'networks': [
          {
            'ssid': 'Den',
            'channel': 6,
            'band': '2.4 GHz',
            'signal': -48,
            'signalWords': 'Strong',
            'current': true,
          },
        ],
        'bands': [
          {
            'band': '2.4 GHz',
            'channels': {'6': 2, '11': 1},
            'suggestion': 1,
            'words': 'Channel 1 is free: no other network is near it.',
          },
        ],
      };
      await _make(tester, engine, radio);
      await _open(tester, 'make-network');
      await tapKey(tester, 'tools-net-wifi');
      final sent = engine.callsOf('net.wifi').last.$2['networks']! as List;
      expect(sent, hasLength(3));
      expect(find.text('Channel 1'), findsOneWidget);
      expect(find.textContaining('is free'), findsOneWidget);
    });
  });

  group('flashing with no board plugged in', () {
    testWidgets('the Omni Den flash sheet says so and cannot write', (
      tester,
    ) async {
      await _make(tester, engine, radio);
      await tapKey(tester, 'tools-firmware', rounds: 20);
      await until(tester, byKey('fw-none'));
      // With no port there is nothing to write to, so no Write button.
      expect(byKey('fw-write'), findsNothing);
      expect(find.text('Write the program'), findsNothing);
      expect(byKey('fw-look-again'), findsOneWidget);
      expect(engine.callsOf('board.flash'), isEmpty);
    });

    testWidgets('a sample\'s Install sheet says so and cannot install', (
      tester,
    ) async {
      await _make(tester, engine, radio);
      await tapKey(tester, 'tools-samples');
      await tester.enterText(byKey('samples-search'), 'blink');
      await settle(tester);
      await tapKey(tester, 'sample-blink');
      await tapKey(tester, 'sample-flash', rounds: 20);
      await until(tester, find.textContaining('No board found on USB'));
      expect(byKey('sample-look-again'), findsOneWidget);
      expect(
        find.text('Plug the board in and pick its port first.'),
        findsOneWidget,
      );
    });
  });
}
