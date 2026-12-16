/// What differs about running the hub on each computer: launchd on macOS,
/// a user service on Linux, and no hub on Windows itself.
library;

import 'dart:io';

import 'package:args/command_runner.dart';

import 'hub_cli.dart';

/// The Linux user service that keeps the hub running.
const linuxHubUnit = 'omniden-hub.service';

/// The Linux user service and timer that write the daily backup.
const linuxBackupUnit = 'omniden-backup.service';
const linuxBackupTimer = 'omniden-backup.timer';

/// Why `omni hub` cannot serve on [os], or null when it can. The hub's
/// control sockets are Unix domain sockets, which Dart offers only on
/// Linux, macOS and Android, and the hub opens no network port instead.
String? hubServeRefusal([String? os]) {
  final system = os ?? Platform.operatingSystem;
  if (system == 'macos' || system == 'linux') return null;
  if (system == 'windows') {
    return 'the hub serves its control socket as a Unix domain socket, which '
        'Dart does not offer on Windows, and it opens no network port '
        'instead. Run the Linux omni hub inside the Linux subsystem for '
        'Windows, or on another computer';
  }
  return 'the hub runs on macOS and Linux, not on $system';
}

/// One argument on a unit's `ExecStart` line: in double quotes, with the
/// characters the service manager treats specially escaped.
String unitArgument(String arg) {
  final escaped = arg
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll(r'$', r'$$')
      .replaceAll('%', '%%');
  return '"$escaped"';
}

String _execLine(List<String> argv) => argv.map(unitArgument).join(' ');

/// The unit files `omni hub install` writes on Linux, by file name: the hub
/// kept running and restarted when it stops, and the backup at 03:30 each
/// day, caught up after a night the computer was off. [hubArgv] and
/// [backupArgv] start `omni`; [logDir] holds the two logs.
Map<String, String> linuxHubUnits({
  required List<String> hubArgv,
  required List<String> backupArgv,
  required String logDir,
}) => {
  linuxHubUnit:
      '# Written by omni hub install. Keeps the Omni Den hub running.\n'
      '[Unit]\n'
      'Description=Omni Den hub\n'
      'After=network-online.target\n'
      'Wants=network-online.target\n'
      '\n'
      '[Service]\n'
      'ExecStart=${_execLine(hubArgv)}\n'
      'Restart=always\n'
      'RestartSec=10\n'
      'StandardOutput=append:${unitPath('$logDir/hub.log')}\n'
      'StandardError=append:${unitPath('$logDir/hub.log')}\n'
      '\n'
      '[Install]\n'
      'WantedBy=default.target\n',
  linuxBackupUnit:
      '# Written by omni hub install. The daily backup of the hub\'s home.\n'
      '[Unit]\n'
      'Description=Omni Den hub backup\n'
      '\n'
      '[Service]\n'
      'Type=oneshot\n'
      'ExecStart=${_execLine(backupArgv)}\n'
      'StandardOutput=append:${unitPath('$logDir/backup.log')}\n'
      'StandardError=append:${unitPath('$logDir/backup.log')}\n',
  linuxBackupTimer:
      '# Written by omni hub install. Runs the backup every day at 03:30.\n'
      '[Unit]\n'
      'Description=Omni Den hub backup, daily\n'
      '\n'
      '[Timer]\n'
      'OnCalendar=*-*-* 03:30:00\n'
      'Persistent=true\n'
      '\n'
      '[Install]\n'
      'WantedBy=timers.target\n',
};

/// A path in a unit setting that takes no quotes, with `%` escaped.
String unitPath(String path) => path.replaceAll('%', '%%');

/// The commands that load the Linux units and start them now.
const linuxInstallCommands = [
  ['systemctl', '--user', 'daemon-reload'],
  ['systemctl', '--user', 'enable', '--now', linuxHubUnit, linuxBackupTimer],
];

/// The command that restarts the hub after `omni hub update`.
const linuxRestartCommand = ['systemctl', '--user', 'restart', linuxHubUnit];

/// The step `omni hub install` prints on Linux, since a user service stops
/// at logout unless the user lingers.
String linuxLingerStep(String user) =>
    'So the hub runs with nobody logged in and starts after a power cut, '
    'run once: loginctl enable-linger $user';

/// `omni hub install` on Linux: writes the units, makes the log and backup
/// folders, loads the units and starts the hub, or with [dryRun] only says
/// what it would do.
Future<void> installLinuxHub(
  HubEnvironment env,
  StringSink out, {
  required List<String> omniArgv,
  required String binary,
  required bool dryRun,
  required String usage,
}) async {
  final units = linuxHubUnits(
    hubArgv: [...omniArgv, 'hub', '--quiet'],
    backupArgv: [
      ...omniArgv,
      'hub',
      'backup',
      '--dir',
      env.backupDir,
      '--keep',
      '$defaultBackupKeep',
    ],
    logDir: env.logDir,
  );
  final files = {
    for (final MapEntry(:key, :value) in units.entries)
      '${env.userUnits}/$key': value,
  };
  final user = env.environment['USER'] ?? '<you>';
  if (dryRun) {
    for (final MapEntry(:key, :value) in files.entries) {
      out
        ..writeln('Would write $key:')
        ..writeln(value);
    }
    out.writeln('Would make ${env.logDir} and ${env.backupDir}, then run:');
    for (final c in linuxInstallCommands) {
      out.writeln('  ${c.join(' ')}');
    }
    out.writeln(linuxLingerStep(user));
    return;
  }
  if (!File(binary).existsSync()) {
    throw UsageException(
      'there is no omni at $binary. Copy it there first, or pass --binary',
      usage,
    );
  }
  for (final dir in [env.userUnits, env.logDir]) {
    await Directory(dir).create(recursive: true);
  }
  await privateBackupDir(Directory(env.backupDir));
  for (final MapEntry(:key, :value) in files.entries) {
    await File(key).writeAsString(value, flush: true);
  }
  for (final c in linuxInstallCommands) {
    final r = await env.run(c.first, c.sublist(1));
    if (r.exitCode != 0) {
      throw FileSystemException(
        '${c.join(' ')} failed: ${'${r.stderr}'.trim()}',
        env.userUnits,
      );
    }
  }
  for (final key in files.keys) {
    out.writeln('Wrote $key');
  }
  out
    ..writeln('The hub runs now, and starts again when you log in.')
    ..writeln(linuxLingerStep(user));
}
