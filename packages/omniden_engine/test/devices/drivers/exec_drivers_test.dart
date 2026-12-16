import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import 'driver_samples.dart';

/// A host that records each argv and answers as told.
class FakeHost implements HostExecutor {
  final calls = <(List<String>, String?, Duration)>[];
  var exitCode = 0;
  var stderr = '';
  Object? failWith;

  @override
  Future<CommandResult> run(
    List<String> argv, {
    String? stdin,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls.add((argv, stdin, timeout));
    if (failWith != null) throw failWith!;
    return CommandResult(
      exitCode: exitCode,
      stdout: 'done',
      stderr: stderr,
      duration: Duration.zero,
    );
  }
}

/// Every built-in exec driver through the real [ExecChannel] with a fake
/// host: each capability runs as exactly its template's argv, one argument
/// per element, and a failed, slow or unreachable host is the right error.
/// The real SSH executor and host key pinning are in
/// host_exec_channel_test.dart.
void main() {
  final registry = DriverRegistry.withBuiltIns();
  final exec = [
    for (final d in registry.all)
      if (d.transport.type == TransportType.exec) d,
  ];
  late FakeHost host;
  late InMemoryDeviceStore store;
  late DeviceService service;
  var located = 0;

  setUp(() async {
    host = FakeHost();
    store = InMemoryDeviceStore();
    located = 0;
    service = DeviceService(
      registry: registry,
      store: store,
      channels: {TransportType.exec: ExecChannel((_) => host)},
      locator: (_, _) async {
        located++;
        return '192.0.2.99';
      },
    );
  });

  tearDown(() => service.close());

  test('there are 2 exec drivers', () {
    expect(
      exec.map((d) => d.id),
      unorderedEquals(['linux_host', 'macos_host']),
    );
  });

  for (final driver in exec) {
    group(driver.id, () {
      setUp(
        () => store.put(
          Device(
            id: 'it',
            name: 'It',
            driverId: driver.id,
            host: '192.0.2.10',
            stableId: 'aa:bb:cc:dd:ee:ff',
            settings: const {'username': 'pi'},
          ),
        ),
      );

      for (final c in driver.capabilities.where((c) => c.type.hasCommand)) {
        test('${c.id} runs its argv, one argument per element', () async {
          final params = sampleParams(c, withOptional: true);
          await service.invoke('it', c.id, params);
          final (argv, stdin, timeout) = host.calls.single;
          final template = (c.command as List).cast<String>();
          expect(argv, hasLength(template.length));
          for (var i = 0; i < template.length; i++) {
            final t = template[i];
            expect(
              argv[i],
              t.contains('{{')
                  ? t.replaceAll('{{value}}', '${params['value']}')
                  : t,
            );
          }
          expect(stdin, params['stdin']);
          expect(timeout.inMilliseconds, driver.reliability.timeoutMs);
        });

        for (final MapEntry(:key, :value) in c.params.entries) {
          if (value.type != ParamType.string || value.pattern == null) continue;
          test('${c.id}.$key refuses an option or a quote', () async {
            for (final bad in ['-rf', '--help', "it's", r'a\b']) {
              await expectLater(
                service.invoke('it', c.id, {...sampleParams(c), key: bad}),
                throwsA(anyOf(isA<ValidationException>(), isArgumentError)),
                reason: bad,
              );
            }
            expect(host.calls, isEmpty);
          });
        }
      }

      final first = driver.capabilities.firstWhere((c) => c.type.hasCommand);

      test('a non-zero exit fails with the command and its stderr', () async {
        host
          ..exitCode = 3
          ..stderr = 'permission denied';
        await expectLater(
          service.invoke('it', first.id, sampleParams(first)),
          throwsA(
            isA<CommandFailedException>().having(
              (e) => e.message,
              'message',
              allOf(contains('exited 3'), contains('permission denied')),
            ),
          ),
        );
        expect((await store.get('it'))!.state, isEmpty);
      });

      test('a command that does not finish in time fails as one', () async {
        host.failWith = CommandTimeoutException(['x'], Duration.zero);
        await expectLater(
          service.invoke('it', first.id, sampleParams(first)),
          throwsA(isA<CommandTimeoutException>()),
        );
      });

      test('an unreachable host is a timeout, and is never moved', () async {
        host.failWith = TransportTimeoutException('cannot reach it over SSH');
        await expectLater(
          service.invoke('it', first.id, sampleParams(first)),
          throwsA(isA<TransportTimeoutException>()),
        );
        expect(located, 0);
        expect((await store.get('it'))!.host, '192.0.2.10');
      });

      test('a remote host with no username cannot pick an executor', () {
        final pick = hostExecutors(InMemorySecretStore());
        expect(
          () => pick(
            Device(id: 'x', name: 'X', driverId: driver.id, host: '192.0.2.1'),
          ),
          throwsArgumentError,
        );
        expect(
          pick(Device(id: 'x', name: 'X', driverId: driver.id, host: 'local')),
          isA<LocalExecutor>(),
        );
      });
    });
  }
}
