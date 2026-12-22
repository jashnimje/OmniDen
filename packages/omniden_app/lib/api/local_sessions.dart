import 'dart:async';

import 'package:omniden_engine/omniden_engine.dart';

import 'engine_client.dart';

/// The engine's own session commands, `session.*` and nothing else, in the
/// app's process. By default each session runs on the calling isolate:
/// widget tests use it, where fake time drives the session. With
/// [IsolateSessionRunner.new] as [runner], each runs on an isolate of the
/// app's own, which the frame cost measurement compares with the service.
/// Every call goes through the same handlers the engine registers, so a
/// test sees what the engine would answer.
class LocalSessions implements EngineClient {
  LocalSessions({SessionRunnerFactory runner = LocalSessionRunner.new}) {
    _sessions = SessionCommands(
      emit: (e) {
        if (!_events.isClosed) _events.add(e);
      },
      runner: runner,
    );
  }

  late final SessionCommands _sessions;
  final _events = StreamController<Map<String, Object?>>.broadcast();

  /// Every command sent, in order, for a test to read.
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Stream<Map<String, Object?>> get events => _events.stream;

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    calls.add((command, args));
    final handler = _sessions.commands[command];
    if (handler == null) {
      return {
        'ok': false,
        'error': {
          'type': 'unknown_command',
          'message': 'no command $command here, only session commands',
        },
      };
    }
    try {
      return {'ok': true, ...await handler(args)};
    } on ApiError catch (e) {
      return {'ok': false, 'error': e.toJson()};
    }
  }

  Future<void> close() async {
    await _sessions.closeAll();
    await _events.close();
  }
}
