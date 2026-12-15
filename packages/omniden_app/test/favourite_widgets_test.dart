import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/service/favourite_widgets.dart';

import 'fake_engine.dart';

void main() {
  test(
    'the widgets redraw once on start and once per burst of changes',
    () async {
      final engine = FakeEngine();
      var refreshes = 0;
      final refresher = FavouriteWidgetRefresher(
        engine,
        refresh: () async => refreshes++,
        settle: const Duration(milliseconds: 20),
      )..start();
      expect(refreshes, 1, reason: 'what the engine holds when it starts');

      engine.eventsOut
        ..add({'event': 'device.stateChanged', 'id': 'desk_lamp'})
        ..add({'event': 'device.changed', 'id': 'desk_lamp'})
        ..add({'event': 'device.stateChanged', 'id': 'hall_lamp'});
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(refreshes, 2, reason: 'three changes are one redraw');

      engine.eventsOut.add({'event': 'automation.changed', 'id': 'a'});
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(refreshes, 2, reason: 'an automation is not on a widget');

      await refresher.stop();
      engine.eventsOut.add({'event': 'device.changed', 'id': 'desk_lamp'});
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(refreshes, 2, reason: 'nothing after stop');
    },
  );
}
