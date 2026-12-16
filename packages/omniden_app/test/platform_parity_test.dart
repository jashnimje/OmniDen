import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/nfc/nfc.dart';
import 'package:omniden_app/service/hub_engine_client.dart';
import 'package:omniden_app/service/hub_flash.dart';
import 'package:omniden_app/service/hub_settings.dart';
import 'package:omniden_app/service/in_app_runtime.dart';
import 'package:omniden_app/service/linux_notices.dart';
import 'package:omniden_app/service/notifier.dart';
import 'package:omniden_app/service/notify_answers.dart';
import 'package:omniden_app/startup.dart';
import 'package:omniden_app/state/device_features.dart';
import 'package:omniden_engine/omniden_engine.dart';

import 'fake_engine.dart';
import 'fake_hub.dart';

const _settings = HubSettings(
  host: 'hub.local',
  user: 'alex',
  phone: 'ios_phone',
  hostKey: 'ssh-ed25519 SHA256:abc',
);

class _Part implements RuntimePart {
  var stopped = 0;

  @override
  Future<void> stop() async => stopped++;
}

class _Client implements EngineClient {
  _Client(this.name);

  final String name;
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    calls.add((command, args));
    return {'ok': true};
  }

  @override
  Stream<Map<String, Object?>> get events => const Stream.empty();
}

/// A reader that counts the sessions the adapter opens.
class _Manager implements NfcManager {
  var sessions = 0;

  @override
  Future<NfcAvailability> checkAvailability() async => NfcAvailability.enabled;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startSession({
    required Set<NfcPollingOption> pollingOptions,
    required void Function(NfcTag tag) onDiscovered,
    String? alertMessageIos,
    bool invalidateAfterFirstReadIos = true,
    void Function(NfcReaderSessionErrorIos)? onSessionErrorIos,
    bool noPlatformSoundsAndroid = false,
  }) async {
    sessions++;
    options = pollingOptions;
  }

  Set<NfcPollingOption>? options;

