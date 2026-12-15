import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/automations/automations_screen.dart';
import 'package:omniden_app/ui/add/add_page.dart';
import 'package:omniden_app/ui/automations/scenes.dart';
import 'package:omniden_app/ui/devices/devices_screen.dart';
import 'package:omniden_app/ui/home/logbook_page.dart';
import 'package:omniden_app/ui/home/search_page.dart';
import 'package:omniden_app/ui/settings/agents_page.dart';
import 'package:omniden_app/ui/settings/variables_page.dart';
import 'package:omniden_app/ui/settings/whats_new.dart';
import 'package:omniden_app/ui/tags/tags_page.dart';
import 'package:omniden_app/ui/tools/calc/calculators_page.dart';

import '../add_flow_test.dart' show drivers;
import '../automations_fixtures.dart' show automationsEngine;
import '../fake_engine.dart';
import '../home_devices_test.dart' show household;
import 'golden_harness.dart';

/// The list pages of batch 1 (docs/design/ui-system-design.md, Migration
/// plan): the tab roots and the pushed lists, in both themes on a phone,
/// and at 900 and 1280 dp where a list caps at the reading width or sits
/// beside its detail. Settings, Devices and Rooms on a phone, and Settings
/// and Rooms wide, are in templates_golden_test.dart.

typedef _Pump = Future<void> Function(
  WidgetTester tester,
  Size size,
  Brightness b,
);

/// [page] drawn with [engine], pushed over a root or as the tab's root.
_Pump _screen(
  FakeEngine Function() engine,
  Widget page, {
  bool pushed = true,
}) =>
    (tester, size, b) => pumpGoldenScreen(
      tester,
      engine(),
      page,
      size: size,
      brightness: b,
      pushed: pushed,
    );

final _cases = <String, (_Pump, {bool wide})>{
  'tab-automations': (
    _screen(automationsEngine, const AutomationsScreen(), pushed: false),
    wide: true,
  ),
  'list-search': (_screen(household, const SearchScreen()), wide: true),
  'list-logbook': (_screen(household, const LogbookPage()), wide: false),
  'list-scenes': (_screen(automationsEngine, const ScenesPage()), wide: false),
  'list-add': (
    _screen(
      () => FakeEngine()..answers['driver.list'] = drivers,
      const AddPage(),
    ),
    wide: true,
  ),
  'list-tags': (_screen(household, const TagsPage()), wide: false),
  'list-agents': (_screen(household, const AgentsPage()), wide: false),
  'list-saved-values': (_screen(household, const VariablesPage()), wide: false),
  'list-about': (_screen(FakeEngine.new, const AboutPage()), wide: false),
  'list-calculators': (
    _screen(FakeEngine.new, const CalculatorsPage()),
    wide: false,
  ),
};

/// Screens whose phone goldens live in the templates test.
final _wideOnly = <String, _Pump>{
  'tab-devices': _screen(household, const DevicesScreen(), pushed: false),
};

void main() {
  setUpGoldens();

  for (final MapEntry(key: name, value: (run, wide: wide)) in _cases.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (tester) async {
        await run(tester, phone, b);
        await expectGolden('${b.name}/$name');
      });
    }
    if (wide) _wideCases(name, run);
  }
  for (final MapEntry(key: name, value: run) in _wideOnly.entries) {
    _wideCases(name, run);
  }
}

void _wideCases(String name, _Pump run) {
  for (final (label, size) in [('900', medium), ('1280', large)]) {
    testWidgets('$name, dark, $label dp', (tester) async {
      await run(tester, size, Brightness.dark);
      await expectGolden('wide/$name-$label');
    });
  }
}
