@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/cli/hub_platform.dart';
import 'package:test/test.dart';

class _Runner {
  final calls = <List<String>>[];
  var fail = false;

  Future<ProcessResult> call(String exe, List<String> args) async {
    calls.add([exe, ...args]);
    if (exe == '/usr/bin/id') return ProcessResult(0, 0, '1000\n', '');
    return ProcessResult(0, fail ? 1 : 0, '', fail ? 'no bus' : '');
  }
}

/// `omni hub install` and `update` on Linux, and the hub on Windows.
void main() {
  late Directory tmp;
  late Directory userHome;
  late _Runner runner;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('omni_hub_linux');
    userHome = Directory('${tmp.path}/u')..createSync();
    runner = _Runner();
  });

  tearDown(() => tmp.delete(recursive: true));

  HubEnvironment linux() => HubEnvironment(
    userHome: userHome.path,
    hostKeyFiles: const [],
    run: runner.call,
    secrets: InMemorySecretStore(),
    environment: const {'USER': 'alex'},
    os: 'linux',
  );

  Future<(int, String, String)> omni(List<String> args) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runOmni(
      args,
      runner: OmniCommandRunner(
        out: out,
        input: const Stream.empty(),
        socketPath: '${tmp.path}/omni.sock',
        hubEnvironment: linux(),
        engineFactory: (h, {tap}) => throw StateError('no engine'),
      ),
      err: err,
    );
    return (code, out.toString(), err.toString());
  }

  test('the hub serves on macOS and Linux, and Windows is told why not', () {
    expect(hubServeRefusal('macos'), isNull);
    expect(hubServeRefusal('linux'), isNull);
    expect(hubServeRefusal('windows'), contains('Unix domain socket'));
    expect(hubServeRefusal('android'), contains('macOS and Linux'));
  });

  test('a unit argument is quoted with its special characters escaped', () {
    expect(
      unitArgument('/home/a/.local/bin/omni'),
      '"/home/a/.local/bin/omni"',
    );
    expect(unitArgument(r'a "b" $c %d \e'), r'"a \"b\" $$c %%d \\e"');
  });

  test('the units keep the hub running and back it up daily', () {
    final units = linuxHubUnits(
      hubArgv: ['/h/omni', 'hub', '--quiet'],
      backupArgv: ['/h/omni', 'hub', 'backup'],
      logDir: '/h/log',
    );
    expect(units.keys, [linuxHubUnit, linuxBackupUnit, linuxBackupTimer]);
    final hub = units[linuxHubUnit]!;
    expect(hub, contains('ExecStart="/h/omni" "hub" "--quiet"\n'));
    expect(hub, contains('Restart=always'));
    expect(hub, contains('StandardOutput=append:/h/log/hub.log'));
    expect(units[linuxBackupUnit], contains('Type=oneshot'));
    expect(units[linuxBackupTimer], contains('OnCalendar=*-*-* 03:30:00'));
    expect(units[linuxBackupTimer], contains('Persistent=true'));
  });

  test(
    'install --dry-run on Linux prints the units and changes nothing',
    () async {
      final (code, out, err) = await omni(['hub', 'install', '--dry-run']);
      expect(code, 0, reason: err);
      expect(
        out,
        contains('${userHome.path}/.config/systemd/user/$linuxHubUnit'),
      );
      expect(out, contains('systemctl --user enable --now'));
      expect(out, contains('loginctl enable-linger alex'));
      expect(out, contains('/etc/ssh/sshd_config.d/omniden.conf'));
      expect(runner.calls, isEmpty);
      expect(Directory('${userHome.path}/.config').existsSync(), isFalse);
    },
  );

  test('install on Linux writes the units and starts them', () async {
    final binary = File('${userHome.path}/.local/bin/omni')
      ..createSync(recursive: true);
    final (code, out, err) = await omni(['hub', 'install']);
    expect(code, 0, reason: '$out $err');
    final units = Directory('${userHome.path}/.config/systemd/user');
    final hub = File('${units.path}/$linuxHubUnit').readAsStringSync();
    expect(hub, contains('ExecStart="${binary.path}" "hub" "--quiet"'));
    expect(
      File('${units.path}/$linuxBackupUnit').readAsStringSync(),
      contains('"--dir" "${userHome.path}/OmniDen/backups"'),
    );
    expect(
      Directory('${userHome.path}/.local/state/omniden').existsSync(),
      isTrue,
    );
    expect(runner.calls, [for (final c in linuxInstallCommands) c]);
    expect(out, contains('loginctl enable-linger alex'));
  });

  test('install on Linux reports a service manager that fails', () async {
    File('${userHome.path}/.local/bin/omni').createSync(recursive: true);
    runner.fail = true;
    final (code, _, err) = await omni(['hub', 'install']);
    expect(code, isNot(0));
    expect(err, contains('daemon-reload failed'));
  });

  test('update on Linux restarts the user service', () async {
    final installed = File('${userHome.path}/.local/bin/omni')
      ..createSync(recursive: true);
    final fresh = File('${tmp.path}/omni-new')..writeAsStringSync('new');
    final (code, out, err) = await omni(['hub', 'update', fresh.path]);
    expect(code, 0, reason: '$out $err');
    expect(installed.readAsStringSync(), 'new');
    expect(runner.calls.last, linuxRestartCommand);
  });
}
