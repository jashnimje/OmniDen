import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/devices/device_page.dart';
import 'package:omniden_app/ui/devices/weather_page.dart';
import 'package:omniden_app/ui/ir/ir_remote_page.dart';
import 'package:omniden_app/ui/lights/moving_scenes_page.dart';
import 'package:omniden_app/ui/lights/music_sync_page.dart';
import 'package:omniden_app/ui/media/cast_sheet.dart';
import 'package:omniden_app/ui/media/library/library_page.dart';
import 'package:omniden_app/ui/media/sonos_page.dart';
import 'package:omniden_app/ui/tv/tv_mirror.dart';
import 'package:omniden_app/ui/wled/wled_page.dart';

import 'fake_engine.dart';
import 'section_helpers.dart';
import 'tv_fixtures.dart' show tvEngine, tvId;

/// Every device kind opens its own page from the Devices list, and the
/// pages that belong to no one device (the TV mirror, cast, moving scenes,
/// music sync) open from the page they belong under
/// (docs/design/ui-system-design.md, Before batch 0).
Map<String, Object?> _thing(String id, String name, String driver) => {
  'id': id,
  'name': name,
  'driver': driver,
  'online': true,
  'state': const <String, Object?>{},
  'capabilities': const <Object?>[],
};

void main() {
  late FakeEngine engine;

  setUp(() {
    engine = FakeEngine()
      ..devices = [
        _thing('kitchen', 'Kitchen speaker', 'sonos_upnp'),
        _thing('strip', 'Shelf strip', 'wled'),
        _thing('living_tv', 'Old TV', 'ir_remote'),
        _thing('films', 'Film server', 'plex_server'),
        _thing('shows', 'Show server', 'jellyfin_server'),
        _thing('weather_at_home', 'Weather', 'weather'),
        FakeEngine.lamp(),
      ];
  });

  Future<void> open(WidgetTester tester, String id) async {
    await pumpApp(
      tester,
      engine,
      overrides: [tvPollProvider.overrideWithValue(const Duration(hours: 1))],
    );
    await openTab(tester, 'Devices');
    final row = find.byKey(ValueKey('device-row-$id'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  group('the Devices row opens the page of its kind', () {
    for (final (id, kind, page) in [
      ('kitchen', 'a speaker with groups', SonosPage),
      ('strip', 'an LED strip', WledPage),
      ('living_tv', 'an IR remote', IrRemotePage),
      ('films', 'a media server', LibraryPage),
      ('shows', 'another media server', LibraryPage),
      ('weather_at_home', 'the weather', WeatherPage),
    ]) {
      testWidgets(kind, (tester) async {
        await open(tester, id);
        expect(find.byType(page), findsOneWidget);
        expect(find.byType(DevicePage), findsNothing);
      });
    }

    testWidgets('a light still opens the device page', (tester) async {
      await open(tester, 'desk_lamp');
      expect(find.byType(DevicePage), findsOneWidget);
    });
  });

  group('pages that belong under another page', () {
    testWidgets('a colour light opens moving scenes and music sync', (
      tester,
    ) async {
      engine.devices = [
        FakeEngine.lamp(
          extra: [
            {'id': 'color', 'type': 'color_rgb', 'label': 'Colour'},
          ],
        ),
      ];
      await open(tester, 'desk_lamp');
      await openSectionKey(tester, 'device-more-desk_lamp');
      final scenes = find.byKey(
        const ValueKey('device-moving-scenes-desk_lamp'),
      );
      await tester.ensureVisible(scenes);
      await tester.pumpAndSettle();
      await tester.tap(scenes);
      await tester.pumpAndSettle();
      expect(find.byType(MovingScenesPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final sync = find.byKey(const ValueKey('device-music-sync-desk_lamp'));
      await tester.ensureVisible(sync);
      await tester.pumpAndSettle();
      await tester.tap(sync);
      await tester.pumpAndSettle();
      expect(find.byType(MusicSyncPage), findsOneWidget);
    });

    testWidgets('a light without colour has neither', (tester) async {
      await open(tester, 'desk_lamp');
      await openSectionKey(tester, 'device-more-desk_lamp');
      expect(
        find.byKey(const ValueKey('device-moving-scenes-desk_lamp')),
        findsNothing,
      );
    });

    testWidgets('the speaker page casts to the speaker', (tester) async {
      await open(tester, 'kitchen');
      await tester.tap(find.byKey(const ValueKey('sonos-cast')));
      await tester.pumpAndSettle();
      expect(find.byType(CastSheet), findsOneWidget);
      expect(
        tester.widget<CastSheet>(find.byType(CastSheet)).deviceId,
        'kitchen',
      );
    });

    testWidgets('TV tools open the mirror and cast', (tester) async {
      engine = tvEngine();
      await open(tester, tvId);
      await openSectionKey(tester, 'tv-tools');
      final cast = find.byKey(const ValueKey('tv-more-cast'));
      await tester.ensureVisible(cast);
      await tester.pumpAndSettle();
      await tester.tap(cast);
      await tester.pumpAndSettle();
      expect(find.byType(CastSheet), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      final mirror = find.byKey(const ValueKey('tv-more-mirror'));
      await tester.ensureVisible(mirror);
      await tester.pumpAndSettle();
      await tester.tap(mirror);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TvMirrorPage), findsOneWidget);
    });
  });
}
