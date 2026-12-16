import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/notices.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/home/home_data.dart';
import 'package:omniden_app/ui/home/home_notices.dart';
import 'package:omniden_app/ui/settings/phone_access.dart';
import 'package:omniden_app/ui/settings/rooms_page.dart' show RoomsPage;

import 'fake_engine.dart';
import 'home_devices_test.dart' show FakeAccess, FakeFirstRun, household;
import 'home_redesign_test.dart' show FakeSwitches;

/// The label and back test of docs/design/ui-system-design.md: what a
/// screen reader hears never leaks a value or a role word, cards and tiles
/// never share one generic label, every drag handle names its job, and
/// every pushed page has a back arrow that leaves it.

final _leak = RegExp(r'\bnull\b|\bundefined\b|,\s*,|,\s*$|^\s*,');
final _role = RegExp(
  r'(, *([Bb]utton|[Ss]witch)$|\b[Dd]ouble tap\b|\S+ Button$)',
);

/// Every label in the semantics tree, with where it came from.
List<String> _labels(WidgetTester tester) {
  final out = <String>[];
  void walk(SemanticsNode node) {
    final label = node.label.trim();
    if (label.isNotEmpty) out.add(label);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  final root =
      tester.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode;
  if (root != null) walk(root);
  return out;
}

/// The label of every tile on screen, by the device it shows. One device
/// can have two tiles (in Favourites and in its room), which read the same.
Map<String, String> _tileLabels(WidgetTester tester) => {
  for (final e in find.byType(OmniTile).evaluate())
    '${e.widget.key}': tester.getSemantics(find.byWidget(e.widget).first).label,
};

void _checkLabels(WidgetTester tester, String screen) {
  for (final label in _labels(tester)) {
    expect(_leak.hasMatch(label), isFalse, reason: '$screen: "$label"');
    expect(_role.hasMatch(label), isFalse, reason: '$screen: "$label"');
  }
  final tiles = _tileLabels(tester);
  expect(
    tiles.values.toSet().length,
    tiles.length,
    reason: '$screen: two devices\' tiles read the same: $tiles',
  );
}

Future<void> _pump(WidgetTester tester) => pumpApp(
  tester,
  household(),
  overrides: <Override>[
    phoneAccessProvider.overrideWithValue(
      FakeAccess(
        const PhoneAccessState(
          localNetwork: true,
          location: true,
          notifications: true,
          batteryUnrestricted: true,
          running: true,
        ),
      ),
    ),
    firstRunStoreProvider.overrideWithValue(FakeFirstRun(true)),
    phoneSwitchesProvider.overrideWithValue(FakeSwitches(null)),
    noticeStoreProvider.overrideWithValue(MemoryNoticeStore()),
  ],
);

/// Leaves the page on top with its back arrow, and checks it is gone.
Future<void> _backLeaves(WidgetTester tester, Finder page) async {
  expect(page, findsOneWidget);
  final back = find.byTooltip('Back');
  expect(back, findsWidgets, reason: 'a pushed page has a back arrow');
  await tester.tap(back.last);
  await tester.pumpAndSettle();
  expect(page, findsNothing, reason: 'its back arrow leaves it');
}

void main() {
  testWidgets('labels on the main tabs leak no value or role word, and no '
      'two tiles read the same', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    _checkLabels(tester, 'Home');
    for (final tab in ['Devices', 'Automations', 'Make', 'Settings']) {
      await openTab(tester, tab);
      _checkLabels(tester, tab);
    }
    semantics.dispose();
  });

  testWidgets('every drag handle says what it moves', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    // Favourites' Edit, then Arrange Home: both reorder with a handle.
    await tester.tap(
      find
          .descendant(of: find.byType(OmniSection), matching: find.text('Edit'))
          .first,
    );
    await tester.pumpAndSettle();
    void handlesNamed(String where) {
      final handles = find.byType(ReorderableDragStartListener);
      expect(handles, findsWidgets, reason: where);
      for (final h in handles.evaluate()) {
        final icon = find.descendant(
          of: find.byWidget(h.widget),
          matching: find.byType(Icon),
        );
        final label = (tester.widget<Icon>(icon.first)).semanticLabel ?? '';
        expect(
          label.toLowerCase(),
          anyOf(contains('move'), contains('drag')),
          reason: '$where: a handle reads "$label"',
        );
      }
    }

    handlesNamed('Favourites');
    await tester.tap(find.byKey(const ValueKey('arrange-home')));
    await tester.pumpAndSettle();
    handlesNamed('Arrange Home');
    semantics.dispose();
  });

  testWidgets('pushed pages have a back arrow that leaves them', (
    tester,
  ) async {
    await _pump(tester);
    await openTab(tester, 'Devices');
    await tester.tap(find.byKey(const ValueKey('device-row-desk_lamp')).first);
    await tester.pumpAndSettle();
    await _backLeaves(
      tester,
      find.byKey(const ValueKey('device-hero-desk_lamp')),
    );
    await openTab(tester, 'Settings');
    await tester.tap(find.byKey(const ValueKey('settings-rooms')));
    await tester.pumpAndSettle();
    await _backLeaves(tester, find.byType(RoomsPage));
  });

  test('hand-written labels and tooltips carry no role word', () {
    final written = RegExp(
      r"""(label|tooltip|semanticLabel|semanticsLabel|hint):\s*'([^']*)'""",
    );
    final hits = <String>[];
    for (final f in Directory('lib/ui').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in written.allMatches(f.readAsStringSync())) {
        final text = m.group(2)!;
        if (_role.hasMatch(text) || RegExp(r'\bnull\b').hasMatch(text)) {
          hits.add('${f.path}: $text');
        }
      }
    }
    expect(hits, isEmpty);
  });

  test('the leak rules catch what they are for', () {
    for (final bad in [
      'Hall. null, 1 of 3',
      'Home, , Double tap to open menu',
      'Run Scene Home Button',
      'Evening Error(s) Button',
    ]) {
      expect(_leak.hasMatch(bad) || _role.hasMatch(bad), isTrue, reason: bad);
    }
    for (final good in [
      'Desk lamp, On, Opens it',
      'Switch back to This phone',
    ]) {
      expect(_leak.hasMatch(good) || _role.hasMatch(good), isFalse);
    }
  });
}
