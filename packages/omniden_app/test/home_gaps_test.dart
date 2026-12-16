import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/notices.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/home/home_data.dart';
import 'package:omniden_app/ui/home/home_extras.dart';
import 'package:omniden_app/ui/home/home_notices.dart';
import 'package:omniden_app/ui/settings/phone_access.dart';
import 'package:omniden_app/ui/shell/links.dart';

import 'fake_engine.dart';
import 'home_devices_test.dart' show FakeAccess, FakeFirstRun, household;
import 'home_redesign_test.dart' show FakeSwitches;

/// The Home gaps of docs/design/ui-system-design.md, each as the flow a
/// person takes: the row of kinds, Arrange Home and wide tiles, a
/// suggested favourite, a device found later, how tiles work, Look for
/// them all again, Undo after a scene and how long a manual mode lasts.

Future<void> _pump(
  WidgetTester tester,
  FakeEngine engine, {
  NoticeStore? notices,
}) => pumpApp(
  tester,
  engine,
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
    noticeStoreProvider.overrideWithValue(notices ?? MemoryNoticeStore()),
  ],
);

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the row of kinds says how many lights are on and opens them '
      'with All off', (tester) async {
    final engine = household();
    engine.answers['home.kinds'] = {
      'ok': true,
      'kinds': [
        {
          'kind': 'lights',
          'label': 'Lights, 1 on',
          'ids': ['desk_lamp', 'hall_bulb'],
          'on': ['desk_lamp'],
        },
        {'kind': 'temperature', 'label': '24.5°C', 'ids': <String>[]},
      ],
    };
    engine.answers['home.allOff'] = {'ok': true, 'off': 1, 'results': []};
    await _pump(tester, engine);
    expect(_key('chip-kind-lights'), findsOneWidget);
    expect(find.text('Lights, 1 on'), findsOneWidget);
    expect(find.text('24.5°C'), findsOneWidget);
    await _tap(tester, _key('chip-kind-lights'));
    expect(find.byType(KindPage), findsOneWidget);
    expect(_key('kind-row-desk_lamp'), findsOneWidget);
    expect(_key('kind-row-hall_bulb'), findsOneWidget);
    await _tap(tester, _key('kind-all-off'));
    expect(engine.callsOf('home.allOff').single.$2, {'kind': 'lights'});
  });

  testWidgets('Home lays out its sections in the order saved', (tester) async {
    final engine = household();
    engine.answers['home.layout'] = {
      'ok': true,
      'sections': ['rooms', 'favourites', 'scenes', 'energy', 'activity'],
      'wide': ['desk_lamp'],
    };
    await _pump(tester, engine);
    final favourites = tester.getTopLeft(find.text('Favourites').first).dy;
    final room = tester.getTopLeft(find.text('Study').first).dy;
    expect(room, lessThan(favourites), reason: 'Rooms come first');
    // The wide favourite takes two columns.
    final wide = tester.getSize(_key('tile-desk_lamp').last).width;
    final narrow = tester.getSize(_key('tile-lounge_tv').last).width;
    expect(wide, greaterThan(narrow * 1.8));
  });

  testWidgets('Arrange Home moves a section with its handle action and '
      'makes a tile wide', (tester) async {
    final engine = household();
    await _pump(tester, engine);
    await _tap(
      tester,
      find.descendant(
        of: find.byType(OmniSection),
        matching: find.text('Edit'),
      ),
    );
    await _tap(tester, _key('arrange-home'));
    expect(find.text('Arrange Home'), findsWidgets);
    // Drag Scenes above Favourites by its handle.
    final handle = tester.getCenter(_key('arrange-handle-scenes'));
    final drag = await tester.startGesture(handle);
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(0, -12));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(engine.callsOf('home.layout.set').single.$2['sections'], [
      'scenes',
      'favourites',
      'rooms',
      'energy',
      'activity',
    ]);
    await _tap(tester, _key('arrange-wide-desk_lamp'));
    expect(engine.callsOf('home.layout.set').last.$2['wide'], ['desk_lamp']);
  });

  testWidgets('a second change in Arrange Home before the first is saved '
      'starts from the first', (tester) async {
    final engine = household();
    await _pump(tester, engine);
    await _tap(
      tester,
      find.descendant(
        of: find.byType(OmniSection),
        matching: find.text('Edit'),
      ),
    );
    await _tap(tester, _key('arrange-home'));
    // The engine is slow: the tile is made wide and narrow again before
    // the first save answers.
    engine.delay = const Duration(seconds: 1);
    final wide = _key('arrange-wide-desk_lamp');
    await tester.ensureVisible(wide);
    for (var i = 0; i < 2; i++) {
      await tester.tap(wide);
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Both saves, one after the other, then Home's reloads.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final sent = [
      for (final (_, args) in engine.callsOf('home.layout.set')) args['wide'],
    ];
    expect(sent, [
      ['desk_lamp'],
      <String>[],
    ]);
  });

  testWidgets('a device used most days is offered as a favourite, Add stars '
      'it and Not now tells the engine', (tester) async {
    final engine = household();
    engine.answers['favourite.suggestion'] = {
      'ok': true,
      'suggestion': {
        'id': 'lounge_tv',
        'name': 'Lounge TV',
        'words': 'Add Lounge TV to Favourites?',
        'why': 'Used on 5 of the last 7 days',
      },
    };
    await _pump(tester, engine);
    expect(find.text('Add Lounge TV to Favourites?'), findsOneWidget);
    await _tap(tester, _key('favourite-suggestion-add'));
    expect(
      engine.callsOf('device.organize').last.$2,
      containsPair('favourite', true),
    );
    await _tap(tester, _key('favourite-suggestion-not-now'));
    expect(engine.callsOf('favourite.suggestion.dismiss').single.$2, {
      'id': 'lounge_tv',
    });
  });

  testWidgets('how tiles work shows once, and Got it puts it away', (
    tester,
  ) async {
    final store = MemoryNoticeStore();
    await _pump(tester, household(), notices: store);
    expect(_key('home-notice-$tilesGuideNotice'), findsOneWidget);
    expect(find.textContaining("Tap a tile's icon to switch it"), findsOne);
    await _tap(tester, find.text('Got it'));
    expect(_key('home-notice-$tilesGuideNotice'), findsNothing);
    expect(store.saved, contains(tilesGuideNotice));
  });

  testWidgets('a device found later is one notice, with Add and Not now', (
    tester,
  ) async {
    final engine = household();
    engine.answers['thing.found'] = {
      'ok': true,
      'found': [
        {
          'key': 'aa:bb',
          'name': 'Hallway',
          'words': 'Found a light called Hallway',
        },
      ],
    };
    final store = MemoryNoticeStore({tilesGuideNotice});
    await _pump(tester, engine, notices: store);
    expect(find.text('Found a light called Hallway'), findsOneWidget);
    expect(
      engine.callsOf('thing.found').first.$2,
      isEmpty,
      reason: 'Home reads the last look, it does not scan',
    );
    await _tap(tester, _key('home-notice-not-now-found-aa:bb'));
    expect(find.text('Found a light called Hallway'), findsNothing);
    expect(store.saved, contains('found-aa:bb'));
  });

  testWidgets('Needs you looks for every lost device at once', (tester) async {
    final engine = household();
    engine.devices = [
      ...((engine.answers['device.list']!['devices'] as List)
              .cast<Map<String, Object?>>())
          .map(
            (d) => d['id'] == 'hall_bulb'
                ? {...d, 'online': false, 'lastSeen': '2026-12-01T10:00:00Z'}
                : d,
          ),
    ];
    engine.answers['device.findAll'] = {
      'ok': true,
      'tried': 1,
      'back': [
        {'id': 'hall_bulb', 'name': 'Hall bulb'},
      ],
      'still': [],
      'message': '1 came back: Hall bulb',
    };
    await _pump(tester, engine);
    await _tap(tester, _key('open-alerts'));
    await _tap(tester, _key('needs-look-all'));
    expect(engine.callsOf('device.findAll'), hasLength(1));
    // After "Looking for every device that is not answering".
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('1 came back: Hall bulb'), findsOneWidget);
  });

  testWidgets('a scene run says it ran, and Undo puts things back', (
    tester,
  ) async {
    final engine = household();
    engine.answers['scene.undo'] = {
      'ok': true,
      'restored': [
        {'id': 'desk_lamp', 'name': 'Desk lamp'},
      ],
      'skipped': [],
      'message': 'Put back Desk lamp',
    };
    await _pump(tester, engine);
    await _tap(tester, find.text('Movie'));
    expect(find.text('Movie ran'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(engine.callsOf('scene.undo').single.$2, {'id': 'movie'});
    expect(find.text('Put back Desk lamp'), findsOneWidget);
  });

  testWidgets('the mode sheet says a mode picked by hand lasts until someone '
      'leaves or comes home', (tester) async {
    final engine = household();
    engine.answers['home.mode'] = {
      'ok': true,
      'mode': 'home',
      'name': 'Home',
      'modes': [
        {'id': 'home', 'name': 'Home', 'builtIn': true},
        {'id': 'night', 'name': 'Night', 'builtIn': true},
      ],
      'followPresence': true,
      'manualLasts': 'Until someone leaves or comes home',
    };
    await _pump(tester, engine);
    await _tap(tester, _key('mode-chip'));
    expect(find.text('Until someone leaves or comes home'), findsWidgets);
  });

  test('the launcher shortcuts open New automation and New scene', () {
    expect(
      ShellLink.parse('omniden://open/automations/new'),
      const NewAutomationLink(),
    );
    expect(
      ShellLink.parse('omniden://open/automations/scenes/new'),
      const NewSceneLink(),
    );
    expect(ShellLink.parse('omniden://open/add'), const AddLink());
  });
}
