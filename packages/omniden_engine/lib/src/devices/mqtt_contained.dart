import 'dart:async';
import 'dart:io';

import 'package:mqtt_client/mqtt_server_client.dart';

/// How a [connectContained] attempt ended: the client, and what stopped it
/// connecting, or null when it connected.
typedef MqttAttempt = ({MqttServerClient client, Object? failure});

/// Makes a client with [make] and connects it, inside a zone of its own.
///
/// When a broker resets the connection (during CONNECT, or later during a
/// SUBSCRIBE or a PUBLISH), the MQTT client leaves the socket's error with
/// no handler, and it would reach the engine's top level. Every socket the
/// client opens, the first and each reconnect, is opened from this zone,
/// so those errors land here instead. During the connect one ends the
/// attempt at once as its failure. After it, the client has already seen
/// the drop and reconnects on its own. An error that is not about the
/// network is passed on as it was.
Future<MqttAttempt> connectContained(
  MqttServerClient Function() make,
  String? username,
  String? password,
) {
  final outer = Zone.current;
  final done = Completer<MqttAttempt>();
  MqttServerClient? client;
  runZonedGuarded(
    () {
      final made = client = make();
      unawaited(
        made
            .connect(username, password)
            .then<void>(
              (_) => _settle(done, made, null),
              onError: (Object e) => _settle(done, made, e),
            ),
      );
    },
    (error, stack) {
      if (error is! IOException) {
        outer.handleUncaughtError(error, stack);
        return;
      }
      final made = client;
      if (made != null && !done.isCompleted) {
        done.complete((client: made, failure: error));
      }
    },
  );
  return done.future;
}

/// Ends the attempt with [failure], unless a socket error ended it first.
/// Then the client's own retries were still going: they stop here.
void _settle(
  Completer<MqttAttempt> done,
  MqttServerClient client,
  Object? failure,
) {
  if (done.isCompleted) {
    client.disconnect();
    return;
  }
  done.complete((client: client, failure: failure));
}

/// The socket error codes of a connection reset and a refused connection,
/// on macOS and iOS, Linux and Android, and Windows.
const _reset = {54, 104, 10054};
const _refused = {61, 111, 10061};

/// [failure] in plain words, for the message a failed connect gives: what
/// the broker did, never the socket's error text.
String mqttFailureWords(Object failure) => switch (failure) {
  SocketException(:final osError?) when _reset.contains(osError.errorCode) =>
    'it cut the connection off while connecting',
  SocketException(:final osError?) when _refused.contains(osError.errorCode) =>
    'nothing answered on that port',
  IOException() => 'the connection failed',
  _ => '$failure',
};
