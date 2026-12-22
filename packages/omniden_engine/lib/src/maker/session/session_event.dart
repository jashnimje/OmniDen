/// The one envelope every session event travels in on the engine's event
/// stream, and its kinds.
library;

/// The event name of the envelope:
/// `{event: session.event, session, seq, t, kind, data}`. `t` is simulated
/// nanoseconds on a simulator target. `seq` counts up by one per session, so
/// a client sees a gap.
const sessionEventName = 'session.event';

/// What a session event carries.
abstract final class SessionKind {
  /// `{state, why?, epoch}`: the new lifecycle state and why it changed.
  static const state = 'state';

  /// `{gpio, pin, times, levels}`: a watched pin's level changes, levels 1,
  /// 0 or -1 for floating.
  static const pin = 'pin';

  /// `{part, kind, state}`: a part's drawable state (an LED's current, the
  /// LCD's characters).
  static const part = 'part';

  /// `{port, text}`: text on a serial port.
  static const serial = 'serial';

  /// `{network}`: the simulated network after a Wi-Fi join, an MQTT
  /// message, a page fetch or a BLE write.
  static const net = 'net';

  /// A wiring or run problem, with its parts, its one-line physics and its
  /// lesson, as `Problem.toJson` writes it.
  static const problem = 'problem';

  /// `{want, ok, got}`: a check line passing or failing.
  static const check = 'check';

  /// A coalesced snapshot for a screen: time, speed achieved, parts, net
  /// voltages and pins. Sent only at the rate a subscriber asked for.
  static const frame = 'frame';

  /// `{type, message}`: anything that ended a command or the session, in
  /// the engine's error shape.
  static const error = 'error';

  static const all = [
    state,
    pin,
    part,
    serial,
    net,
    problem,
    check,
    frame,
    error,
  ];
}

/// One event before it is put in its envelope: what the session's runner
/// sends across from its isolate.
Map<String, Object?> sessionOut(
  String kind,
  int t,
  Map<String, Object?> data,
) => {'kind': kind, 't': t, 'data': data};

/// The envelope for event [out] of session [session], number [seq].
Map<String, Object?> sessionEnvelope(
  String session,
  int seq,
  Map<String, Object?> out,
) => {
  'event': sessionEventName,
  'session': session,
  'seq': seq,
  't': out['t'],
  'kind': out['kind'],
  'data': out['data'],
};
