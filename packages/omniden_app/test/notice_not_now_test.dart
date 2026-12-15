import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/notices.dart';
import 'package:omniden_app/ui/home/home_data.dart';
import 'package:omniden_app/ui/home/home_notices.dart';
import 'package:omniden_app/ui/home/home_presence.dart' show PresenceShown;
import 'package:omniden_app/ui/settings/phone_access.dart';

import 'fake_engine.dart';
import 'home_devices_test.dart'
    show FakeAccess, FakeFirstRun, household, lamp, phone;
import 'home_redesign_test.dart' show FakeSwitches, unseenPerson;

/// Not now on a Home notice that does not block use (UX principle 11 of
/// docs/design/ui-system-design.md): presence not set up can be put away,
/// stays put away, and still reads as not set up in Settings.

Future<void> _pumpHome(
  WidgetTester tester,
  FakeEngine engine,
  NoticeStore store, {
  Map<String, Object?>? switches,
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
    phoneSwitchesProvider.overrideWithValue(FakeSwitches(switches)),
    noticeStoreProvider.overrideWithValue(store),
  ],
);

FakeEngine _noPresence() {
  final engine = household();
  engine.devices = [lamp(), phone(), unseenPerson()];
  engine.answers['zone.list'] = {'ok': true, 'zones': const <Object?>[]};
  return engine;
}

const _presence = ValueKey('home-notice-presence');
const _notNow = ValueKey('home-notice-not-now-presence');

void main() {
  testWidgets('Not now puts the presence notice away, and it stays away '
      'next time', (tester) async {
    final store = MemoryNoticeStore();
    await _pumpHome(tester, _noPresence(), store);
    expect(find.byKey(_presence), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(_presence),
        matching: find.text('Not now'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(_notNow));
    await tester.pumpAndSettle();
    expect(find.byKey(_presence), findsNothing);
    expect(store.saved, {'presence'});

    // A new launch reads what was put away.
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpHome(tester, _noPresence(), store);
    expect(find.byKey(_presence), findsNothing);
  });

  testWidgets('with presence put away the next notice shows, and a warning '
      'has no Not now', (tester) async {
    final store = MemoryNoticeStore({'presence'});
    await _pumpHome(
      tester,
      _noPresence(),
      store,
      switches: const {'exactAlarms': false},
    );
    expect(find.byKey(_presence), findsNothing);
    final alarms = find.byKey(const ValueKey('home-notice-alarms-off'));
    expect(alarms, findsOneWidget);
    expect(
      find.descendant(of: alarms, matching: find.text('Not now')),
      findsNothing,
      reason: 'it says timed automations may run late, so it stays',
    );
  });

  test('only a notice that does not block use can be put away', () {
    final notices = homeNotices(
      presence: PresenceShown.notSetUp,
      status: const {'locationOn': false, 'exactAlarms': false},
      wifiPlace: true,
      setUpPresence: () {},
      turnOnLocation: () {},
      allowAlarms: () {},
    );
    expect(
      {for (final n in notices) n.id: n.canPutAway},
      {'presence': true, 'location-off': false, 'alarms-off': false},
    );
  });
}
