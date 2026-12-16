import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_calls.dart';
import 'package:omniden_app/api/plain_error.dart';
import 'package:omniden_app/ui/add/add_page.dart';
import 'package:omniden_app/ui/add/tuya_cloud_page.dart';
import 'package:omniden_app/ui/devices/open_device.dart' show DeviceRoute;
import 'package:omniden_app/ui/onboarding/home_setup.dart';
import 'package:omniden_app/ui/settings/local_network_prompt.dart';
import 'package:omniden_app/ui/settings/phone_access.dart';

import 'fake_engine.dart';
import 'screen_harness.dart';

/// What Android 17 lets Omni Den do, changed by the test as the person
/// answers the system's question or comes back from its settings.
class _Access implements PhoneAccess {
  _Access({required this.granted, this.answer = true});

  bool granted;

  /// What the system's question is answered.
  bool answer;
  final asked = <String>[];

  @override
  Future<PhoneAccessState> read() async =>
      PhoneAccessState(localNetwork: granted, localNetworkNeeded: true);

  @override
  Future<bool> askLocalNetwork() async {
    asked.add('localNetwork');
    granted = answer;
    return answer;
  }

  @override
  Future<bool> askLocation() async => false;

  @override
  Future<bool> askLocationAlways() async => false;

  @override
  Future<bool> askNotifications() async => false;

  @override
  Future<bool> fixBattery() async => false;

  @override
  Future<void> openAppSettings() async => asked.add('settings');
}

/// An engine whose look is refused until [access] is granted.
FakeEngine _engine(_Access access) {
  final engine = FakeEngine();
  engine.answerers[EngineCalls.thingAdd] = (args) => args['candidate'] != null
      ? {
          'ok': true,
          'id': 'desk_lamp',
          'next': {'step': 'done'},
        }
      : {
          'ok': true,
          'groups': [
            if (access.granted)
              {
                'driver': 'philips_wiz_udp',
                'name': 'WiZ light',
                'category': 'light',
                'candidates': [
                  {
                    'id': 'desk_lamp',
                    'name': 'Desk lamp',
                    'driver': 'philips_wiz_udp',
                    'host': '192.168.1.40',
                  },
                ],
              },
          ],
          'methods': ['udp_broadcast', 'mdns'],
          'manual': const [],
          if (!access.granted) 'needsLocalNetwork': true,
        };
  engine.answers['device.list'] = {'ok': true, 'devices': const []};
  return engine;
}

Finder _key(String k) => find.byKey(ValueKey(k));

int _looks(FakeEngine engine) => engine
    .callsOf(EngineCalls.thingAdd)
    .where((c) => c.$2['candidate'] == null)
    .length;

