import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/onboarding/home_setup.dart';
import 'package:omniden_app/ui/settings/home_location_page.dart'
    show PhoneLocation, phoneLocationProvider;
import 'package:omniden_app/ui/settings/phone_access.dart';

import 'fake_engine.dart';
import 'home_devices_test.dart' show FakeAccess;
import 'screen_harness.dart';

/// A phone that already has a fix, and never asks for one.
class _Here implements PhoneLocation {
  _Here(this.fix);

  final ({double latitude, double longitude})? fix;
  var asked = 0;

  @override
  Future<bool> ask() async {
    asked++;
    return true;
  }

  @override
  Future<({double latitude, double longitude})?> here() async => fix;
}

Map<String, Object?> _phone({String? ssid = 'HomeNet'}) => {
  'id': 'this_phone',
  'name': 'This phone',
  'driver': 'phone',
  'state': {'wifi_ssid': ?ssid},
  'capabilities': const <Object?>[],
};

const _person = {
  'id': 'asha',
  'name': 'Asha',
  'driver': 'person',
  'state': <String, Object?>{},
};

/// A look on the Wi-Fi that finds one bulb.
Map<String, Object?> _findsBulb(Map<String, Object?> args) =>
    args.containsKey('candidate')
    ? {'ok': true, 'id': 'hall_bulb'}
    : {
        'ok': true,
        'groups': [
          {
            'driver': 'philips_wiz_udp',
            'name': 'Wi-Fi bulb',
            'category': 'lighting',
            'candidates': [
              {
                'driver': 'philips_wiz_udp',
                'host': '192.168.1.50',
                'name': 'Hall bulb',
              },
            ],
          },
        ],
      };

void main() {
  final access = FakeAccess(
    const PhoneAccessState(location: true, locationAlways: true),
  );

  Future<void> pump(
    WidgetTester tester,
    FakeEngine engine,
    SetupStep start, {
    PhoneLocation? here,
  }) => pumpScreen(
    tester,
    engine,
    HomeSetupPage(start: start),
    overrides: [
      phoneAccessProvider.overrideWithValue(access),
      if (here != null) phoneLocationProvider.overrideWithValue(here),
    ],
  );

  testWidgets('where home is shows where this phone is, and Use this place '
      'saves it without asking', (tester) async {
    final engine = FakeEngine()..devices = [_phone(), _person];
    final here = _Here((latitude: 12.9716, longitude: 77.5946));
    await pump(tester, engine, SetupStep.home, here: here);

    final hero = find.byKey(const ValueKey('setup-home-found'));
    expect(hero, findsOneWidget);
    expect(
      find.descendant(of: hero, matching: find.textContaining('Bengaluru')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('setup-home-location')), findsNothing);
    expect(find.text('Use this place'), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-home-pick')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('setup-home-use')));
    await tester.pumpAndSettle();
    final set = engine.callsOf('home.location.set').single.$2;
    expect(set['latitude'], 12.9716);
    expect(set['longitude'], 77.5946);
    expect('${set['name']}', contains('Bengaluru'));
    expect(here.asked, 0, reason: 'the found place needs no new question');
    expect(find.text('How does the phone know you are home?'), findsOne);
  });

  testWidgets('with no fix the home step says so and opens the place '
      'page', (tester) async {
    final engine = FakeEngine()..devices = [_phone(), _person];
    await pump(tester, engine, SetupStep.home, here: _Here(null));
    expect(find.byKey(const ValueKey('setup-home-unknown')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-home-location')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-home-pick')), findsNothing);
  });

  testWidgets('the Wi-Fi step shows the network this phone is on, and its '
      'primary takes it', (tester) async {
    final engine = FakeEngine()..devices = [_phone(), _person];
    await pump(tester, engine, SetupStep.presence, here: _Here(null));
    final hero = find.byKey(const ValueKey('setup-wifi-found'));
    expect(
      find.descendant(of: hero, matching: find.text('HomeNet')),
      findsOneWidget,
    );
    final primary = find.byKey(const ValueKey('setup-use-wifi'));
    expect(
      find.descendant(of: primary, matching: find.text('Use this Wi-Fi')),
      findsOneWidget,
      reason: 'a short label, so the bar keeps one row',
    );
    await tester.tap(primary);
    await tester.pumpAndSettle();
    final zone = engine.callsOf('zone.save').single.$2['zone'] as Map;
    expect((zone['wifi'] as Map)['ssids'], ['HomeNet']);
  });

  testWidgets('the device step shows what the Wi-Fi look found, and its '
      'primary adds it', (tester) async {
    final engine = FakeEngine()
      ..devices = [_phone(), _person]
      ..answerers['thing.add'] = _findsBulb;
    await pump(tester, engine, SetupStep.device, here: _Here(null));
    final hero = find.byKey(const ValueKey('setup-found'));
    expect(
      find.descendant(of: hero, matching: find.text('Found Hall bulb')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('setup-found-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-add-device')), findsNothing);
    expect(find.text('Add Hall bulb'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('setup-add-found')));
    await tester.pumpAndSettle();
    final added = engine
        .callsOf('thing.add')
        .where((c) => c.$2.containsKey('candidate'))
        .single
        .$2;
    expect((added['candidate'] as Map)['host'], '192.168.1.50');
    expect(added['name'], 'Hall bulb');
  });

  testWidgets('a device step that finds nothing says so and offers Add a '
      'device', (tester) async {
    final engine = FakeEngine()..devices = [_phone(), _person];
    await pump(tester, engine, SetupStep.device, here: _Here(null));
    expect(find.byKey(const ValueKey('setup-found-none')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-add-device')), findsOneWidget);
  });
}
