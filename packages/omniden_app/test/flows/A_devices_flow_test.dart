// ignore_for_file: file_names
import 'package:flutter_test/flutter_test.dart';

import 'A_harness.dart';

/// A device's page on the real engine: the light's power and brightness
/// slider, and removing a device with its automations moved to another
/// one, or told plainly when they cannot move.
void main() {
  Future<void> saveEvening(WidgetTester tester, FlowApp app) =>
      app.call(tester, 'automation.save', {
        'form': 'rule',
        'trusted': true,
        'spec': {
          'id': 'evening',
          'name': 'Evening',
          'when': [
            {'time': '18:00'},
          ],
          'then': [
            {
              'do': 'desk.power',
              'params': {'value': true},
            },
          ],
        },
      });

  Future<void> openDevice(WidgetTester tester, String id) async {
    await until(tester, byKey('tile-$id'));
    await tester.tap(byKey('tile-$id').first);
    await settle(tester);
    await until(tester, byKey('device-page-$id'));
  }

  testWidgets('a light page switches it and its slider sets the level', (
    tester,
  ) async {
    final app = await openHome(tester);
    await app.pump(tester);
    await openDevice(tester, 'desk');

    await tapKey(tester, 'device-power-desk');
    await untilState(tester, app, 'desk', 'power', true);

    await reach(tester, byKey('slider-desk.brightness'));
    // Drag to the far right: the top of the range, sent on release.
    await tester.drag(byKey('slider-desk.brightness'), const Offset(600, 0));
    await settle(tester, rounds: 20);
    await untilState(tester, app, 'desk', 'brightness', 100);
    await until(tester, textIn('device-hero-desk', '100'));
    await app.close(tester);
  });

  testWidgets('removing a device can move its automations to another one', (
    tester,
  ) async {
    final app = await openHome(tester);
    await saveEvening(tester, app);
    await app.pump(tester);
    await openDevice(tester, 'desk');

    await tapKey(tester, 'device-more-desk');
    await tapKey(tester, 'device-remove-desk');
    expect(find.text('Remove Desk lamp?'), findsOneWidget);
    await tapKey(tester, 'remove-stand-in');
    await tapKey(tester, 'stand-in-pick-hall');
    // The lamp in the hall can do what the desk lamp did.
    expect(find.textContaining('Use Hall lamp in its place'), findsOneWidget);
    expect(find.textContaining('Evening'), findsWidgets);
    await tapKey(tester, 'confirm', rounds: 30);

    // The lamp's page closes once it is gone.
    await until(tester, byKey('home-greeting'), rounds: 200);
    final moved = await app.call(tester, 'automation.get', {'id': 'evening'});
    expect('${moved['spec']}', contains('hall.power'));
    final list = await app.call(tester, 'device.list');
    expect([
      for (final d in list['devices'] as List) (d as Map)['id'],
    ], isNot(contains('desk')));
    // Back on Home, the removed lamp has no tile left.
    await until(tester, byKey('tile-hall'));
    // Home was under the lamp's page, so it shows what it had for its
    // first frame back (OmniHoldWhileHidden) and the new list after.
    await settle(tester, rounds: 2);
    expect(byKey('tile-desk'), findsNothing);
    await app.close(tester);
  });

  testWidgets('a stand-in that cannot do the job says which automations '
      'turn off before removing', (tester) async {
    final app = await openHome(tester);
    await saveEvening(tester, app);
    // A second light that has no power switch of its own.
    await app.call(tester, 'driver.register', {
      'manifest': {
        'schemaVersion': 1,
        'id': 'flow_dimmer',
        'name': 'Flow dimmer',
        'category': 'lighting',
        'transport': {'type': 'virtual'},
        'capabilities': [lightDriver['capabilities']! as List].first.sublist(1),
      },
    });
    await app.call(tester, 'device.remove', {'id': 'hall'});
    await app.call(tester, 'device.add', {
      'id': 'dim',
      'name': 'Dimmer',
      'driver': 'flow_dimmer',
    });
    await app.pump(tester);
    await openDevice(tester, 'desk');
    await tapKey(tester, 'device-more-desk');
    await tapKey(tester, 'device-remove-desk');
    await tapKey(tester, 'remove-stand-in');
    await tapKey(tester, 'stand-in-pick-dim', rounds: 30);
    await until(tester, find.text('None of its automations can move'));
    expect(find.textContaining('Evening (Dimmer cannot'), findsOneWidget);
    expect(find.text('No automation uses Desk lamp'), findsNothing);
    await tapKey(tester, 'confirm', rounds: 30);
    await until(tester, byKey('home-greeting'), rounds: 200);
    final list = await app.call(tester, 'device.list');
    expect([
      for (final d in list['devices'] as List) (d as Map)['id'],
    ], isNot(contains('desk')));
    await app.close(tester);
  });
}