Future<void> _allow(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: _key('local-network-prompt'),
      matching: find.byType(TextButton),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('the local network prompt', () {
    testWidgets('Add says what is missing, asks for it, and looks again once '
        'it is granted', (tester) async {
      final access = _Access(granted: false);
      final engine = _engine(access);
      await pumpScreen(
        tester,
        engine,
        const AddPage(),
        overrides: [phoneAccessProvider.overrideWithValue(access)],
      );
      expect(_key('local-network-prompt'), findsOneWidget);
      expect(find.text(LocalNetworkPrompt.text), findsOneWidget);
      expect(find.text('Allow local network access'), findsOneWidget);
      expect(_key('candidate-0'), findsNothing);
      final before = _looks(engine);

      await _allow(tester);
      expect(access.asked, ['localNetwork']);
      expect(_looks(engine), before + 1, reason: 'it looked again');
      expect(_key('local-network-prompt'), findsNothing);
      expect(_key('candidate-0'), findsOneWidget);
    });

    testWidgets('a refused question turns the button into Open settings', (
      tester,
    ) async {
      final access = _Access(granted: false, answer: false);
      await pumpScreen(
        tester,
        _engine(access),
        const AddPage(),
        overrides: [phoneAccessProvider.overrideWithValue(access)],
      );
      await _allow(tester);
      expect(find.text('Open settings'), findsOneWidget);
      await _allow(tester);
      expect(access.asked, ['localNetwork', 'settings']);
      expect(_key('local-network-prompt'), findsOneWidget);
    });

    testWidgets('the engine saying the look was refused shows the prompt '
        'where the phone cannot say (iOS)', (tester) async {
      final access = _Access(granted: false);
      final engine = _engine(access);
      await pumpScreen(
        tester,
        engine,
        const AddPage(),
        overrides: [phoneAccessProvider.overrideWithValue(_Unknown(access))],
      );
      expect(_key('local-network-prompt'), findsOneWidget);
    });

    testWidgets('where the phone cannot ask (iOS), the button opens the '
        'system settings at once', (tester) async {
      final access = _Access(granted: false);
      final phone = _Unknown(access);
      await pumpScreen(
        tester,
        _engine(access),
        const AddPage(),
        overrides: [phoneAccessProvider.overrideWithValue(phone)],
      );
      expect(find.text('Open settings'), findsOneWidget);
      await _allow(tester);
      expect(phone.asked, ['settings']);
    });

    testWidgets('the setup device step shows it, and a grant made in the '
        'system settings looks again when the person comes back', (
      tester,
    ) async {
      final access = _Access(granted: false);
      final engine = _engine(access);
      await pumpScreen(
        tester,
        engine,
        const HomeSetupPage(start: SetupStep.device),
        overrides: [phoneAccessProvider.overrideWithValue(access)],
      );
      expect(_key('setup-device'), findsOneWidget);
      expect(_key('local-network-prompt'), findsOneWidget);
      expect(_key('setup-found'), findsNothing);
      final before = _looks(engine);

      // Away to the system settings, granted there, and back.
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      access.granted = true;
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(_looks(engine), before + 1, reason: 'it looked again');
      expect(_key('local-network-prompt'), findsNothing);
      expect(_key('setup-found'), findsOneWidget);
    });

    testWidgets('nothing shows once access is there', (tester) async {
      final access = _Access(granted: true);
      await pumpScreen(
        tester,
        _engine(access),
        const AddPage(),
        overrides: [phoneAccessProvider.overrideWithValue(access)],
      );
      expect(_key('local-network-prompt'), findsNothing);
    });
  });

  test('a command refused for want of local network access says what to '
      'do, without the address', () {
    final text = plainError(
      'needs_local_network',
      'the phone does not allow Omni Den on the local network, so nothing '
          'reached 10.0.2.2:38899',
    );
    expect(text, contains('local network access'));
    expect(text, isNot(contains('10.0.2.2')));
  });

  testWidgets('Finish on a device added from Add leaves Add, so Back goes '
      'where Add was opened from', (tester) async {
    final access = _Access(granted: true);
    final engine = _engine(access);
    engine.answers['device.list'] = {
      'ok': true,
      'devices': [FakeEngine.lamp()],
    };
    await pumpScreen(
      tester,
      engine,
      Builder(
        builder: (context) => Scaffold(
          key: const ValueKey('start-page'),
          body: Center(
            child: TextButton(
              key: const ValueKey('open-add'),
              onPressed: () => openAddThing(context),
              child: const Text('Add'),
            ),
          ),
        ),
      ),
      overrides: [phoneAccessProvider.overrideWithValue(access)],
    );
    await tester.tap(_key('open-add'));
    await tester.pumpAndSettle();
    await tester.tap(_key('candidate-add-0'));
    await tester.pumpAndSettle();
    await tester.tap(_key('setup-close'));
    await tester.pumpAndSettle();
    expect(find.byType(DeviceRoute), findsOneWidget);
    expect(openAddRoute, isNull, reason: 'Add is closed');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DeviceRoute), findsNothing);
    expect(find.byType(AddPage), findsNothing);
    expect(_key('start-page'), findsOneWidget);
  });

  testWidgets('the Tuya cloud page closed while its engine call fails does '
      'not touch its state after it is gone', (tester) async {
    final engine = FakeEngine()
      ..delay = const Duration(seconds: 1)
      ..throwOn.add(TuyaCloudCalls.status);
    await pumpScreen(tester, engine, const TuyaCloudPage(), settle: false);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}

/// A phone that cannot say whether local network access is granted, as on
/// iOS: only the engine's refusal tells.
class _Unknown extends _Access {
  _Unknown(_Access inner) : super(granted: inner.granted);

  @override
  Future<PhoneAccessState> read() async => const PhoneAccessState();
}
