import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/home/home_screen.dart';
import 'package:omniden_app/ui/make/make_screen.dart';
import 'package:omniden_app/ui/tools/network/network_providers.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';

import '../boards_test.dart' show board;
import '../fake_engine.dart';
import '../home_devices_test.dart' show household;
import 'golden_harness.dart';

/// Batch 4 of docs/design/ui-system-design.md: the two dashboards, Home
/// and Make, in both themes on a phone and at the two wider windows,
/// where they grow to the dashboard width.

/// The household with its rooms' lights, so Home shows its room tiles on
/// the same grid as the device tiles: the lounge half on, the study off,
/// the hall's one light not answering.
class _Rooms extends FakeEngine {
  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    if (command != 'room.state') return super.call(command, args);
    calls.add((command, args));
    return switch (args['room'] ?? args['id']) {
      'lounge' => _room('lounge', 'Lounge', on: 1, of: 2, brightness: 60),
      'study' => _room('study', 'Study', on: 0, of: 1),
      _ => _room('hall', 'Hall', on: 0, of: 1, offline: 1),
    };
  }
}

Map<String, Object?> _room(
  String id,
  String name, {
  required int on,
  required int of,
  int offline = 0,
  int? brightness,
}) => {
  'ok': true,
  'room': {'id': id, 'name': name},
  'lights': of,
  'lightsOn': on,
  'anyOn': on > 0,
  'offline': offline,
  'brightness': ?brightness,
};

FakeEngine _home() {
  final from = household();
  return _Rooms()..answers.addAll(from.answers);
}

/// Mid-morning, so the greeting is the same whenever the test runs.
final _morning = homeClockProvider.overrideWithValue(
  () => DateTime(2026, 12, 10, 9, 30),
);

/// Two boards, so Make shows Continue as well as Your boards.
FakeEngine _make() => FakeEngine()
  ..devices = [
    FakeEngine.lamp(),
    board,
    {...board, 'id': 'attic', 'name': 'Attic board'},
  ];

class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

typedef _Case = Future<void> Function(
  WidgetTester tester,
  Size size,
  Brightness b,
);

final _cases = <String, _Case>{
  'dashboard-home': (tester, size, b) => pumpGoldenScreen(
    tester,
    _home(),
    const HomeScreen(),
    size: size,
    brightness: b,
    pushed: false,
    overrides: [_morning],
  ),
  'dashboard-make': (tester, size, b) => pumpGoldenScreen(
    tester,
    _make(),
    const MakeScreen(),
    size: size,
    brightness: b,
    pushed: false,
    overrides: [
      sampleBundleProvider.overrideWithValue(_FileBundle()),
      flashRouteProvider.overrideWithValue(FlashRoute.phone),
      netSystemProvider.overrideWithValue(NetSystem.android),
    ],
  ),
};

void main() {
  setUpGoldens();

  for (final MapEntry(key: name, value: run) in _cases.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (tester) async {
        await run(tester, phone, b);
        await expectGolden('${b.name}/$name');
      });
    }
    for (final (label, size) in [('900', medium), ('1280', large)]) {
      testWidgets('$name, dark, $label dp', (tester) async {
        await run(tester, size, Brightness.dark);
        await expectGolden('wide/$name-$label');
      });
    }
  }
}
