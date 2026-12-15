import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/devices/devices_screen.dart';
import 'package:omniden_app/ui/settings/rooms_page.dart';
import 'package:omniden_app/ui/settings/settings_screen.dart';

import 'goldens/golden_harness.dart';
import 'home_devices_test.dart' show household;

/// Batch 1 of docs/design/ui-system-design.md: from an expanded window
/// the tab roots show their list beside the page it opens.
void main() {
  testWidgets('Settings opens a page beside its list at 1280 dp', (
    tester,
  ) async {
    await pumpGoldenScreen(
      tester,
      household(),
      const SettingsScreen(),
      size: large,
      pushed: false,
    );
    expect(find.text('Choose a setting'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-rooms')));
    await tester.pumpAndSettle();
    expect(find.byType(RoomsPage), findsOneWidget);
    // The list stays, and the page sits to its right.
    final rooms = find.byKey(const ValueKey('settings-rooms'));
    expect(rooms, findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(RoomsPage)).dx,
      greaterThan(tester.getTopRight(rooms).dx),
    );
    expect(find.text('Choose a setting'), findsNothing);
  });

  testWidgets('Settings pushes its pages on a phone', (tester) async {
    await pumpGoldenScreen(
      tester,
      household(),
      const SettingsScreen(),
      pushed: false,
    );
    await tester.tap(find.byKey(const ValueKey('settings-rooms')));
    await tester.pumpAndSettle();
    expect(find.byType(RoomsPage), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-rooms')), findsNothing);
  });

  testWidgets('Devices shows the chosen device beside the list at 900 dp', (
    tester,
  ) async {
    await pumpGoldenScreen(
      tester,
      household(),
      const DevicesScreen(),
      size: medium,
      pushed: false,
    );
    await tester.tap(find.byKey(const ValueKey('device-row-desk_lamp')));
    await tester.pumpAndSettle();
    expect(find.text('Choose a device'), findsNothing);
    expect(find.byKey(const ValueKey('device-row-desk_lamp')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Navigator),
        matching: find.text('Desk lamp'),
      ),
      findsWidgets,
    );
  });
}
