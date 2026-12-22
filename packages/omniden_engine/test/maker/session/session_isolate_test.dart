import 'dart:async';
import 'dart:isolate';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/maker/session/session_runner.dart';
import 'package:test/test.dart';

/// Ticks on [to] until the isolate it runs on is stopped.
Future<int> _tickForever(SendPort to) async {
  for (var i = 0; ; i++) {
    to.send(i);
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test('work past its time is stopped, not left running', () async {
    final ticks = ReceivePort();
    addTearDown(ticks.close);
    var heard = 0;
    ticks.listen((_) => heard++);
    final send = ticks.sendPort;
    await expectLater(
      runOnSessionIsolate(
        () => _tickForever(send),
        within: const Duration(milliseconds: 200),
        what: 'The ticking',
      ),
      throwsA(
        isA<ApiError>()
            .having((e) => e.type, 'type', 'timeout')
            .having((e) => e.message, 'message', contains('200 ms')),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final afterStop = heard;
    expect(afterStop, greaterThan(0), reason: 'it ran before it was stopped');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(heard, afterStop, reason: 'nothing ticks once it is stopped');
  });

  test('an answer that cannot leave the isolate is an error, not a hang', () {
    expect(
      runOnSessionIsolate<Object>(
        () => ReceivePort(),
        within: const Duration(seconds: 5),
        what: 'The port',
      ),
      throwsA(isNot(isA<TimeoutException>())),
    );
  });

  test('what the work throws comes back as it was thrown', () {
    expect(
      runOnSessionIsolate<int>(
        () => throw ApiError('invalid', 'not Intel HEX'),
        within: const Duration(seconds: 5),
        what: 'The run',
      ),
      throwsA(isA<ApiError>().having((e) => e.type, 'type', 'invalid')),
    );
  });
}
