import 'dart:convert';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import 'driver_samples.dart';

/// Every built-in driver, every capability, through [DeviceService] with a
/// recording channel per transport. Each command is rendered and checked
/// the way its real channel checks it before sending (an ADB op parsed, a
/// TV command parsed by its protocol, an exec argv quoted for SSH), so a
/// manifest that cannot send one of its own commands fails here. The wire
/// itself is covered per transport in the sibling files and the channel
/// tests.
void main() {
  final registry = DriverRegistry.withBuiltIns();
  final files = driverFiles();
  late InMemoryDeviceStore store;
  late Map<TransportType, RecordingChannel> channels;
  late DeviceService service;

  setUp(() {
    store = InMemoryDeviceStore();
    channels = {for (final t in TransportType.values) t: RecordingChannel(t)};
    service = DeviceService(
      registry: registry,
      store: store,
      channels: channels,
    );
  });

  tearDown(() => service.close());

  test('every file in drivers/ is a built-in, and there are 35', () {
    expect(files.keys.toSet(), {for (final d in registry.all) d.id});
    expect(files, hasLength(35));
  });

  test('the wire check refuses what each real channel refuses', () {
    ChannelRequest request(String transport, Object command) {
      final manifest = DriverManifest.parse({
        'schemaVersion': 1,
        'id': 'probe',
        'name': 'Probe',
        'category': 'test',
        'transport': {
          'type': transport,
          if (transport == 'websocket') 'protocol': 'webos',
        },
        'capabilities': [
          {'id': 'go', 'type': 'action', 'command': command},
        ],
      });
      return ChannelRequest(
        device: const Device(id: 'p', name: 'P', driverId: 'probe', host: 'h'),
        manifest: manifest,
        command: command,
        context: const TemplateContext(),
      );
    }

    expect(
      () => wireFor(TransportType.adb, request('adb', {'op': 'bogus'})),
      throwsA(isA<ValidationException>()),
    );
    expect(
      () => wireFor(
        TransportType.websocket,
        request('websocket', {'uri': 'http://not-ssap'}),
      ),
      throwsA(anything),
    );
    expect(
      () => wireFor(TransportType.exec, request('exec', [r'echo', r'a\b'])),
      throwsArgumentError,
    );
    expect(
      () => wireFor(
        TransportType.http,
        request('http', {'path': '/{{state.gone}}'}),
      ),
      throwsA(isA<TemplateException>()),
    );
    expect(
      () => wireFor(
        TransportType.atvremote,
        request('atvremote', {'op': 'key', 'key': 'not_a_key'}),
      ),
      throwsArgumentError,
    );
  });

  for (final base in registry.all) {
    group(base.id, () {
      late Device device;
      late DriverManifest manifest;
      late RecordingChannel channel;

      setUp(() async {
        device = Device(
          id: 'it',
          name: 'It',
          driverId: base.id,
          host: '192.0.2.10',
          settings: sampleSettings(base),
        );
        await store.put(device);
        manifest = manifestFor(registry, device)!;
        channel = channels[base.transport.type]!;
      });

      test('names a transport the engine has a channel for', () {
        expect(base.transport.type.isSupported, isTrue);
        expect(base.capabilities, isNotEmpty);
        expect(
          manifest.capabilities.map((c) => c.id),
          containsAll([for (final c in base.capabilities) c.id]),
        );
      });

      for (final c in base.capabilities.where((c) => c.type.hasCommand)) {
        test('${c.id} renders, sends and records state', () async {
          final cap = manifest.capability(c.id)!;
          for (final withOptional in [false, true]) {
            final params = sampleParams(cap, withOptional: withOptional);
            expect(
              params.values,
              everyElement(isNotNull),
              reason:
                  'no sample string fits a pattern of ${c.id}: add one to '
                  'driver_samples.dart',
            );
            channel.sent.clear();
            final result = await service.invoke('it', c.id, params);
            final (request, wire) = channel.sent.single;
            expect(request.manifest.id, base.id);
            expect(request.device.id, 'it');
            expect(jsonEncode(wire), isNot(contains('{{')));
            final key = stateKeyOf(cap.stateJsonPath);
            final value = cap.validateParams(params)['value'];
            if (key != null && value != null && !cap.asksForZero(params)) {
              expect(result.device.state[key], value);
            }
            expect(result.device.lastSeen, isNotNull);
          }
        });

        if (c.params.isNotEmpty) {
          test(
            '${c.id} refuses a wrong or unknown param before sending',
            () async {
              final cap = manifest.capability(c.id)!;
              for (final MapEntry(:key, :value) in cap.params.entries) {
                await expectLater(
                  service.invoke('it', c.id, {
                    ...sampleParams(cap),
                    key: wrongValue(value),
                  }),
                  throwsA(isA<ValidationException>()),
                  reason: key,
                );
              }
              await expectLater(
                service.invoke('it', c.id, {
                  ...sampleParams(cap),
                  'not_a_param': 1,
                }),
                throwsA(isA<ValidationException>()),
              );
              expect(channel.sent, isEmpty);
            },
          );
        }

        if (c.type == CapabilityType.toggle &&
            stateKeyOf(c.stateJsonPath) != null &&
            c.params.keys.every((k) => k == 'value')) {
          test('${c.id} toggles from the state it holds', () async {
            final key = stateKeyOf(c.stateJsonPath)!;
            await service.mergeState('it', {key: true});
            final off = await service.toggle('it', c.id);
            expect(off.device.state[key], isFalse);
            final on = await service.toggle('it', c.id);
            expect(on.device.state[key], isTrue);
            expect(channel.sent, hasLength(2));
          });
        }
      }

      for (final c in base.capabilities.where((c) => !c.type.hasCommand)) {
        test('${c.id} is a ${c.type.wireName} and takes no command', () async {
          await expectLater(
            service.invoke('it', c.id, const {}),
            throwsA(isA<ArgumentError>()),
          );
          expect(channel.sent, isEmpty);
        });
      }

      final first = base.capabilities
          .where((c) => c.type.hasCommand)
          .firstOrNull;
      if (first != null) {
        test(
          'a timeout from the device fails the command and keeps state',
          () async {
            await service.mergeState('it', {'kept': 1});
            final before = await store.get('it');
            channel.failWith = TransportTimeoutException(
              'no reply',
              mayHaveMoved: false,
            );
            await expectLater(
              service.invoke('it', first.id, sampleParams(first)),
              throwsA(isA<TransportTimeoutException>()),
            );
            final after = await store.get('it');
            expect(after!.state, before!.state);
            expect(after.lastSeen, before.lastSeen);
          },
        );

        test(
          'a refusal from the device fails the command and keeps state',
          () async {
            channel.failWith = CommandFailedException('refused');
            await expectLater(
              service.invoke('it', first.id, sampleParams(first)),
              throwsA(isA<CommandFailedException>()),
            );
            expect((await store.get('it'))!.state, isEmpty);
          },
        );
      }

      test('an unknown capability is reported, and nothing is sent', () async {
        await expectLater(
          service.invoke('it', 'not_a_capability', const {}),
          throwsA(isA<DeviceNotFoundException>()),
        );
        expect(channel.sent, isEmpty);
      });

      final poll = base.statePoll;
      if (poll != null && poll['command'] != null) {
        final (reply, expected) = _sampleState(base);
        test('the state poll renders and reads every state key back', () async {
          channel.reply = (request) {
            final reads = [
              (poll['command'], poll['jsonPath'] as String?),
              for (final extra in (poll['also'] as List?) ?? const [])
                ((extra as Map)['command'], extra['jsonPath'] as String?),
            ];
            final path = reads
                .where((r) => identical(r.$1, request.command))
                .first
                .$2;
            final wrapped = wrapAt(path, reply);
            if (wrapped == null) fail('cannot build a reply at $path');
            return wrapped;
          };
          final polled = await service.refreshState('it');
          expect(
            channel.sent,
            hasLength(1 + ((poll['also'] as List?)?.length ?? 0)),
          );
          for (final (_, wire) in channel.sent) {
            expect(jsonEncode(wire), isNot(contains('{{')));
          }
          for (final MapEntry(:key, :value) in expected.entries) {
            expect(polled.state[key], value, reason: key);
          }
          expect(polled.lastSeen, isNotNull);
        });

        if (expected.isNotEmpty) {
          test(
            'a poll reply with none of its keys is not this device',
            () async {
              await service.mergeState('it', {expected.keys.first: 'before'});
              channel.reply = (_) => {'unrelated': 1};
              final polled = await service.refreshState('it');
              expect(polled.state, {expected.keys.first: 'before'});
            },
          );
        }

        test('a poll that times out keeps the state it had', () async {
          await service.mergeState('it', {'kept': 1});
          channel.failWith = TransportTimeoutException(
            'no reply',
            mayHaveMoved: false,
          );
          await expectLater(
            service.refreshState('it'),
            throwsA(isA<TransportTimeoutException>()),
          );
          expect((await store.get('it'))!.state, {'kept': 1});
        });
      } else {
        test('without a state poll, refreshState says so', () async {
          await expectLater(
            service.refreshState('it'),
            throwsA(isA<DeviceNotFoundException>()),
          );
        });
      }

      final push = base.statePush;
      if (push != null &&
          (push['jsonPath'] != null || push['method'] != null)) {
        final (inner, expected) = _sampleState(base);
        test('a pushed state packet is merged into state', () async {
          final message = {
            ...?wrapAt(push['jsonPath'] as String?, inner),
            'method': ?push['method'],
          };
          final pushed = await service.applyPush('it', message);
          for (final MapEntry(:key, :value) in expected.entries) {
            expect(pushed!.state[key], value, reason: key);
          }
          if (push['method'] != null) {
            expect(
              await service.applyPush('it', {...message, 'method': 'other'}),
              isNull,
            );
          }
        });
      }
    });
  }
}

/// A state object holding a sample value under every top-level key a
/// capability of [manifest] reads, and the state the engine should keep
/// from it (a toggle's device words read back as true).
(Map<String, Object?>, Map<String, Object?>) _sampleState(
  DriverManifest manifest,
) {
  final reply = <String, Object?>{};
  for (final c in manifest.capabilities) {
    final key = stateKeyOf(c.stateJsonPath);
    if (key == null || reply.containsKey(key)) continue;
    reply[key] =
        c.onOff?.$1 ??
        switch (c.type) {
          CapabilityType.toggle => true,
          CapabilityType.level || CapabilityType.colorTemp => 42,
          CapabilityType.sensor when c.values.isNotEmpty => c.values.first,
          _ => 'sample',
        };
  }
  final expected = {...reply};
  for (final c in manifest.capabilities) {
    final key = stateKeyOf(c.stateJsonPath);
    if (c.onOff != null && key != null) {
      expected[key] = c.fromDevice(expected[key]);
    }
  }
  return (reply, expected);
}
