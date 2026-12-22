// ignore_for_file: file_names
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'A_harness.dart';

/// More of Home on the real engine: a bulb that does not answer is in
/// Needs you, and Look again asks every lost device at once; Arrange Home
/// keeps a new section order in the engine; the favourites order is a
/// drag in Edit; and the widgets read and switch Favourites through
/// `favourite.tiles` and `favourite.toggle`.
void main() {
  testWidgets('a bulb that does not answer is in Needs you, and Look again '
      'asks for it', (tester) async {
    final app = await openHome(tester);
    // A bulb at an address where nothing answers.
    await app.call(tester, 'device.add', {
      'id': 'porch',
      'name': 'Porch bulb',
      'driver': 'philips_wiz_udp',
      'host': '127.0.0.1',
      'port': 9,
    });
    await app.pump(tester);
    await until(tester, byKey('open-alerts'));
    await tapKey(tester, 'open-alerts');
    await until(tester, byKey('needs-device-porch'));
    expect(textsUnder('needs-device-porch'), contains('Porch bulb'));
    await tapKey(tester, 'needs-look-all', rounds: 60);
    // The look ends by saying what came back, here nothing.
    await until(tester, find.text('None came back'), rounds: 600);
    await app.close(tester);
  });

  testWidgets('Arrange Home keeps the section order in the engine', (
    tester,
  ) async {
    final app = await openHome(tester);
    await app.pump(tester);
    await until(tester, find.text('Favourites'));
    await tester.tap(
      find
          .descendant(
            of: find
                .ancestor(
                  of: find.text('Favourites'),
                  matching: find.byType(Column),
                )
                .first,
            matching: find.text('Edit'),
          )
          .first,
    );
    await settle(tester);
    await tapKey(tester, 'arrange-home');
    final handle = tester.getCenter(byKey('arrange-handle-scenes'));
    // Drag past the row above by its real height, which follows the fonts.
    final above = tester.getCenter(byKey('arrange-handle-favourites'));
    final rise = handle.dy - above.dy + 8;
    final drag = await tester.startGesture(handle);
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(Offset(0, -rise / 12));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester, rounds: 20);
    // The save goes to the engine after the drop, so wait for it to land.
    List<Object?> order = const [];
    for (var i = 0; i < 100; i++) {
      final layout = await app.call(tester, 'home.layout');
      order = (layout['sections'] as List).take(2).toList();
      if (order.first == 'scenes') break;
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(order, ['scenes', 'favourites']);
    await app.close(tester);
  });

  testWidgets('the widgets read Favourites and switch one in place', (
    tester,
  ) async {
    final app = await openHome(tester);
    final tiles = await app.call(tester, 'favourite.tiles');
    final desk = (tiles['tiles'] as List).cast<Map>().firstWhere(
      (t) => t['id'] == 'desk',
    );
    expect(desk['words'], 'Not read yet');
    expect(desk['canToggle'], isTrue);
    final front = (tiles['tiles'] as List).cast<Map>().firstWhere(
      (t) => t['id'] == 'front',
    );
    expect(front['needsUnlock'], isTrue);

    // A tap on the widget, then what Home shows for the same lamp.
    final on = await app.call(tester, 'favourite.toggle', {'id': 'desk'});
    expect((on['tile'] as Map)['words'], 'On');
    await app.pump(tester);
    await until(tester, textIn('tile-desk', 'On'));
    await app.close(tester);
  });
}
