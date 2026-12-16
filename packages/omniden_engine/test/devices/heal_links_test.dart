import 'dart:async';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import 'device_service_test.dart' show FakeChannel, lamp;

/// Address healing follows a device that changed its Wi-Fi address. A
/// board on a USB or Bluetooth cable has no Wi-Fi address to change, and
/// the same board may also announce itself on the Wi-Fi: a timeout over the
/// cable must stay a timeout, never a move to the network.
void main() {
  late InMemoryDeviceStore store;
  late FakeChannel channel;

  DeviceService service(DeviceLocator locator) => DeviceService(
    registry: DriverRegistry.withBuiltIns(),
    store: store,
    channels: {TransportType.omniden: channel},
    locator: locator,
  );

  setUp(() {
    store = InMemoryDeviceStore();
    channel = FakeChannel();
  });

  for (final host in [
    'usb:1-2',
    '/dev/ttyUSB0',
    'COM3',
    'bt:AA:BB:CC:DD:EE:FF',
  ]) {
    test('a board on $host is never moved to a Wi-Fi address', () async {
      await store.put(
        Device(
          id: 'bench',
          name: 'Bench board',
          driverId: 'omniden_board',
          host: host,
          stableId: 'node-1',
        ),
      );
      channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
      var asked = false;
      final s = service((_, _) async {
        asked = true;
        return '192.168.1.80';
      });
      await expectLater(
        s.invoke('bench', 'ir_nec', {'address': 1, 'command': 2}),
        throwsA(isA<TransportTimeoutException>()),
      );
      expect(asked, isFalse);
      expect(channel.requests.map((r) => r.device.host), [host]);
      expect((await store.get('bench'))!.host, host);
    });
  }

  test('a board on the Wi-Fi still follows its new address', () async {
    await store.put(
      const Device(
        id: 'bench',
        name: 'Bench board',
        driverId: 'omniden_board',
        host: '192.168.1.40',
        stableId: 'node-1',
      ),
    );
    channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
    final s = service((_, _) async => '192.168.1.80');
    await s.invoke('bench', 'ir_nec', {'address': 1, 'command': 2});
    expect((await store.get('bench'))!.host, '192.168.1.80');
  });

  group('a quiet store waits for the command on its way', () {
    // A place's inside, written with no state event when a place is
    // edited (ThingsRuntime's quiet merge), while a command to the same
    // device is still on its way and saves the copy it read before.
    Future<(DeviceService, Completer<void>)> held() async {
      await store.put(lamp());
      final gate = Completer<void>();
      channel.outcomes.add((_) async {
        await gate.future;
        return const ChannelReply({'result': 'ok'});
      });
      final s = DeviceService(
        registry: DriverRegistry.withBuiltIns(),
        store: store,
        channels: {TransportType.udp: channel},
      );
      return (s, gate);
    }

    test('beside the queue, the command saves its old copy over the '
        'quiet write', () async {
      final (s, gate) = await held();
      final sent = s.invoke('desk_lamp', 'brightness', {'value': 80});
      await Future<void>.delayed(Duration.zero);
      final before = (await store.get('desk_lamp'))!;
      await store.put(before.copyWith(state: {...before.state, 'note': 1}));
      gate.complete();
      await sent;
      // The lost update a write beside the queue makes.
      expect((await store.get('desk_lamp'))!.state['note'], isNull);
    });

    test('through the queue, both writes are kept', () async {
      final (s, gate) = await held();
      final sent = s.invoke('desk_lamp', 'brightness', {'value': 80});
      await Future<void>.delayed(Duration.zero);
      final quiet = s.storeQuietly(
        'desk_lamp',
        (d) => d?.copyWith(state: {...d.state, 'note': 1}),
      );
      gate.complete();
      await sent;
      await quiet;
      final state = (await store.get('desk_lamp'))!.state;
      expect(state['note'], 1);
      expect(state['dimming'], 80);
    });
  });
}
