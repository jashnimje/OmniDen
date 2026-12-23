import 'engine_calls.dart' show Json;

/// How far one tap on Step runs.
const stepDuration = Duration(milliseconds: 1);

/// The calls every simulator screen sends, with their argument shapes, so
/// a change in shape is made here only. Each follows the engine's handler
/// of the same name in `maker/session/session_commands.dart`, and
/// `omni session` sends the same. A session's events come back on the
/// engine's events as `session.event`, one envelope per event.
abstract final class SessionCalls {
  /// `{circuit | id | lesson, hex?, sketch?, target?, note?, label?,
  /// frames?, pins?, parts?}`: opens a session, paused, and answers with
  /// `{session: {id, target, fidelity, runsOn, state, ...}}`.
  static const open = 'session.open';

  /// `{}`: the open sessions.
  static const list = 'session.list';

  /// Each takes `{session}`.
  static const run = 'session.run';
  static const pause = 'session.pause';
  static const reset = 'session.reset';
  static const stop = 'session.stop';
  static const close = 'session.close';

  /// `{session, by?, count?}`: one millisecond of simulated time by
  /// default.
  static const step = 'session.step';

  /// `{session, part, action, name?, value?}`: `press` and `release` work
  /// a button, `set` turns a knob or sets a sensor's value.
  static const input = 'session.input';

  /// `{session, part, name, value}`: a part's property while it runs.
  static const prop = 'session.prop';

  /// `{session, text, newline?}`: typed on the serial monitor.
  static const serialWrite = 'session.serial.write';

  /// `{session, action, ...}`: the Network tool's browser, broker and
  /// phone.
  static const net = 'session.net';

  /// `{session, frames?, pins?, parts?}`: what the screen takes.
  static const watch = 'session.watch';

  /// `{session, value?, measure?}`: how fast it runs, or how fast it can.
  static const speed = 'session.speed';

  /// The frames a second a simulator screen asks for.
  static const screenFrames = 30;

  static Json openArgs({
    required String circuit,
    String? hex,
    String? sketch,
    String? note,
    int frames = screenFrames,
  }) => {
    'circuit': circuit,
    'hex': ?hex,
    'sketch': ?sketch,
    'note': ?note,
    'frames': frames,
    // Every frame carries every part, so part events would say it twice.
    'parts': false,
  };

  static Json stepArgs() => {'by': 'ms', 'count': stepDuration.inMilliseconds};

  /// One instruction of the compiled program, on the chip model.
  static Json stepInstructionArgs() => {'by': 'instruction', 'count': 1};

  /// A control as the screen works it: a button's `pressed` is a press or
  /// a release, anything else is set.
  static Json inputArgs(String part, String name, Object? value) =>
      name == 'pressed' && value is bool
      ? {'part': part, 'action': value ? 'press' : 'release'}
      : {'part': part, 'action': 'set', 'name': name, 'value': value};

  static Json propArgs(String part, String name, Object? value) => {
    'part': part,
    'name': name,
    'value': value,
  };

  static Json serialArgs(String text) => {'text': text};

  static Json fetchArgs(String url) => {'action': 'fetch', 'url': url};

  static Json publishArgs(String topic, String payload) => {
    'action': 'publish',
    'topic': topic,
    'payload': payload,
  };

  static Json bleArgs(bool connect) => {
    'action': connect ? 'connect' : 'disconnect',
  };

  static Json bleWriteArgs(String characteristic, String value) => {
    'action': 'write',
    'characteristic': characteristic,
    'value': value,
  };

  static Json watchArgs(List<int> pins) => {'pins': pins};

  static Json speedArgs(double value) => {'value': value};

  static Json measureArgs() => {'measure': true};
}
