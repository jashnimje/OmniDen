import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_calls.dart';
import 'package:omniden_app/ui/devices/device_controls.dart';
import 'package:omniden_app/ui/devices/device_sections.dart';
import 'package:omniden_app/ui/projects/my_parts_page.dart';
import 'package:omniden_app/ui/settings/rooms_page.dart';

import 'automations_fixtures.dart' show pumpPushed, tapKey;
import 'fake_engine.dart';

/// A screen that closes while the engine answers, or before its message's
/// action is tapped, must not use its `ref` after: Riverpod throws "Using
/// ref when a widget is about to or has been unmounted is unsafe". Each
/// test holds the reply with a [Completer], closes the page, waits, lets
/// the reply through and expects no exception, and that the list the
/// change touches is still read again.

/// [FakeEngine], with replies held until a test lets them through.
class _Holding extends FakeEngine {
  final held = <String, Completer<void>>{};

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final reply = await super.call(command, args);
    await held[command]?.future;
    return reply;
  }
}

/// Closes [page] while a reply is held, and waits well past it.
Future<void> _closeWhileHeld(WidgetTester tester, Finder page) async {
  Navigator.of(tester.element(page)).pop();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  expect(page, findsNothing);
}

/// A device page's star, on a page of its own.
class _StarPage extends StatelessWidget {
  const _StarPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: FavouriteStar(device: DeviceView(FakeEngine.lamp()))),
  );
}

/// A device's power switch, on a page of its own.
class _SwitchPage extends StatelessWidget {
  const _SwitchPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: PowerSwitch(device: DeviceView(FakeEngine.lamp()))),
  );
}

void main() {
  testWidgets('a room added while Rooms closes reads the devices again', (
    tester,
  ) async {
    final engine = _Holding()
      ..answers[EngineCalls.roomSave] = {'ok': true, 'id': 'kitchen'};
    await pumpPushed(tester, engine, const RoomsPage());
    final hold = engine.held[EngineCalls.roomSave] = Completer<void>();
    await tapKey(tester, 'rooms-add');
    await tapKey(tester, 'prompt-suggestion-Kitchen');
    await tapKey(tester, 'prompt-save');
    expect(engine.callsOf(EngineCalls.roomSave).single.$2['name'], 'Kitchen');
    await _closeWhileHeld(tester, find.byType(RoomsPage));
    final read = engine.callsOf(EngineCalls.deviceList).length;
    hold.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(engine.callsOf(EngineCalls.deviceList).length, greaterThan(read));
  });

  testWidgets('a star set while the device page closes reads the home '
      'again', (tester) async {
    final engine = _Holding();
    await pumpPushed(tester, engine, const _StarPage());
    final hold = engine.held[EngineCalls.deviceOrganize] = Completer<void>();
    await tapKey(tester, 'device-star-desk_lamp');
    expect(
      engine.callsOf(EngineCalls.deviceOrganize).single.$2,
      containsPair('favourite', true),
    );
    await _closeWhileHeld(tester, find.byType(_StarPage));
    final read = engine.callsOf(EngineCalls.deviceList).length;
    hold.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(engine.callsOf(EngineCalls.deviceList).length, greaterThan(read));
  });

  testWidgets('one more of a part while My parts closes', (tester) async {
    final engine = _Holding()
      ..answers['parts.list'] = {
        'ok': true,
        'parts': [
          {'kind': 'led', 'name': 'LED', 'count': 1},
        ],
      };
    await pumpPushed(tester, engine, const MyPartsPage());
    final hold = engine.held['parts.set'] = Completer<void>();
    await tapKey(tester, 'my-part-more-led');
    expect(engine.callsOf('parts.set').single.$2, {'kind': 'led', 'add': 1});
    await _closeWhileHeld(tester, find.byType(MyPartsPage));
    hold.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Try again on a light that did not switch, tapped after its '
      'page closed, still asks the light', (tester) async {
    final engine = _Holding()
      ..answers[EngineCalls.deviceInvoke] = {
        'ok': false,
        'error': {'type': 'unreachable', 'message': 'no answer'},
      };
    await pumpPushed(tester, engine, const _SwitchPage());
    await tapKey(tester, 'quick-power-desk_lamp');
    expect(find.text('Try again'), findsOneWidget);
    Navigator.of(tester.element(find.byType(_SwitchPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(_SwitchPage), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(engine.callsOf(EngineCalls.deviceInvoke), hasLength(2));
  });
}
