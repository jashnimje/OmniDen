import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/manifest/built_in_drivers.g.dart';
import 'package:test/test.dart';

import '../../media/servers/server_harness.dart' show Answer, FakeServer, Seen;
import 'driver_samples.dart';

/// Every built-in HTTP driver through the real [HttpChannel] against a
/// loopback server: each command arrives as a well-formed request with its
/// secrets where the driver puts them, the state poll reads a real reply,
/// and every way the exchange fails is the right error.
void main() {
  final registry = DriverRegistry.withBuiltIns();
  final http = [
    for (final d in registry.all)
      if (d.transport.type == TransportType.http) d,
  ];
  // The same drivers with a short timeout, so the silent-device cases do
  // not wait out a real driver's seconds.
  final quick = DriverRegistry.withBuiltIns(
    sources: {
      for (final MapEntry(:key, :value) in builtInDriverSources.entries)
        key: jsonEncode({
          ...jsonDecode(value) as Map,
          'reliability': {'timeoutMs': 300, 'retries': 0},
        }),
    },
  );
  late InMemorySecretStore secrets;
  late InMemoryDeviceStore store;
  late DeviceService service;
  late DeviceService quickService;
  late FakeServer server;
  late Answer Function(Seen) route;

  setUp(() async {
    secrets = InMemorySecretStore();
    store = InMemoryDeviceStore();
    final channel = HttpChannel(secrets: secrets);
    service = DeviceService(
      registry: registry,
      store: store,
      channels: {TransportType.http: channel},
    );
    quickService = DeviceService(
      registry: quick,
      store: store,
      channels: {TransportType.http: channel},
    );
    server = await FakeServer.start((s) => route(s));
  });

  tearDown(() async {
    await server.close();
    await service.close();
    await quickService.close();
  });

  test('there are 12 HTTP drivers', () {
    expect(http.map((d) => d.id), hasLength(12));
  });

  for (final driver in http) {
    final options = driver.transport.options;
    final auth = options['auth'] as Map?;
    final basic = options['basicAuth'] as Map?;
    final xml = options['reply'] == 'xml';
    final secretKeys = [
      for (final s in driver.settings)
        if (s.secret) s.key,
    ];
    String secretOf(String key) => 'fixture-$key-7';
    final commands = [
      for (final c in driver.capabilities)
        if (c.type.hasCommand) c,
    ];
    // A media server driver has only sensors, so its poll is what it sends.
    Future<Object?> operate(DeviceService s) => commands.isEmpty
        ? s.refreshState('it')
        : s.invoke('it', commands.first.id, sampleParams(commands.first));

    group(driver.id, () {
      setUp(() async {
        route = (_) => xml
            ? (200, '<?xml version="1.0"?><r><ok>1</ok></r>')
            : (200, {'ok': true});
        for (final key in secretKeys) {
          await secrets.write(deviceSecretKey('it', key), secretOf(key));
        }
        await store.put(
          Device(
            id: 'it',
            name: 'It',
            driverId: driver.id,
            host: InternetAddress.loopbackIPv4.address,
            port: server.port,
            settings: sampleSettings(driver),
          ),
        );
      });

      test('every command arrives as a well-formed request', () async {
        for (final c in commands) {
          server.seen.clear();
          await service.invoke('it', c.id, sampleParams(c));
          final s = server.seen.single;
          final wire = '${s.method} ${s.uri} ${s.body}';
          expect(const {'GET', 'POST', 'PUT', 'DELETE'}, contains(s.method));
          expect(wire, isNot(contains('{{')), reason: c.id);
          expect(wire, isNot(contains(':secret:')), reason: c.id);
          expect(wire, isNot(contains('omnisecret')), reason: c.id);
          if (auth != null) {
            final token = secretOf(auth['secret'] as String);
            expect(
              s.header(auth['header'] as String),
              auth['scheme'] == null ? token : '${auth['scheme']} $token',
              reason: c.id,
            );
          }
          final path = (c.command as Map)['path'] as String;
          for (final m in RegExp(r':secret:(\w+)').allMatches(path)) {
            expect(s.uri.pathSegments, contains(secretOf(m[1]!)));
          }
          if (s.body.isNotEmpty && !xml) {
            expect(() => jsonDecode(s.body), returnsNormally, reason: c.id);
          }
        }
      });

      final poll = driver.statePoll;
      if (poll != null) {
        test('the state poll reads a real reply into state', () async {
          final (body, expected) = _pollReply(driver, xml: xml);
          route = (_) => (200, body);
          final device = await service.refreshState('it');
          for (final MapEntry(:key, :value) in expected.entries) {
            expect(device.state[key], value, reason: key);
          }
          expect(
            server.seen,
            hasLength(1 + ((poll['also'] as List?)?.length ?? 0)),
          );
        });

        test('a poll answered with no JSON or XML keeps the state', () async {
          await service.mergeState('it', {'kept': 1});
          route = (_) => (200, xml ? 'not xml <' : 'not json {');
          final device = await service.refreshState('it');
          expect(device.state['kept'], 1);
        });
      }

      test('an HTTP 500 fails the command with the status', () async {
        route = (_) => (500, xml ? '<r><e>1</e></r>' : {'error': 'boom'});
        await expectLater(
          operate(service),
          throwsA(
            isA<CommandFailedException>().having(
              (e) => e.message,
              'message',
              contains('500'),
            ),
          ),
        );
        expect((await store.get('it'))!.state, isEmpty);
      });

      test('a refused connection is a transport timeout', () async {
        final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = closed.port;
        await closed.close();
        await store.put((await store.get('it'))!.copyWith(port: port));
        await expectLater(
          operate(quickService),
          throwsA(isA<TransportTimeoutException>()),
        );
      });

      test('a device that never answers is a transport timeout', () async {
        final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final held = <Socket>[];
        silent.listen(held.add);
        addTearDown(() async {
          for (final s in held) {
            s.destroy();
          }
          await silent.close();
        });
        await store.put((await store.get('it'))!.copyWith(port: silent.port));
        await expectLater(
          operate(quickService),
          throwsA(isA<TransportTimeoutException>()),
        );
      });

      final pathSecret = commands.any(
        (c) => jsonEncode(c.command).contains(':secret:'),
      );
      if (auth != null || pathSecret) {
        final c = auth != null
            ? null
            : commands.firstWhere(
                (c) => jsonEncode(c.command).contains(':secret:'),
              );
        Future<Object?> send() => c == null
            ? operate(service)
            : service.invoke('it', c.id, sampleParams(c));
        test(
          'a refused secret is a secret rejection, without the secret',
          () async {
            route = (_) => (401, xml ? '<r/>' : {'message': 'unauthorized'});
            await expectLater(
              send(),
              throwsA(
                isA<SecretRejectedException>().having(
                  (e) => e.message,
                  'message',
                  isNot(contains('fixture-')),
                ),
              ),
            );
          },
        );

        test('a missing secret fails before anything is sent', () async {
          await secrets.delete(
            deviceSecretKey(
              'it',
              (auth?['secret'] as String?) ??
                  RegExp(r':secret:(\w+)')
                      .firstMatch(jsonEncode(c!.command))![1]!,
            ),
          );
          await expectLater(send(), throwsA(isA<MissingSecretException>()));
          expect(server.seen, isEmpty);
        });
      }

      if (options['authErrorTypes'] case final List types) {
        test('a list error of an auth type is a secret rejection', () async {
          route = (_) => (
            200,
            [
              {
                'error': {
                  'type': types.first,
                  'address': '/',
                  'description': 'unauthorized user',
                },
              },
            ],
          );
          await expectLater(
            operate(service),
            throwsA(isA<SecretRejectedException>()),
          );
        });
      }

      if (basic != null) {
        final user = basic['defaultUser'] as String;
        final password = secretOf(basic['secret'] as String);
        String expectedBasic(String u) =>
            'Basic ${base64Encode(utf8.encode('$u:$password'))}';

        test('with a password, every command and the poll sign in', () async {
          route = (s) => s.header('authorization') == expectedBasic(user)
              ? (200, {'result': 'OK'})
              : (401, null);
          for (final c in commands) {
            await service.invoke('it', c.id, sampleParams(c));
          }
          if (poll != null) await service.refreshState('it');
          expect(server.seen.map((s) => s.header('authorization')).toSet(), {
            expectedBasic(user),
          });
        });

        test('the user setting replaces the default user', () async {
          await store.put(
            (await store.get('it'))!
                .copyWith(settings: {basic['user'] as String: 'den'}),
          );
          route = (_) => (200, {'result': 'OK'});
          await operate(service);
          expect(
            server.seen.single.header('authorization'),
            expectedBasic('den'),
          );
        });

        test(
          'without a password nothing signs in, and a 401 asks for one',
          () async {
            await secrets.delete(
              deviceSecretKey('it', basic['secret'] as String),
            );
            route = (_) => (401, null);
            await expectLater(
              operate(service),
              throwsA(isA<MissingSecretException>()),
            );
            expect(server.seen.single.header('authorization'), isNull);
          },
        );

        test('a wrong password is a secret rejection, without it', () async {
          route = (_) => (401, null);
          await expectLater(
            operate(service),
            throwsA(
              isA<SecretRejectedException>().having(
                (e) => e.message,
                'message',
                isNot(contains(password)),
              ),
            ),
          );
        });
      }
    });
  }
}

