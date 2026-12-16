import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_calls.dart';
import 'package:omniden_app/ui/automations/automations.dart';
import 'package:omniden_app/ui/automations/removed_page.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/devices/device_text.dart';
import 'package:omniden_app/ui/devices/devices_screen.dart' show hasProblem;
import 'package:omniden_app/ui/settings/rooms_page.dart';
import 'package:omniden_app/ui/settings/variables_page.dart';

import 'automations_fixtures.dart';
import 'fake_engine.dart';
import 'screen_harness.dart';

/// The gaps of docs/design/ui-system-design.md ("Simple by default, every
/// choice kept"): one test per fix, each failing without it.

/// A lamp that is not answering, last heard [ago] before now, with its own
/// alert choice [alerts].
Map<String, Object?> _quietLamp({
  Map<String, Object?>? alerts,
  Duration ago = const Duration(hours: 3),
  String id = 'wall_lamp',
}) => {
  ...FakeEngine.lamp(),
  'id': id,
  'name': 'Wall lamp',
  'online': false,
  'lastSeen': DateTime.now().subtract(ago).toIso8601String(),
  'alerts': ?alerts,
};

Map<String, Object?> _undo(String kind, String id) => {
  'ok': true,
  'removed': true,
  'undo': {
    'command': 'removed.restore',
    'args': {'kind': kind, 'id': id},
  },
};

int _bell(WidgetTester tester) =>
    tester
        .widget<OmniIconAction>(find.byKey(const ValueKey('open-alerts')))
        .badge ??
    0;

