// ignore_for_file: file_names
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';

import 'A_harness.dart';

/// The app at tablet size on the real engine. On Android every Flutter
/// engine runs its Dart on the main thread, the one that takes touches, so
/// work done for every frame of a drag is work the next touch waits for.
/// A hold on a Devices row opens the quick sheet over the two panes, and
/// dragging its brightness redraws the slider only: the rows and tiles
/// behind it do not build again for each step of the drag.
void main() {
  testWidgets('dragging a quick sheet slider at tablet size rebuilds no row '
      'or tile behind it', (tester) async {
    final app = await openHome(
      tester,
      devices: [
        for (var i = 0; i < 24; i++)
          ('lamp_$i', 'Lamp $i', 'flow_light', i.isEven ? 'Study' : 'Hall'),
      ],
    );
    await app.pump(tester, size: const Size(1280, 1800));
    await openTab(tester, 'Devices');
    await holdKey(tester, 'device-row-lamp_0');
    await until(tester, byKey('quick-sheet-lamp_0'));
    final slider = byKey('slider-lamp_0.brightness');
    await reach(tester, slider);

    final rebuilt = <String, int>{};
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final name = element.widget.runtimeType.toString();
      rebuilt[name] = (rebuilt[name] ?? 0) + 1;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final gesture = await tester.startGesture(
      tester.getCenter(slider.first),
      kind: PointerDeviceKind.touch,
    );
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(8, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final during = Map.of(rebuilt);
    debugOnRebuildDirtyWidget = null;
    await gesture.up();
    await settle(tester);

    expect(during.keys, isNot(contains('$OmniListRow')), reason: '$during');
    expect(during.keys, isNot(contains('$OmniTile')), reason: '$during');
    // The slider itself follows the finger.
    expect(during, isNotEmpty);
    // Sent once, on release.
    for (var i = 0; i < 60; i++) {
      if ((await stateOf(tester, app, 'lamp_0'))['brightness'] != null) break;
      await settle(tester, rounds: 2);
    }
    expect((await stateOf(tester, app, 'lamp_0'))['brightness'], isNotNull);
    await app.close(tester);
  });
}
