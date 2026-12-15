import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/settings/components_page.dart';
import 'package:omniden_app/ui/shell/links.dart';

import '../fake_engine.dart';
import 'golden_harness.dart';

/// The component catalogue of Settings, For developers, Developer,
/// Components, drawn whole: every component in the light and the dark
/// theme side by side, once per page theme, and at 200 % text. A token
/// change shows here as one reviewed image diff before it reaches a
/// screen (docs/design/ui-system-design.md, The component catalogue page).
void main() {
  setUpGoldens();

  /// Two 360 dp panes, the gap between them and the page margins.
  const width = 360 * 2 + 12 + 32.0;

  Future<void> pumpCatalogue(
    WidgetTester tester,
    Brightness b, {
    double scale = 1,
  }) async {
    final page = Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: CatalogueBody(key: const ValueKey('body'), scale: scale),
        ),
      ),
    );
    await pumpGoldenScreen(
      tester,
      FakeEngine(),
      page,
      size: const Size(width, 20000),
      brightness: b,
      pushed: false,
    );
    // The shimmer of the skeletons sweeps and rests before the picture.
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    final tall = tester.getSize(find.byKey(const ValueKey('body'))).height;
    tester.view.physicalSize = Size(width, tall + 32);
    await tester.pumpAndSettle();
  }

  for (final b in Brightness.values) {
    testWidgets('the catalogue, ${b.name} page', (tester) async {
      await pumpCatalogue(tester, b);
      await expectGolden('components/${b.name}');
    });
  }

  testWidgets('the catalogue at 200% text', (tester) async {
    await pumpCatalogue(tester, Brightness.dark, scale: 2);
    await expectGolden('components/dark-200');
  });

  test('the catalogue has its own link', () {
    expect(
      ShellLink.parse('/settings/developer/components'),
      const ScreenLink(AppScreen.components),
    );
  });
}
