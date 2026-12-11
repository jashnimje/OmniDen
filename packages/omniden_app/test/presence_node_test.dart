import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_calls.dart' show DeviceView;
import 'package:omniden_app/service/ble_beacon.dart';
import 'package:omniden_app/service/notifier.dart';
import 'package:omniden_app/service/permissions.dart';
import 'package:omniden_app/ui/devices/device_text.dart';

import 'service_fake_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('stateLine formats omniden_presence states clearly', () {
    DeviceView view(Map<String, Object?> state) => DeviceView({
      'id': 'room_presence_1',
      'name': 'Room Presence',
      'driver': 'omniden_presence',
      'online': true,
      'state': state,
      'capabilities': const [],
    });

    expect(
      stateLine(view({'alarm': true, 'mode': 'ARMED_AWAY'})),
      'Intruder alarm',
    );
    expect(
      stateLine(view({'alarm': false, 'mode': 'ARMED_AWAY'})),
      'Armed away',
    );
    expect(
      stateLine(
        view({'alarm': false, 'mode': 'AUTO_PRESENCE', 'occupied': true}),
      ),
      'Occupied',
    );
    expect(
      stateLine(
        view({'alarm': false, 'mode': 'AUTO_PRESENCE', 'occupied': false}),
      ),
      'Empty',
    );
    expect(stateLine(view(const {})), 'Not read yet');
  });

  test(
    'AutomationNotifier posts high-priority alert on intruder_alert',
    () async {
      final engine = ServiceFakeEngine();
      final posted = <(String, String, String?)>[];
      final notifier = AutomationNotifier(
        engine,
        post:
            ({
              required channel,
              required id,
              required title,
              body,
              link,
            }) async {
              posted.add((channel, title, link));
            },
      );
      await notifier.start();

      engine.eventsOut.add({
        'event': 'thing.event',
        'thing': 'room_presence_1',
        'key': 'intruder_alert',
        'payload': const {'alarm': true},
      });
      await pumpEventQueue();
      await notifier.stop();

      expect(posted, [
        (
          securityAlertsChannel,
          'Intruder alert!',
          'omniden://open/device/room_presence_1',
        ),
      ]);
    },
  );

  test('BleBeacon reads status and asks permission before enabling', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(
      const MethodChannel(Permissions.channelName),
      (call) async {
        calls.add(call);
        return true;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel(BleBeacon.channelName),
      (call) async {
        calls.add(call);
        return {
          'enabled': call.method == 'setEnabled'
              ? (call.arguments as Map)['enabled']
              : false,
          'allowed': true,
          'supported': true,
          'bluetoothOn': true,
          'advertising':
              call.method == 'setEnabled' &&
              (call.arguments as Map)['enabled'] == true,
        };
      },
    );

    const beacon = BleBeacon();
    final initial = await beacon.status();
    expect(initial?.enabled, isFalse);

    final enabled = await beacon.setEnabled(true);
    expect(enabled?.enabled, isTrue);
    expect(enabled?.advertising, isTrue);
    expect(calls.map((c) => c.method), [
      'status',
      'bluetoothAdvertise',
      'setEnabled',
    ]);

    messenger.setMockMethodCallHandler(
      const MethodChannel(Permissions.channelName),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel(BleBeacon.channelName),
      null,
    );
  });
}
