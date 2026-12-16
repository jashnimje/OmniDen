// ignore_for_file: file_names
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/add/driver_kinds.dart';

import 'A_harness.dart';

/// Adding by hand on the real engine, one kind at a time: Home's Add, the
/// kind, its first driver, the address and name, then Add. The engine
/// keeps the device, and the guided steps open on what it needs next.
void main() {
  Future<void> openAddByHand(WidgetTester tester) async {
    // An empty home: Devices offers Add with nothing listed yet.
    await openTab(tester, 'Devices');
    await tapKey(tester, 'devices-add-empty');
    await until(tester, byKey('add-page'));
    await tapKey(tester, 'add-more-ways');
  }

  /// The driver a person picks most for each kind.
  const usual = {
    'lights': 'philips_wiz_udp',
    'plugs': 'tuya_plug',
    'tvs': 'android_tv_remote',
    'phones': 'android_phone_adb',
    'speakers': 'sonos_upnp',
    'boards': 'esphome_device',
    'computers': 'linux_host',
    'sensors': 'mqtt_sensor',
    'hubs': 'home_assistant_entity',
  };

  /// A plain value for each setting a by-hand form asks.
  const values = {
    'lightId': '3',
    'entityId': 'light.hall',
    'mac': '00:11:22:33:44:55',
    'statePollSeconds': '30',
    'username': 'pi',
    'deviceId': 'bf0123456789abcdef',
    'stateTopic': 'hall/temp',
    'commandTopic': 'hall/set',
  };

  for (final kind in addKinds) {
    testWidgets('adds a ${kind.title.toLowerCase()} by hand', (tester) async {
      final app = FlowApp();
      await app.open(tester);
      final drivers = [
        for (final d
            in (await app.call(tester, 'driver.list'))['drivers'] as List)
          if (kind.has(Map<String, Object?>.from(d as Map))) d,
      ];
      expect(drivers, isNotEmpty, reason: '${kind.id} has no driver');
      final driver =
          drivers.where((d) => d['id'] == usual[kind.id]).firstOrNull ??
          drivers.first;
      await app.pump(tester);
      await openAddByHand(tester);
      await tapKey(tester, 'add-by-driver');
      await until(tester, byKey('kind-${kind.id}'));
      await tapKey(tester, 'kind-${kind.id}');
      if (byKey('add-form').evaluate().isEmpty) {
        await tapKey(tester, 'driver-${driver['id']}');
      }
      await until(tester, byKey('add-form'));

      Future<void> type(String key, String text) async {
        final field = find.descendant(
          of: byKey(key),
          matching: find.byType(EditableText),
        );
        if (field.evaluate().isEmpty) return;
        await reach(tester, field);
        await tester.enterText(field.first, text);
        await tester.pump();
      }

      // A kind found by looking types its address behind one tap.
      if (byKey('add-host').evaluate().isEmpty &&
          byKey('add-by-ip').evaluate().isNotEmpty) {
        await tapKey(tester, 'add-by-ip');
      }
      await type('add-host', '127.0.0.1');
      await type('add-name', 'Test ${kind.id}');
      for (final e in values.entries) {
        await type('add-setting-${e.key}', e.value);
      }
      await tapKey(tester, 'add-save', rounds: 40);
      await until(
        tester,
        find.byWidgetPredicate(
          (w) =>
              w.key == const ValueKey('guided-steps') ||
              w.key == const ValueKey('add-error'),
        ),
        rounds: 200,
      );
      final error = byKey('add-error');
      expect(
        error,
        findsNothing,
        reason: error.evaluate().isEmpty ? '' : textsUnder('add-error'),
      );
      final list = await app.call(tester, 'device.list');
      final added = [
        for (final d in list['devices'] as List)
          if ((d as Map)['driver'] == driver['id']) d,
      ];
      expect(added, hasLength(1), reason: '${driver['id']}: $list');
      expect(added.single['name'], 'Test ${kind.id}');
      await app.close(tester);
    });
  }
}