  @override
  Future<void> stopSession({
    String? alertMessageIos,
    String? errorMessageIos,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Device features follow the engine\'s platform matrix', () {
    bool native(String id, AppPlatform p) =>
        parityFeature(id)[p].kind == PathKind.native;
    bool works(String id, AppPlatform p) => parityFeature(id)[p].works;

    for (final p in AppPlatform.values) {
      test(p.label, () {
        final f = DeviceFeatures.forPlatform(p);
        expect(f.nfc, native('nfc_tags', p), reason: 'NFC');
        expect(f.shake, native('trigger_shake', p), reason: 'shake');
        expect(f.hubMode, native('hub_client', p), reason: 'hub mode');
        expect(f.usbBoards, native('serial_monitor', p), reason: 'USB boards');
        expect(
          f.backgroundService,
          native('runs_closed', p),
          reason: 'background service',
        );
        expect(f.phoneThing, native('phone_actions', p), reason: 'phone thing');
        // In hub mode the hub's boards are this device's too, wherever
        // the matrix says the hub is the path.
        final hub = DeviceFeatures.forPlatform(p, hub: true);
        expect(hub.usbBoards, works('serial_monitor', p));
      });
    }

    test('the device the tests run on is one the app is built for', () {
      expect(
        AppPlatform.fromOperatingSystem(Platform.operatingSystem),
        isNotNull,
      );
    });
  });

  group('The in-app runtime', () {
    test('opens the engine on this device, or the hub, by the saved mode, '
        'and stops its parts first when it opens again', () async {
      var mode = HomeMode.phone;
      final parts = <_Part>[];
      final runtime = InAppRuntime(
        platform: AppPlatform.ios,
        mode: () async => mode,
        openPhone: () async => (client: _Client('phone'), hubError: null),
        openHub: () async => (client: _Client('hub'), hubError: null),
        parts: (started, {required hub}) {
          final part = _Part();
          parts.add(part);
          return [part];
        },
      );
      final first = await runtime.open();
      expect((first.client as _Client).name, 'phone');
      expect(runtime.hubMode, isFalse);
      expect(runtime.features.usbBoards, isFalse);
      expect(runtime.features.nfc, isTrue);

      mode = HomeMode.hub;
      final restarted = expectLater(runtime.restarts, emits(null));
      await runtime.restart();
      await restarted;
      expect(parts.single.stopped, 1);
      final second = await runtime.open();
      expect((second.client as _Client).name, 'hub');
      expect(runtime.hubMode, isTrue);
      expect(runtime.features.usbBoards, isTrue, reason: 'the hub\'s boards');
      await runtime.close();
      expect(parts.last.stopped, 1);
    });

    test('hub mode opens a hub client with no engine on the device', () async {
      final home = await Directory.systemTemp.createTemp('omni_in_app_hub');
      addTearDown(() => home.delete(recursive: true));
      final secrets = InMemorySecretStore();
      final store = HubSettingsStore(secrets);
      await expectLater(
        openInAppHub(store, home: () async => home),
        throwsA(isA<StateError>()),
      );
      await store.save(_settings);
      final hub = FakeHub();
      final started = await openInAppHub(
        store,
        home: () async => home,
        connect: (_) => hub.connect,
      );
      final client = started.client as HubEngineClient;
      addTearDown(client.close);
      // The link opens on its own, without holding up the start.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final list = await client.call('device.list');
      expect(list['ok'], isTrue);
      expect(hub.callsOf('device.list'), isNotEmpty);
      expect(Directory('${home.path}/omniden.db').existsSync(), isFalse);
    });

    test('Linux posts notifications and Windows starts none', () {
      final linux = platformParts(AppPlatform.linux, _Client('x'), hub: false);
      expect(linux, hasLength(1));
      expect(
        platformParts(AppPlatform.windows, _Client('x'), hub: false),
        isEmpty,
      );
    });
  });

  group('Launcher', () {
    testWidgets('opens the home again when the runtime restarts', (
      tester,
    ) async {
      final restarts = StreamController<void>.broadcast();
      addTearDown(restarts.close);
      var starts = 0;
      final engine = FakeEngine();
      await tester.pumpWidget(
        Launcher(
          start: () async {
            starts++;
            return (client: engine as EngineClient, hubError: null);
          },
          restarts: restarts.stream,
        ),
      );
      await tester.pump();
      expect(starts, 1);
      restarts.add(null);
      await tester.pump();
      await tester.pump();
      expect(starts, 2);
    });
  });

  group('Flashing through the hub', () {
    test('a board.flash of files on this device goes as board.write with '
        'their bytes', () async {
      final read = <String>[];
      final flash = await flashForHub(
        {
          'port': '/dev/cu.usbserial-1',
          'chip': 'esp32',
          'images': [
            {'file': '/tmp/app.bin', 'offset': '0x10000'},
          ],
          'erase': true,
        },
        read: (path) async {
          read.add(path);
          return [1, 2, 3];
        },
      );
      expect(read, ['/tmp/app.bin']);
      expect(flash.command, 'board.write');
      expect(flash.args, {
        'port': '/dev/cu.usbserial-1',
        'chip': 'esp32',
        'erase': true,
        'images': [
          {
            'offset': '0x10000',
            'name': 'app.bin',
            'data': base64Encode([1, 2, 3]),
          },
        ],
      });
      final one = await flashForHub({
        'port': 'p',
        'file': '/tmp/fw.hex',
        'offset': 0,
      }, read: (_) async => utf8.encode(':00000001FF'));
      expect((one.args!['images'] as List).single, {
        'offset': 0,
        'name': 'fw.hex',
        'data': base64Encode(utf8.encode(':00000001FF')),
      });
      final missing = await flashForHub({
        'port': 'p',
        'file': '/no/such.bin',
      }, read: (path) => throw FileSystemException('gone', path));
      expect((missing.error!['error'] as Map)['type'], 'not_found');
    });

    test('the hub client sends the bytes, never the path', () async {
      final dir = await Directory.systemTemp.createTemp('omni_hub_flash');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/node.bin')..writeAsBytesSync([9, 9]);
      final hub = FakeHub();
      final client = HubEngineClient(settings: _settings, connect: hub.connect);
      addTearDown(client.close);
      await client.start();
      final r = await client.call('board.flash', {
        'port': '/dev/cu.usbserial-1',
        'file': file.path,
      });
      expect(r['ok'], isTrue);
      expect(hub.callsOf('board.flash'), isEmpty);
      final sent = hub.callsOf('board.write').single.$2;
      expect(jsonEncode(sent), isNot(contains(dir.path)));
      expect(
        ((sent['images'] as List).single as Map)['data'],
        base64Encode([9, 9]),
      );
    });
  });

  group('Notifications on iOS, macOS and Linux', () {
    const channel = MethodChannel(AutomationNotifier.channelName);

    test('an answer from the notification goes to the engine', () async {
      final engine = _Client('e');
      final answers = NotifyAnswers(engine)..start();
      addTearDown(answers.stop);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Future<Object?> deliver(String method, Object? args) async {
        final reply = Completer<Object?>();
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, args),
          ),
          (data) => reply.complete(
            data == null
                ? null
                : const StandardMethodCodec().decodeEnvelope(data),
          ),
        );
        return reply.future;
      }

      expect(await deliver('answer', {'askId': 'a1', 'answer': 'Run'}), isTrue);
      expect(engine.calls.single.$1, 'ask.answer');
      expect(engine.calls.single.$2, {'askId': 'a1', 'answer': 'Run'});
      expect(await deliver('answer', {'askId': 7}), isFalse);
      expect(await deliver('other', null), isNull);
      expect(engine.calls, hasLength(1));
    });

