/// The simulated MQTT broker: topics with the `+` and `#` wildcards,
/// retained messages, and a lesson side that watches and publishes.
library;

/// One message through the broker.
class BrokerMessage {
  const BrokerMessage(
    this.topic,
    this.payload, {
    required this.from,
    this.retained = false,
    this.timeMs = 0,
  });

  final String topic;
  final List<int> payload;

  /// `board` or `lesson`.
  final String from;
  final bool retained;
  final int timeMs;

  String get text => String.fromCharCodes(payload);

  Map<String, Object?> toJson() => {
    'topic': topic,
    'payload': text,
    'from': from,
    if (retained) 'retained': true,
    'time_ms': timeMs,
  };
}

/// Whether [topic] matches the subscription [filter].
bool topicMatches(String filter, String topic) {
  final f = filter.split('/'), t = topic.split('/');
  for (var i = 0; i < f.length; i++) {
    if (f[i] == '#') return i == f.length - 1;
    if (i >= t.length) return false;
    if (f[i] != '+' && f[i] != t[i]) return false;
  }
  return f.length == t.length;
}

class MqttBroker {
  MqttBroker({
    this.host = 'broker.local',
    this.port = 1883,
    this.user,
    this.password,
  });

  final String host;
  final int port;
  final String? user;
  final String? password;

  /// Every message, oldest first, from the board and the lesson.
  final List<BrokerMessage> log = [];
  final Map<String, BrokerMessage> retained = {};

  /// The board's subscriptions while it is connected.
  final Set<String> boardFilters = {};
  final List<BrokerMessage> _toBoard = [];

  /// The client id of the connected board, or null.
  String? boardClient;

  /// Tells a lesson watcher about every message.
  void Function(BrokerMessage message)? onMessage;

  /// The PubSubClient state for a connect: 0, or 4 for a wrong user or
  /// password, 5 when the broker wants credentials and got none.
  int connect(String clientId, String? user, String? password) {
    if (this.user != null) {
      if (user == null) return 5;
      if (user != this.user || password != this.password) return 4;
    }
    boardClient = clientId;
    return 0;
  }

  void disconnect() {
    boardClient = null;
    boardFilters.clear();
    _toBoard.clear();
  }

  void _route(BrokerMessage m) {
    log.add(m);
    if (m.retained) {
      if (m.payload.isEmpty) {
        retained.remove(m.topic);
      } else {
        retained[m.topic] = m;
      }
    }
    onMessage?.call(m);
    if (m.from != 'board' &&
        boardClient != null &&
        boardFilters.any((f) => topicMatches(f, m.topic))) {
      _toBoard.add(m);
    }
  }

  /// A message the board published.
  void fromBoard(String topic, List<int> payload, bool retain, int timeMs) =>
      _route(
        BrokerMessage(
          topic,
          List.of(payload),
          from: 'board',
          retained: retain,
          timeMs: timeMs,
        ),
      );

  /// A message the lesson (or the app's MQTT panel) publishes.
  void publish(
    String topic,
    String payload, {
    bool retain = false,
    int timeMs = 0,
  }) => _route(
    BrokerMessage(
      topic,
      payload.codeUnits,
      from: 'lesson',
      retained: retain,
      timeMs: timeMs,
    ),
  );

  /// The board subscribes: retained messages on the filter arrive at once.
  void subscribe(String filter) {
    boardFilters.add(filter);
    for (final m in retained.values) {
      if (topicMatches(filter, m.topic)) _toBoard.add(m);
    }
  }

  bool unsubscribe(String filter) => boardFilters.remove(filter);

  BrokerMessage? nextForBoard() =>
      _toBoard.isEmpty ? null : _toBoard.removeAt(0);

  /// The messages the board published on topics matching [filter].
  List<BrokerMessage> fromBoardOn(String filter) => [
    for (final m in log)
      if (m.from == 'board' && topicMatches(filter, m.topic)) m,
  ];
}
