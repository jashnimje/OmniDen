// ignore_for_file: file_names
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'A_harness.dart';

/// Home on the real engine, driven the way a person does: the first
/// devices are favourites, a tile's icon switches it, the tile opens it, a
/// hold gives quick controls, the summary chips count what is on and All
/// off turns the lights off.
void main() {
  testWidgets('a favourite tile switches, opens and holds quick controls', (
    tester,
  ) async {
    final app = await openHome(tester);
    await app.pump(tester);
    await until(tester, byKey('tile-desk'));
    expect(textsUnder('tile-desk'), contains('Desk lamp'));

    // The icon switches it, and the tile then says so.
    await tapKey(tester, 'tile-power-desk');
    await untilState(tester, app, 'desk', 'power', true);
    await until(tester, textIn('tile-desk', 'On'));

    // The summary chip counts it, and All off turns it off again.
    await until(tester, textIn('chip-kind-lights', '1 on'));
    await tapKey(tester, 'chip-kind-lights');
    await tapKey(tester, 'kind-all-off');
    await untilState(tester, app, 'desk', 'power', false);
    await systemBack(tester);
    await until(tester, textIn('chip-kind-lights', 'all off'));

    // A hold opens quick controls; unstarring takes it off Home's tiles.
    // In Favourites and in its room's tiles.
    expect(byKey('tile-desk'), findsNWidgets(2));
    await holdKey(tester, 'tile-desk');
    expect(byKey('quick-sheet-desk'), findsOneWidget);
    await tapKey(tester, 'quick-favourite-desk');
    await settle(tester, rounds: 20);
    final tiles = await app.call(tester, 'favourite.tiles');
    expect([
      for (final t in tiles['tiles'] as List) (t as Map)['id'],
    ], isNot(contains('desk')));
    // The sheet stays open on the thing it is about, and Back closes it.
    expect(byKey('quick-sheet-desk'), findsOneWidget);
    await systemBack(tester);
    expect(byKey('quick-sheet-desk'), findsNothing);
    // Left only in its room's tiles.
    expect(byKey('tile-desk'), findsOneWidget);

    // Tapping a tile opens its page.
    await tapKey(tester, 'tile-hall');
    await until(tester, byKey('device-page-hall'));
    await app.close(tester);
  });

  testWidgets('Edit on Favourites reorders them, and a screen reader moves '
      'one by its name', (tester) async {
    final app = await openHome(tester);
    await app.pump(tester);
    await until(tester, byKey('tile-desk'));
    final handle = tester.ensureSemantics();
    await tester.tap(find.text('Edit').first);
    await settle(tester);
    await until(tester, byKey('favourites-order'));
    // By name until an order is set: Desk lamp, Front door, Hall lamp.
    final hall = tester.getSemantics(byKey('favourite-hall'));
    final up = hall.getSemanticsData().customSemanticsActionIds!;
    final action = up
        .map(CustomSemanticsAction.getAction)
        .firstWhere((a) => a!.label == 'Move Hall lamp up')!;
    // The owner a screen reader's action goes through.
    // ignore: deprecated_member_use
    tester.binding.pipelineOwner.semanticsOwner!.performAction(
      hall.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(action),
    );
    await settle(tester, rounds: 20);
    final tiles = await app.call(tester, 'favourite.tiles');
    expect(
      [for (final t in tiles['tiles'] as List) (t as Map)['id']],
      ['desk', 'hall', 'front'],
    );
    handle.dispose();
    await app.close(tester);
  });
}
