import 'dart:async';
import 'dart:isolate';

import 'api_error.dart';

/// Runs [work] on an isolate of its own, so the engine keeps answering
/// while it computes, and stops it when it takes longer than [within] of
/// real time. [what] names the work in the timeout's words: "The
/// simulation took longer than 5 s".
///
/// What [work] throws comes back as it was thrown, an [ApiError] included.
Future<R> runIsolated<R>(
  FutureOr<R> Function() work, {
  required Duration within,
  required String what,
}) async {
  final port = RawReceivePort();
  final done = Completer<R>();
  port.handler = (Object? message) {
    port.close();
    if (done.isCompleted) return;
    switch (message) {
      case (true, final Object? value):
        done.complete(value as R);
      case (false, final Object error, final StackTrace stack):
        done.completeError(error, stack);
      case [final Object error, final Object? stack]:
        // The isolate died outside [work]: onError sends a list.
        done.completeError(error, StackTrace.fromString('${stack ?? ''}'));
      default:
        done.completeError(ApiError('unavailable', '$what stopped early'));
    }
  };
  final Isolate isolate;
  try {
    isolate = await Isolate.spawn(
      _runAndSend<R>,
      (port.sendPort, work),
      onError: port.sendPort,
      onExit: port.sendPort,
      errorsAreFatal: true,
      debugName: what,
    );
  } catch (_) {
    port.close();
    rethrow;
  }
  final timer = Timer(within, () {
    if (done.isCompleted) return;
    isolate.kill(priority: Isolate.immediate);
    port.close();
    done.completeError(
      ApiError(
        'timeout',
        '$what took longer than ${_seconds(within)} of real time, so it was '
            'stopped. Ask for a shorter run',
      ),
    );
  });
  try {
    return await done.future;
  } finally {
    timer.cancel();
  }
}

Future<void> _runAndSend<R>((SendPort, FutureOr<R> Function()) job) async {
  final (reply, work) = job;
  try {
    final value = await work();
    Isolate.exit(reply, (true, value));
  } catch (e, st) {
    Isolate.exit(reply, (false, e, st));
  }
}

String _seconds(Duration d) => d.inMilliseconds % 1000 == 0
    ? '${d.inSeconds} s'
    : '${d.inMilliseconds} ms';
