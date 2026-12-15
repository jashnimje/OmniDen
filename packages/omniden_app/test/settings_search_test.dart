import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/home/search_page.dart' show SearchScreen;
import 'package:omniden_app/ui/settings/backup_page.dart' show BackupPage;

import 'fake_engine.dart';

/// Gap 5 of docs/design/ui-system-design.md: the Settings tab has its own
/// header search, which filters the tab in place with the index search
/// uses, by title and by the other words people use.
void main() {
  Future<void> openSettingsSearch(WidgetTester tester) async {
    await pumpApp(tester, FakeEngine());
    await openTab(tester, 'Settings');
    await tester.tap(find.byKey(const ValueKey('settings-open-search')));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const ValueKey('settings-filter')), text);
    await tester.pumpAndSettle();
  }

  testWidgets('the header search filters Settings by title and keyword, '
      'and clearing brings the page back', (tester) async {
    await openSettingsSearch(tester);
    expect(find.byKey(const ValueKey('settings-filter')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-rooms')), findsOneWidget);

    await type(tester, 'city');
    expect(
      find.byKey(const ValueKey('settings-found-Home location')),
      findsOneWidget,
      reason: 'a keyword finds the page',
    );
    expect(find.byKey(const ValueKey('settings-rooms')), findsNothing);
    expect(find.text('Your home'), findsOneWidget);

    await type(tester, 'backup');
    expect(
      find.byKey(const ValueKey('settings-found-Backup and restore')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-found-Home location')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('settings-found-Logbook')),
      findsNothing,
      reason: 'only the pages Settings holds',
    );

    await tester.tap(find.byKey(const ValueKey('settings-filter-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-rooms')), findsOneWidget);
  });

  testWidgets('a found row opens its page', (tester) async {
    await openSettingsSearch(tester);
    await type(tester, 'restore');
    await tester.tap(
      find.byKey(const ValueKey('settings-found-Backup and restore')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackupPage), findsOneWidget);
  });

  testWidgets('nothing found offers the search of the whole app, and '
      'closing the search shows the page again', (tester) async {
    await openSettingsSearch(tester);
    await type(tester, 'zzzz');
    expect(find.byKey(const ValueKey('settings-filter-none')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-filter-everywhere')));
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await openTab(tester, 'Settings');
    await tester.tap(find.byKey(const ValueKey('settings-open-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-filter')), findsNothing);
    expect(find.byKey(const ValueKey('settings-rooms')), findsOneWidget);
  });
}
