import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/service/foreground_runtime.dart';
import 'package:omniden_app/service/hub_settings.dart' show HomeMode;
import 'package:omniden_app/service/multicast_lock.dart';
import 'package:omniden_app/service/service_engine_client.dart';
import 'package:omniden_app/service/service_power.dart';
import 'package:omniden_app/startup.dart' show Started;

import 'fake_engine.dart';
import 'loopback_link.dart';

const _plugin = MethodChannel('flutter_foreground_task/methods');

/// The plugin's native side: whether the service runs, and each call.
class _Native {
  var running = false;
  final calls = <String>[];
  final failing = <String>{};

  /// Android starts the service itself (after an update, a reboot or a
  /// kill) between the app's running check and its own start.
  var androidStartsFirst = false;

  /// The code the Android side names that refusal by: the exception's
  /// class name, which a release build shrinks (`et` in one).
  var alreadyStartedCode = 'ServiceAlreadyStartedException';

  /// The service stops between the app's running check and its restart.
  var stopsBeforeRestart = false;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_plugin, (call) async {
          calls.add(call.method);
          if (failing.contains(call.method)) {
            throw PlatformException(code: 'broken', message: call.method);
          }
          if (call.method == 'startService' && androidStartsFirst) {
            running = true;
            throw PlatformException(
              code: alreadyStartedCode,
              message: 'The service has already started.',
            );
          }
          if (call.method == 'restartService' && stopsBeforeRestart) {
            running = false;
            throw PlatformException(
              code: 'ServiceNotStartedException',
              message: 'The service is not started.',
            );
          }
          switch (call.method) {
            case 'isRunningService':
              return running;
            case 'startService':
              running = true;
            case 'stopService':
              running = false;
          }
          return null;
        });
  }
}

class _Notice implements ServiceNotice {
  final shown = <(String, String)>[];
  final reasons = <String>[];

  @override
  Future<void> show(
    String title,
    String text,
    List<NotificationButton> buttons,
  ) async => shown.add((title, text));

  @override
  Future<void> notRunning(String reason) async => reasons.add(reason);

  @override
  Future<void> running() async {}
}

/// An engine whose hub.start throws, as a broken link does.
class _ThrowingHub extends FakeEngine {
  var throwing = true;

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    if (command == 'hub.start' && throwing) throw StateError('link down');
    return super.call(command, args);
  }
}

