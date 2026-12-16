import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/nfc/nfc.dart';
import 'package:omniden_app/service/hub_settings.dart';
import 'package:omniden_app/state/hub_mode.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/tags/tags_page.dart';
import 'package:omniden_engine/omniden_engine.dart' show InMemorySecretStore;

import 'fake_engine.dart';
import 'screen_harness.dart';

/// The iOS phone's reader opens when asked, never on its own.
class _OnDemand extends NoNfc implements OnDemandNfc {
  var scans = 0;

  @override
  Future<void> scanNow() async => scans++;
}

void main() {
  testWidgets('NFC tags offers Scan a tag where the reader opens on demand', (
    tester,
  ) async {
    final reader = _OnDemand();
    await pumpScreen(
      tester,
      FakeEngine(),
      const TagsPage(),
      overrides: [nfcAdapterProvider.overrideWithValue(reader)],
    );
    await tester.tap(find.byKey(const ValueKey('tags-scan')));
    await tester.pump();
    expect(reader.scans, 1);
  });

  testWidgets('an Android reader, always open in front, needs no Scan a tag', (
    tester,
  ) async {
    await pumpScreen(tester, FakeEngine(), const TagsPage());
    expect(find.byKey(const ValueKey('tags-scan')), findsNothing);
    expect(find.byKey(const ValueKey('tags-add')), findsOneWidget);
  });

  test('switching to the hub restarts the home the way this device '
      'restarts it', () async {
    var restarts = 0;
    final store = HubSettingsStore(InMemorySecretStore());
    final container = ProviderContainer(
      overrides: [
        hubSettingsStoreProvider.overrideWithValue(store),
        homeRestartProvider.overrideWithValue(() async => restarts++),
      ],
    );
    addTearDown(container.dispose);
    await container.read(hubSetupToolsProvider).restartService();
    expect(restarts, 1);
  });
}
