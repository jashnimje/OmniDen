import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/service/apple_widgets.dart';

import 'fake_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(AppleWidgets.channelName);
  late List<MethodCall> native;
  late List<Object?> queued;

  Map<String, Object?> tile(String id, {bool on = false}) => {
    'id': id,
    'name': id,
    'kind': 'light',
    'online': true,
    'on': on,
    'words': on ? 'On' : 'Off',
    'canToggle': true,
    'needsUnlock': id == 'front_door',
  };

  late FakeEngine engine;

  setUp(() {
    native = [];
    queued = [];
    engine = FakeEngine();
    engine.answerers['favourite.tiles'] = (args) => {
      'ok': true,
      'source': args['ids'] == null ? 'favourites' : 'chosen',
      'tiles': args['ids'] == null
          ? [tile('desk_lamp')]
          : [for (final id in args['ids'] as List) tile('$id')],
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          native.add(call);
          if (call.method == 'takePending') {
            final out = [...queued];
            queued.clear();
            return out;
          }
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('writes the favourites and every device for the widgets', () async {
    final widgets = AppleWidgets(engine, resumed: const Stream.empty());
    await widgets.push();
    final written = native.singleWhere((c) => c.method == 'setFavourites');
    final args = written.arguments as Map;
    expect(
      [for (final t in args['favourites'] as List) t['id']],
      ['desk_lamp'],
    );
    expect([for (final t in args['all'] as List) t['id']], ['desk_lamp']);
    expect(
      engine.calls.where((c) => c.$1 == 'favourite.tiles').first.$2,
      isEmpty,
      reason: 'no ids follows Home\'s Favourites',
    );
  });

  test(
    'sends each queued toggle, unlocked only when the system checked it',
    () async {
      queued.addAll([
        {'id': 'desk_lamp', 'on': true},
        {'id': 'front_door', 'on': false, 'authenticated': true},
        {'id': 'hall_lamp'},
        {'name': 'no id'},
      ]);
      final widgets = AppleWidgets(engine, resumed: const Stream.empty());
      await widgets.drain();
      final toggles = [
        for (final c in engine.calls)
          if (c.$1 == 'favourite.toggle') c.$2,
      ];
      expect(toggles, [
        {'id': 'desk_lamp', 'on': true},
        {'id': 'front_door', 'on': false, 'unlocked': true},
        {'id': 'hall_lamp'},
      ]);
      expect(
        native.last.method,
        'setFavourites',
        reason: 'the widgets draw the new states after',
      );
    },
  );

  test('a burst of changes is one write, and a resume drains', () async {
    final resumed = StreamController<void>.broadcast();
    final widgets = AppleWidgets(
      engine,
      resumed: resumed.stream,
      settle: const Duration(milliseconds: 20),
    )..start();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    native.clear();

    engine.eventsOut
      ..add({'event': 'device.stateChanged', 'id': 'desk_lamp'})
      ..add({'event': 'device.changed', 'id': 'desk_lamp'})
      ..add({'event': 'automation.changed', 'id': 'a'});
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(native.where((c) => c.method == 'setFavourites').length, 1);

    queued.add({'id': 'desk_lamp', 'on': true});
    resumed.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(engine.calls.where((c) => c.$1 == 'favourite.toggle').length, 1);

    queued.add({'id': 'desk_lamp', 'on': false});
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          AppleWidgets.channelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('pendingChanged'),
          ),
          (_) {},
        );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(
      engine.calls.where((c) => c.$1 == 'favourite.toggle').length,
      2,
      reason: 'a widget tapped while the app is open is sent at once',
    );

    await widgets.stop();
    native.clear();
    engine.eventsOut.add({'event': 'device.changed', 'id': 'desk_lamp'});
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(native, isEmpty, reason: 'nothing after stop');
    await resumed.close();
  });

  test('a platform with no extension is quiet', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    final widgets = AppleWidgets(engine, resumed: const Stream.empty());
    await expectLater(widgets.drain(), completes);
  });
}