    test('Linux shows notices with notify-send, words after --', () async {
      final runs = <List<String>>[];
      final engine = _Client('e');
      final notices = LinuxNotices(
        engine,
        run: (exe, args) async {
          runs.add([exe, ...args]);
          return ProcessResult(0, 0, args.contains('--wait') ? '1\n' : '', '');
        },
      );
      await notices.post(
        channel: 'automations',
        id: 1,
        title: '--help',
        body: 'Lights on',
      );
      expect(runs.single, [
        'notify-send',
        '--app-name=Omni Den',
        '--category=automations',
        '--',
        '--help',
        'Lights on',
      ]);
      await notices.ask(
        const AskNotice(
          id: 2,
          askId: 'a2',
          title: 'Open the gate?',
          actions: ['Run', 'Not now'],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        runs.last,
        containsAll(['--wait', '--action=0=Run', '--action=1=Not now']),
      );
      expect(engine.calls.single.$1, 'ask.answer');
      expect(engine.calls.single.$2, {'askId': 'a2', 'answer': 'Not now'});
      await notices.ask(
        const AskNotice(id: 3, askId: 'a3', title: 'Name it', reply: true),
      );
      expect(runs.last.last, contains('Open Omni Den to answer'));
      expect(engine.calls, hasLength(1));
    });

    test(
      'a computer with no notify-send shows nothing and does not fail',
      () async {
        final notices = LinuxNotices(
          _Client('e'),
          run: (exe, args) => throw ProcessException(exe, args),
        );
        await notices.post(channel: 'c', id: 1, title: 't');
      },
    );
  });

  group('NFC on iOS', () {
    test('the reader opens only when asked, for the tags iOS allows', () async {
      final manager = _Manager();
      final adapter = IosNfcAdapter(manager);
      final scans = <NfcScan>[];
      await adapter.startReading(scans.add);
      expect(manager.sessions, 0, reason: 'no sheet pops up on its own');
      await adapter.scanNow();
      expect(manager.sessions, 1);
      expect(manager.options, {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
      });
      expect(adapter, isA<OnDemandNfc>());
      expect(PluginNfcAdapter(manager), isNot(isA<OnDemandNfc>()));
    });

    test('a tag UID comes from whichever identifier the tag has', () {
      expect(iosTagUid(mifare: [0x04, 0xa1]), '04A1');
      expect(iosTagUid(iso15693: [0xe0, 1]), 'E001');
      expect(iosTagUid(felica: [1, 2]), '0102');
      expect(iosTagUid(), '');
    });
  });
}