void main() {
  late _Native native;

  setUp(() {
    native = _Native()..install();
    FlutterForegroundTask.skipServiceResponseCheck = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(MulticastLock.channelName),
          (call) async => true,
        );
  });

  tearDown(() {
    for (final c in [_plugin, const MethodChannel(MulticastLock.channelName)]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(c, null);
    }
  });

  group('the service through the plugin', () {
    test('starts once, and a service already up counts as started', () async {
      const control = ForegroundServiceControl();
      expect(await control.isRunning, isFalse);
      await control.start();
      expect(native.calls, contains('startService'));
      expect(await control.isRunning, isTrue);
      // The one from before a reinstall came back: that is the one wanted.
      native.calls.clear();
      await control.start();
      expect(native.calls, isNot(contains('startService')));
    });

    test('a service Android started after an update counts as started, '
        'as its own check answers', () async {
      // After `adb install -r` or an in-app update Android restarts the
      // service on package replace, and the plugin's Android side throws
      // when the app's start lands after it.
      native.androidStartsFirst = true;
      const control = ForegroundServiceControl();
      expect(await control.isRunning, isFalse);
      await control.start();
      expect(native.calls, contains('startService'));
      expect(await control.isRunning, isTrue);
    });

    test('the same in a release build, where the refusal\'s name is '
        'shrunk', () async {
      native
        ..androidStartsFirst = true
        ..alreadyStartedCode = 'et';
      await const ForegroundServiceControl().start();
      expect(await const ForegroundServiceControl().isRunning, isTrue);
    });

    test('Try again starts a service that stopped since the check', () async {
      native
        ..running = true
        ..stopsBeforeRestart = true;
      const control = ForegroundServiceControl();
      await control.restart();
      expect(
        native.calls,
        containsAllInOrder(['restartService', 'startService']),
      );
      expect(await control.isRunning, isTrue);
    });

    test('connects to the service Android started after an update', () async {
      native.androidStartsFirst = true;
      // The engine in the service Android started.
      final link = LoopbackLink();
      link.host.attach(FakeEngine());
      final started = await connectToService(
        control: const ForegroundServiceControl(),
        link: link.uiEnd,
      );
      addTearDown((started.client as ServiceEngineClient).close);
      expect((await started.client.call('device.list'))['ok'], isTrue);
      expect(native.calls, isNot(contains('restartService')));
    });

    test('says why a start failed', () async {
      native.failing.add('startService');
      await expectLater(
        const ForegroundServiceControl().start(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('did not start'),
          ),
        ),
      );
    });

    test('restarts a running service, and refreshes only its notice', () async {
      native.running = true;
      const control = ForegroundServiceControl();
      await control.restart();
      expect(native.calls, contains('restartService'));
      await control.refreshNotification();
      expect(native.calls, contains('updateService'));
      expect(native.calls, isNot(contains('startService')));
      // With no service there is no notice to refresh.
      native.running = false;
      await expectLater(control.refreshNotification(), throwsA(anything));
    });

    test(
      'the data link passes the task\'s strings and sends the UI\'s',
      () async {
        final link = ForegroundTaskLink();
        final got = <String>[];
        final sub = link.incoming.listen(got.add);
        for (final callback in [...FlutterForegroundTask.dataCallbacks]) {
          callback('{"id":1}');
          callback(42);
        }
        await Future<void>.delayed(Duration.zero);
        expect(got, ['{"id":1}']);
        link.send('{"id":2}');
        await Future<void>.delayed(Duration.zero);
        expect(native.calls, contains('sendData'));
        final before = FlutterForegroundTask.dataCallbacks.length;
        await link.close();
        expect(FlutterForegroundTask.dataCallbacks.length, before - 1);
        await sub.cancel();
      },
    );

    test(
      'the notice updates the service, and a failure is only logged',
      () async {
        native.running = true;
        final power = <String>[];
        const powerChannel = MethodChannel(AndroidPowerHands.channelName);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(powerChannel, (call) async {
              power.add(call.method);
              return true;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(powerChannel, null),
        );
        final notice = PluginServiceNotice(
          AndroidPowerHands(channel: powerChannel),
        );
        await notice.show(serviceTitle, serviceText, serviceButtons);
        expect(native.calls, contains('updateService'));
        native.failing.add('updateService');
        await notice.show(notArmedTitle, 'x', serviceButtons);
        await notice.notRunning('Automations did not start');
        await notice.running();
        expect(power, hasLength(2));
      },
    );
  });

  test('the power plan holds the multicast lock for a board on the network '
      'only', () async {
    const powerChannel = MethodChannel(AndroidPowerHands.channelName);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          powerChannel,
          (call) async => call.method == 'exactAlarms' ? true : null,
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(powerChannel, null),
    );
    for (final (host, multicast) in [
      ('192.168.1.20', true),
      ('usb:1a86', false),
    ]) {
      final engine = FakeEngine();
      engine.answers['device.list'] = {
        'ok': true,
        'devices': [
          {'id': 'esp', 'board': true, 'host': host},
          {'id': 'lamp', 'host': '192.168.1.30'},
        ],
      };
      final power = servicePowerFor(engine, null, null);
      await power.start();
      expect(power.held?.multicast, multicast, reason: host);
      await power.stop();
    }
  });

  test('the home mode picks the phone engine or the hub client', () async {
    final opened = <String>[];
    Future<Started> open(String which) async {
      opened.add(which);
      return (client: FakeEngine() as EngineClient, hubError: null);
    }

    for (final mode in HomeMode.values) {
      await openServiceHome(
        mode: () async => mode,
        openPhone: () => open('phone'),
        openHub: () => open('hub'),
      );
    }
    expect(opened, ['phone', 'hub']);
  });

  group('the service task', () {
    test('a hub start that throws is told and tried again', () async {
      final engine = _ThrowingHub();
      final notice = _Notice();
      final handler = OmniTaskHandler(
        open: () async => (client: engine as EngineClient, hubError: 'busy'),
        send: (_) {},
        stopService: () async => null,
        notice: notice,
        retryDelays: const [Duration(milliseconds: 10)],
      );
      await handler.onStart(DateTime.now(), TaskStarter.system);
      expect(handler.trouble, contains('busy'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(handler.trouble, contains('link down'));

      // Stop, then Keep running: the notice goes back to the trouble.
      handler.onNotificationButtonPressed(stopButtonId);
      handler.onNotificationButtonPressed(keepRunningId);
      await Future<void>.delayed(Duration.zero);
      expect(notice.shown.last.$1, notArmedTitle);
      expect(notice.shown.last.$2, contains('tries again by itself'));

      engine.throwing = false;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(handler.trouble, isNull);
      expect(notice.shown.last.$1, serviceTitle);
      handler.onRepeatEvent(DateTime.now());
      await handler.onDestroy(DateTime.now(), true);
    });

    test('the Stop question goes back on its own after a while', () async {
      final notice = _Notice();
      final handler = OmniTaskHandler(
        open: () async =>
            (client: FakeEngine() as EngineClient, hubError: null),
        send: (_) {},
        stopService: () async => null,
        notice: notice,
        confirmFor: const Duration(milliseconds: 10),
      );
      await handler.onStart(DateTime.now(), TaskStarter.system);
      handler.onNotificationButtonPressed(stopButtonId);
      expect(notice.shown.last.$1, stopConfirmTitle);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(notice.shown.last.$1, serviceTitle);
      // Yes stops it, and says who did.
      handler.onNotificationButtonPressed(stopButtonId);
      handler.onNotificationButtonPressed(stopConfirmId);
      expect(notice.reasons.last, stoppedByYou);
      await handler.onDestroy(DateTime.now(), false);
    });
  });
}
