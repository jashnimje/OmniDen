import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/engine_client.dart';
import 'notifier.dart';

/// The answers people give to an automation's question on its notification,
/// on iOS and macOS: the native side of omniden/notify calls `answer` with
/// `{askId, answer}` when an action or the reply box is used, and this sends
/// it to the engine (or the hub) as `ask.answer`. On Android the answer goes
/// straight from the notification to the engine's socket instead.
class NotifyAnswers {
  NotifyAnswers(this._engine, {MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(AutomationNotifier.channelName);

  final EngineClient _engine;
  final MethodChannel _channel;

  void start() => _channel.setMethodCallHandler(_handle);

  Future<void> stop() async => _channel.setMethodCallHandler(null);

  Future<Object?> _handle(MethodCall call) async {
    if (call.method != 'answer') return null;
    final args = call.arguments;
    if (args is! Map) return false;
    final askId = args['askId'];
    final answer = args['answer'];
    if (askId is! String || answer is! String) return false;
    final result = await _engine.call('ask.answer', {
      'askId': askId,
      'answer': answer,
    });
    if (result['ok'] != true) {
      debugPrint('Omni Den answer not taken: ${result['error']}');
    }
    return result['ok'] == true;
  }
}