/// A reply body holding a sample value under every key the driver's poll
/// reads, placed where each of its reads looks, and the state expected
/// from it. An XML driver gets flat leaf elements.
(Object, Map<String, Object?>) _pollReply(
  DriverManifest driver, {
  required bool xml,
}) {
  final values = <String, Object?>{};
  for (final c in driver.capabilities) {
    final key = stateKeyOf(c.stateJsonPath);
    if (key == null || values.containsKey(key)) continue;
    values[key] =
        c.onOff?.$1 ??
        switch (c.type) {
          CapabilityType.toggle when xml => 1,
          CapabilityType.toggle => true,
          CapabilityType.sensor when c.values.isNotEmpty => c.values.first,
          CapabilityType.sensor ||
          CapabilityType.textCommand when xml => 'sample',
          _ => 42,
        };
  }
  final expected = {...values};
  for (final c in driver.capabilities) {
    final key = stateKeyOf(c.stateJsonPath);
    if (c.onOff != null && key != null) {
      expected[key] = c.fromDevice(expected[key]);
    }
  }
  if (xml) {
    return (
      '<?xml version="1.0"?><r>'
          '${[for (final MapEntry(:key, :value) in values.entries) '<$key>$value</$key>'].join()}'
          '</r>',
      expected,
    );
  }
  final poll = driver.statePoll!;
  final body = <String, Object?>{};
  for (final path in [
    poll['jsonPath'] as String?,
    for (final extra in (poll['also'] as List?) ?? const [])
      (extra as Map)['jsonPath'] as String?,
  ]) {
    body.addAll(wrapAt(path, values)!);
  }
  return (body, expected);
}
