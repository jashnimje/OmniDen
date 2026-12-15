import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/recents.dart';

import 'fake_engine.dart';

/// Search before anything is typed: the recent searches with Clear, the
/// devices and scenes opened lately, then suggestions in sentence case,
/// all kept across a restart.
void main() {
  FakeEngine engine() => FakeEngine()
    ..devices = [
      {...FakeEngine.lamp(), 'category': 'lighting'},
    ]
    ..answers['scene.list'] = {
      'ok': true,
      'scenes': [
        {'id': 'movie', 'name': 'Movie', 'icon': 'movie', 'actions': []},
      ],
    };

  Future<void> pump(WidgetTester tester, MemoryRecentsStore store) => pumpApp(
    tester,
    engine(),
    overrides: [recentsStoreProvider.overrideWithValue(store)],
  );

  testWidgets('recent searches and things opened show before typing', (
    tester,
  ) async {
    final store = MemoryRecentsStore(
      const Recents(
        searches: ['backup'],
        opened: [
          (kind: RecentKind.device, id: 'desk_lamp'),
          (kind: RecentKind.scene, id: 'movie'),
          (kind: RecentKind.device, id: 'gone'),
        ],
      ),
    );
    await pump(tester, store);
    await openSearch(tester);
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-search-backup')), findsOneWidget);
    expect(find.text('Recently opened'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('recent-device-desk_lamp')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('recent-scene-movie')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('recent-device-gone')),
      findsNothing,
      reason: 'a removed device drops out',
    );

    await tester.tap(find.byKey(const ValueKey('recent-search-backup')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('command-bar')))
          .controller!
          .text,
      'backup',
    );
    expect(
      find.text('Recent searches'),
      findsNothing,
      reason: 'typing shows results instead',
    );
  });

  testWidgets('Clear forgets the recent searches and keeps what was '
      'opened', (tester) async {
    final store = MemoryRecentsStore(
      const Recents(
        searches: ['backup', 'lamp'],
        opened: [(kind: RecentKind.device, id: 'desk_lamp')],
      ),
    );
    await pump(tester, store);
    await openSearch(tester);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'), findsNothing);
    expect(store.saved.searches, isEmpty);
    expect(store.saved.opened, hasLength(1));
    expect(
      find.byKey(const ValueKey('recent-device-desk_lamp')),
      findsOneWidget,
    );
  });

  testWidgets('a search that opens a result is kept, with what it opened, '
      'after a restart', (tester) async {
    final store = MemoryRecentsStore();
    await pump(tester, store);
    await openSearch(tester);
    expect(find.text('Recent searches'), findsNothing);
    expect(find.text('Recently opened'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('command-bar')), 'desk');
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-thing-desk_lamp')));
    await tester.pumpAndSettle();
    expect(store.saved.searches, ['desk']);
    expect(store.saved.opened, [(kind: RecentKind.device, id: 'desk_lamp')]);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, store);
    await openSearch(tester);
    expect(find.byKey(const ValueKey('recent-search-desk')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('recent-device-desk_lamp')),
      findsOneWidget,
    );
  });

  testWidgets('a scene opened from search is kept as opened', (tester) async {
    final store = MemoryRecentsStore();
    await pump(tester, store);
    await openSearch(tester);
    await tester.enterText(find.byKey(const ValueKey('command-bar')), 'movie');
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-scene-movie')));
    await tester.pumpAndSettle();
    expect(store.saved.opened, [(kind: RecentKind.scene, id: 'movie')]);
    expect(store.saved.searches, ['movie']);
  });

  testWidgets('suggestions read in sentence case', (tester) async {
    await pump(tester, MemoryRecentsStore());
    await openSearch(tester);
    expect(find.text('Try'), findsOneWidget);
    expect(find.byKey(const ValueKey('try-Desk lamp 50%')), findsOneWidget);
    expect(find.text('desk lamp 50%'), findsNothing);
  });

  test('recents keep five of each, newest first, once each', () {
    var r = const Recents();
    for (final s in ['a1', 'b2', 'c3', 'd4', 'e5', 'f6', 'B2']) {
      r = r.withSearch(s);
    }
    expect(r.searches, ['B2', 'f6', 'e5', 'd4', 'c3']);
    expect(Recents.fromJson(r.toJson()).searches, r.searches);
    r = r
        .withOpened((kind: RecentKind.device, id: 'x'))
        .withOpened((kind: RecentKind.scene, id: 'y'))
        .withOpened((kind: RecentKind.device, id: 'x'));
    expect(r.opened, [
      (kind: RecentKind.device, id: 'x'),
      (kind: RecentKind.scene, id: 'y'),
    ]);
    expect(Recents.fromJson(r.toJson()).opened, r.opened);
  });
}
