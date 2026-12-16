import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/engine_client.dart';
import 'notifier.dart';

/// Runs a program with no shell. Tests pass a fake.
typedef NoticeRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

Future<ProcessResult> _runProcess(String executable, List<String> arguments) =>
    Process.run(executable, arguments);

/// Notifications on a Linux desktop, through `notify-send`, while the app
/// runs. A question shows its answers as notification actions and waits
/// for one, which goes to the engine as `ask.answer`. One that needs typed
/// words says to open the app. With no `notify-send` on the computer,
/// nothing shows and the app's own screens still have every question.
class LinuxNotices {
  LinuxNotices(this._engine, {NoticeRunner? run}) : _run = run ?? _runProcess;

  final EngineClient _engine;
  final NoticeRunner _run;

  static const program = 'notify-send';
  static const appName = 'Omni Den';

  /// Words and links go to `notify-send` as separate arguments after `--`,
  /// so no text an automation sends can become an option.
  Future<void> post({
    required String channel,
    required int id,
    required String title,
    String? body,
    String? link,
  }) async {
    await _send([
      '--app-name=$appName',
      '--category=$channel',
      '--',
      title,
      ?body,
    ]);
  }

  Future<void> ask(AskNotice ask) async {
    final answers = [...ask.actions, ...ask.chooser];
    if (ask.reply || answers.isEmpty) {
      await _send([
        '--app-name=$appName',
        '--urgency=critical',
        '--',
        ask.title,
        [?ask.body, 'Open Omni Den to answer'].join('. '),
      ]);
      return;
    }
    // Waiting for the pick holds no other notice up.
    unawaited(_waitForAnswer(ask, answers));
  }

  Future<void> _waitForAnswer(AskNotice ask, List<String> answers) async {
    // notify-send prints the name of the action picked, here its index.
    final result = await _send([
      '--app-name=$appName',
      '--urgency=critical',
      '--wait',
      for (final (i, a) in answers.indexed) '--action=$i=$a',
      '--',
      ask.title,
      ?ask.body,
    ]);
    final picked = int.tryParse('${result?.stdout ?? ''}'.trim());
    if (picked == null || picked < 0 || picked >= answers.length) return;
    final reply = await _engine.call('ask.answer', {
      'askId': ask.askId,
      'answer': answers[picked],
    });
    if (reply['ok'] != true) {
      debugPrint('Omni Den answer not taken: ${reply['error']}');
    }
  }

  /// `notify-send` cannot take a notification back, so a closed question
  /// stays until it is dismissed. Its answer is then refused by the engine.
  Future<void> cancel(int id) async {}

  Future<ProcessResult?> _send(List<String> args) async {
    try {
      return await _run(program, args);
    } on ProcessException {
      return null;
    }
  }
}