void main() {
  group('1. a device\'s own alert choice', () {
    testWidgets('a lamp set to stay quiet leaves the bell and the not '
        'answering row, and keeps its tile reading Not answering', (
      tester,
    ) async {
      final engine = FakeEngine()
        ..devices = [
          {...FakeEngine.lamp(), 'online': true},
          _quietLamp(alerts: {'offline': false}),
        ];
      await pumpApp(tester, engine);
      expect(_bell(tester), 0);
      expect(find.byKey(const ValueKey('home-offline')), findsNothing);
      final tile = find.byKey(const ValueKey('tile-wall_lamp'));
      expect(tile, findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.text(notAnswering)),
        findsOneWidget,
      );
    });

    testWidgets('the same lamp following the house counts', (tester) async {
      final engine = FakeEngine()..devices = [_quietLamp()];
      await pumpApp(tester, engine);
      expect(_bell(tester), 1);
      expect(find.byKey(const ValueKey('home-offline')), findsOneWidget);
    });

    test('Needs a look honours it, and its own wait', () {
      final now = DateTime.now();
      expect(hasProblem(DeviceView(_quietLamp())), isTrue);
      expect(
        hasProblem(DeviceView(_quietLamp(alerts: {'offline': false}))),
        isFalse,
      );
      final waits = DeviceView(
        _quietLamp(
          alerts: {'offline': true, 'minutes': 30},
          ago: const Duration(minutes: 5),
        ),
      );
      expect(countsAsNotAnswering(waits, now: now), isFalse);
      expect(
        countsAsNotAnswering(waits, now: now.add(const Duration(minutes: 26))),
        isTrue,
      );
    });

    testWidgets('More settings reads Same as the house until changed, and '
        'Don\'t tell me saves it for this device', (tester) async {
      final engine = FakeEngine()
        ..devices = [
          {...FakeEngine.lamp(), 'online': true},
        ]
        ..answers['alerts.get'] = {'ok': true, 'offline': true};
      await pumpApp(tester, engine);
      await openDevicePage(tester, 'desk_lamp');
      final more = find.byKey(const ValueKey('device-more-desk_lamp'));
      await tester.ensureVisible(more);
      await tester.tap(
        find.descendant(of: more, matching: find.byType(InkWell)).first,
      );
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('device-alerts-desk_lamp'));
      await tester.ensureVisible(row);
      expect(
        find.descendant(
          of: row,
          matching: find.text('Same as the house, after 10 minutes'),
        ),
        findsOneWidget,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('alert-quiet-desk_lamp')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('alerts.device').single.$2, {
        'id': 'desk_lamp',
        'offline': false,
        'minutes': null,
      });
    });
  });

  group('4. removing acts at once with Undo', () {
    testWidgets('a room', (tester) async {
      final engine = FakeEngine()
        ..answers['room.list'] = {
          'ok': true,
          'rooms': [
            {'id': 'study', 'name': 'Study', 'order': 0, 'deviceCount': 1},
          ],
        }
        ..answers['room.remove'] = _undo('room', 'study');
      await pumpScreen(tester, engine, const RoomsPage());
      await tester.tap(find.byKey(const ValueKey('room-remove-study')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('confirm')), findsNothing);
      expect(engine.callsOf('room.remove').single.$2, {'id': 'study'});
      expect(find.text('Removed Study'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(engine.callsOf('removed.restore').single.$2, {
        'kind': 'room',
        'id': 'study',
      });
    });

    testWidgets('a saved value', (tester) async {
      final engine = FakeEngine()
        ..answers['var.list'] = {
          'ok': true,
          'variables': {'guests': 3},
        }
        ..answers['var.remove'] = _undo('value', 'guests');
      await pumpScreen(tester, engine, const VariablesPage());
      await tester.tap(find.byKey(const ValueKey('var-clear-guests')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('confirm')), findsNothing);
      expect(engine.callsOf('var.remove').single.$2, {'name': 'guests'});
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(engine.callsOf('removed.restore').single.$2, {
        'kind': 'value',
        'id': 'guests',
      });
    });

    testWidgets('Undo that cannot put it back says why', (tester) async {
      final engine = FakeEngine()
        ..answers['room.list'] = {
          'ok': true,
          'rooms': [
            {'id': 'study', 'name': 'Study', 'order': 0},
          ],
        }
        ..answers['room.remove'] = _undo('room', 'study')
        ..answers['removed.restore'] = {
          'ok': false,
          'error': {
            'type': 'exists',
            'message': 'A room called Study was added since. Rename it first',
          },
        };
      await pumpScreen(tester, engine, const RoomsPage());
      await tester.tap(find.byKey(const ValueKey('room-remove-study')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('was added since'), findsOneWidget);
    });

    testWidgets('Recently removed lists every kind and puts one back the '
        'way its row says', (tester) async {
      final engine = FakeEngine()
        ..answers['removed.list'] = {
          'ok': true,
          'removed': [
            {
              'kind': 'room',
              'id': 'study',
              'name': 'Study',
              'undo': {
                'command': 'removed.restore',
                'args': {'kind': 'room', 'id': 'study'},
              },
            },
            {'kind': 'pin', 'id': 'desk.relay', 'name': 'Relay on Desk board'},
            {'kind': 'automation', 'id': 'bedtime', 'name': 'Bedtime'},
          ],
        };
      await pumpScreen(tester, engine, const RemovedPage());
      expect(find.textContaining('Room'), findsWidgets);
      expect(find.text('Relay on Desk board'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('restore-study')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('restore-desk.relay')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('restore-bedtime')));
      await tester.pumpAndSettle();
      expect(
        [for (final c in engine.callsOf('removed.restore')) c.$2],
        [
          {'kind': 'room', 'id': 'study'},
          {'kind': 'pin', 'id': 'desk.relay'},
        ],
      );
      expect(engine.callsOf('automation.unremove').single.$2, {
        'id': 'bedtime',
      });
    });
  });

  group('6. a hold on a Devices row or an automation card', () {
    testWidgets('a Devices row opens the same quick sheet as a Home tile, '
        'with favourite, room, rename and remove', (tester) async {
      final engine = FakeEngine();
      await pumpApp(tester, engine);
      await openTab(tester, 'Devices');
      await tester.longPress(
        find.byKey(const ValueKey('device-row-desk_lamp')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick-sheet-desk_lamp')), findsOne);
      for (final key in ['favourite', 'room', 'rename', 'remove']) {
        expect(find.byKey(ValueKey('quick-$key-desk_lamp')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('quick-favourite-desk_lamp')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('device.organize').single.$2, {
        'id': 'desk_lamp',
        'favourite': true,
      });
    });

    testWidgets('an automation card holds its quick actions, and Remove '
        'there acts at once with Undo', (tester) async {
      final engine = automationsEngine();
      await pumpPage(tester, engine, const AutomationsScreen());
      await tester.longPress(
        find.byKey(const ValueKey('automation-door_mute')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hold-door_mute')), findsOneWidget);
      expect(find.byKey(const ValueKey('hold-toggle-door_mute')), findsOne);
      await tester.tap(find.byKey(const ValueKey('hold-remove-door_mute')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('automation.remove').single.$2, {
        'id': 'door_mute',
      });
      expect(find.text('Undo'), findsOneWidget);
    });
  });

  group('7. favourites', () {
    Map<String, Object?> fav(String id, String name, int? at) => {
      ...FakeEngine.lamp(),
      'id': id,
      'name': name,
      'favourite': at != null,
      'settings': {'favouriteOrder': ?at},
    };

    testWidgets('Home follows the order set in the sheet, and the sheet '
        'drags a favourite into place', (tester) async {
      final engine = FakeEngine()
        ..devices = [
          fav('a', 'Alpha lamp', 1),
          fav('b', 'Beta lamp', 0),
          fav('c', 'Gamma lamp', null),
        ];
      await pumpApp(tester, engine);
      final a = tester.getTopLeft(find.byKey(const ValueKey('tile-a')).first);
      final b = tester.getTopLeft(find.byKey(const ValueKey('tile-b')).first);
      expect(b.dy < a.dy || (b.dy == a.dy && b.dx < a.dx), isTrue);

      await tester.tap(find.text('Edit').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favourite-drag-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('favourite-drag-c')), findsNothing);
      final handle = find.byKey(const ValueKey('favourite-drag-b'));
      final drag = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(0, 12));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(engine.callsOf('favourite.order').single.$2, {
        'ids': ['a', 'b'],
      });
    });
  });

  group('11. the light\'s power button', () {
    testWidgets('sits on the hero\'s right beside the state, with the '
        'brightness slider under the hero', (tester) async {
      final engine = FakeEngine()
        ..devices = [
          {
            ...FakeEngine.lamp(state: const {'state': true, 'dimming': 60}),
            'online': true,
          },
        ];
      await pumpApp(tester, engine);
      await openDevicePage(tester, 'desk_lamp');
      final hero = find.byKey(const ValueKey('device-hero-desk_lamp'));
      final title = find
          .descendant(of: hero, matching: find.byType(Text))
          .first;
      final power = find.byKey(const ValueKey('device-power-desk_lamp'));
      final slider = find.byKey(const ValueKey('slider-desk_lamp.brightness'));
      // Beside the state, centred in the hero, on its right.
      expect(
        tester.getCenter(power).dx,
        greaterThan(tester.getTopRight(title).dx),
        reason: 'beside the state',
      );
      expect(
        (tester.getCenter(power).dy - tester.getCenter(hero).dy).abs(),
        lessThanOrEqualTo(1),
      );
      expect(
        tester.getTopLeft(slider).dy,
        greaterThan(tester.getBottomLeft(hero).dy),
      );
      expect(
        tester.getTopLeft(slider).dy,
        greaterThan(tester.getBottomLeft(power).dy),
      );
    });
  });
}
