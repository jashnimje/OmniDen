/// The simulated network a board on the interpreter sees: access points
/// it joins with DHCP, mDNS names, an MQTT broker, web servers it fetches
/// from, a browser that fetches the board's own pages, and a phone over
/// Bluetooth LE. It implements the interpreter's [SimNetwork].
library;

import 'package:omniden_interp/omniden_interp.dart';

import '../circuit/network_spec.dart';
import 'ble_phone.dart';
import 'browser.dart';
import 'mqtt_broker.dart';

class NetworkWorld implements SimNetwork {
  NetworkWorld(NetworkSpec? spec, {int Function()? nowMs, this.boardIndex = 0})
    : spec = spec ?? const NetworkSpec(),
      _nowMs = nowMs ?? (() => 0) {
    final s = this.spec;
    if (s.saved != null) {
      final w = s.wifi.firstWhere((w) => w.ssid == s.saved);
      _saved = (w.ssid, w.password);
    }
    final m = s.mqtt;
    if (m != null) {
      broker = MqttBroker(
        host: m.host,
        port: m.port,
        user: m.user,
        password: m.password,
      );
    }
    browser = Browser(this);
  }

  final NetworkSpec spec;
  final int Function() _nowMs;

  /// Which board this is, for its MAC and DHCP address.
  final int boardIndex;

  /// The broker, when the circuit has one.
  MqttBroker? broker;
  late final Browser browser;

  @override
  final BlePhone ble = BlePhone();

  /// What happened on the network, for the app and tests.
  final List<String> log = [];

  /// Every request the board made to a web server, as (method, url, status).
  final List<(String, String, int)> requests = [];

  void _note(String line) {
    log.add('${_nowMs()} ms: $line');
    if (log.length > 500) log.removeAt(0);
  }

  // ------------------------------------------------------------ station

  String? _joiningSsid;
  String _joiningPassword = '';
  int _joinAt = 0;
  int _status = WifiStatus.idle;
  (String, String)? _saved;

  /// The network the board joined, or null.
  WifiSpec? joined;

  @override
  (String, String)? get savedNetwork => _saved;

  @override
  void forgetSavedNetwork() => _saved = null;

  /// Keeps [network] as the remembered one, for a board reset: the flash
  /// keeps it, though the circuit's network starts again.
  void remember((String, String)? network) => _saved = network;

  @override
  void wifiBegin(String ssid, String password, int nowMs) {
    if (ssid.isEmpty) {
      final saved = _saved;
      if (saved == null) {
        _status = WifiStatus.noSsid;
        _joiningSsid = null;
        return;
      }
      (ssid, password) = saved;
    }
    _joiningSsid = ssid;
    _joiningPassword = password;
    _joinAt = nowMs + spec.joinMs;
    _status = WifiStatus.disconnected;
    joined = null;
    _note('joining "$ssid"');
  }

  @override
  void wifiDisconnect() {
    if (joined != null) _note('left "${joined!.ssid}"');
    _joiningSsid = null;
    joined = null;
    _status = WifiStatus.disconnected;
    broker?.disconnect();
  }

  @override
  int wifiStatus(int nowMs) {
    final ssid = _joiningSsid;
    if (ssid == null || nowMs < _joinAt) return _status;
    _joiningSsid = null;
    final ap = spec.wifi.where((w) => w.ssid == ssid).firstOrNull;
    if (ap == null) {
      _status = WifiStatus.noSsid;
      _note('no network called "$ssid"');
    } else if (ap.password != _joiningPassword) {
      _status = WifiStatus.connectFailed;
      _note('"$ssid" refused the password');
    } else {
      _status = WifiStatus.connected;
      joined = ap;
      _saved = (ap.ssid, ap.password);
      _note('joined "$ssid" as $localIp');
    }
    return _status;
  }

  bool get wifiConnected => joined != null;

  /// The address DHCP gives: 192.168.1.100 for the first board.
  @override
  String get localIp =>
      joined == null ? '0.0.0.0' : '192.168.1.${100 + boardIndex}';

  @override
  String get macAddress {
    final b = (0x10 + boardIndex).toRadixString(16).toUpperCase();
    return '24:6F:28:4E:6D:$b';
  }

  @override
  int get rssi => joined?.rssi ?? 0;

  @override
  String get ssid => joined?.ssid ?? '';

  @override
  List<SimAccessPoint> scan() => [
    for (final w in spec.wifi)
      SimAccessPoint(w.ssid, rssi: w.rssi, secure: w.password.isNotEmpty),
  ];

  // ------------------------------------------------------ access point

  /// The board's own access point, as (ssid, password), when it runs.
  (String, String)? accessPoint;

  @override
  bool softAp(String ssid, String password) {
    if (ssid.isEmpty || (password.isNotEmpty && password.length < 8)) {
      return false;
    }
    accessPoint = (ssid, password);
    _note('access point "$ssid" up at $softApIp');
    return true;
  }

  @override
  void softApStop() {
    accessPoint = null;
    browser.leaveAccessPoint();
  }

  @override
  String get softApIp => accessPoint == null ? '0.0.0.0' : '192.168.4.1';

  @override
  int get softApStations => browser.onAccessPoint ? 1 : 0;

  // ---------------------------------------------------------------- mDNS

  /// The board's mDNS name, without `.local`.
  String? mdnsName;
  final List<(String, String, int)> services = [];

  @override
  bool mdnsBegin(String host) {
    if (host.isEmpty) return false;
    mdnsName = host.toLowerCase();
    _note('answers $mdnsName.local');
    return true;
  }

  @override
  void mdnsAddService(String service, String protocol, int port) =>
      services.add((service, protocol, port));

  /// Whether [host] is this board, by address or mDNS name.
  bool isBoard(String host) {
    final h = host.toLowerCase();
    if (wifiConnected && h == localIp) return true;
    if (accessPoint != null && h == softApIp) return true;
    final name = mdnsName;
    return name != null &&
        (wifiConnected || accessPoint != null) &&
        h == '$name.local';
  }

  // ---------------------------------------------- HTTP to other servers

  /// The server's answer to [url], or null when nothing serves it.
  HttpSpec? answerFor(String method, String url) {
    String norm(String u) => u.endsWith('/') ? u.substring(0, u.length - 1) : u;
    for (final h in spec.http) {
      if (h.method == method && norm(h.url) == norm(url)) return h;
    }
    return null;
  }

  @override
  SimHttpResponse httpRequest(
    String method,
    String url, {
    Map<String, String> headers = const {},
    String? body,
  }) {
    final h = wifiConnected ? answerFor(method, url) : null;
    final status = h?.status ?? -1;
    requests.add((method, url, status));
    _note('$method $url -> ${h == null ? 'refused' : status}');
    return h == null
        ? const SimHttpResponse(-1)
        : SimHttpResponse(status, h.body);
  }

  // ---------------------------------------------------------------- MQTT

  int _mqttState = -1;

  @override
  bool mqttConnect(
    String host,
    int port,
    String clientId, {
    String? user,
    String? password,
  }) {
    final b = broker;
    if (b == null ||
        !wifiConnected ||
        port != b.port ||
        (host != b.host && host != '192.168.1.2')) {
      _mqttState = -2;
      _note('MQTT to $host:$port failed');
      return false;
    }
    _mqttState = b.connect(clientId, user, password);
    _note('MQTT ${_mqttState == 0 ? 'connected' : 'refused ($_mqttState)'}');
    return _mqttState == 0;
  }

  @override
  void mqttDisconnect() {
    broker?.disconnect();
    _mqttState = -1;
  }

  @override
  bool get mqttConnected =>
      _mqttState == 0 && wifiConnected && broker?.boardClient != null;

  @override
  int get mqttState => mqttConnected || _mqttState != 0 ? _mqttState : -3;

  @override
  bool mqttPublish(String topic, List<int> payload, {bool retained = false}) {
    if (!mqttConnected) return false;
    broker!.fromBoard(topic, payload, retained, _nowMs());
    return true;
  }

  @override
  bool mqttSubscribe(String topic) {
    if (!mqttConnected) return false;
    broker!.subscribe(topic);
    return true;
  }

  @override
  bool mqttUnsubscribe(String topic) => broker?.unsubscribe(topic) ?? false;

  @override
  SimMqttMessage? mqttNextMessage() {
    if (!mqttConnected) return null;
    final m = broker!.nextForBoard();
    return m == null ? null : SimMqttMessage(m.topic, m.payload);
  }

  // ------------------------------------------- the board's web server

  /// The ports the sketch's server listens on.
  final Set<int> listening = {};
  final Map<int, List<SimHttpRequest>> _incoming = {};
  final Map<int, BrowserRequest> _waiting = {};
  int _nextRequest = 1;

  @override
  void serverBegin(int port) {
    listening.add(port);
    _note('web server on port $port');
  }

  @override
  void serverStop(int port) {
    listening.remove(port);
    _incoming.remove(port);
  }

  /// Hands [r] to the sketch's server on [port]. False when nothing
  /// listens there.
  bool deliver(BrowserRequest r, int port) {
    if (!listening.contains(port)) return false;
    final id = _nextRequest++;
    _waiting[id] = r;
    (_incoming[port] ??= []).add(
      SimHttpRequest(
        id: id,
        method: r.method,
        path: r.path,
        args: r.args,
        headers: r.headers,
        body: r.body,
        client: r.client,
      ),
    );
    _note('browser ${r.method} ${r.path}');
    return true;
  }

  @override
  SimHttpRequest? serverNextRequest(int port) {
    final q = _incoming[port];
    if (!listening.contains(port) || q == null || q.isEmpty) return null;
    return q.removeAt(0);
  }

  @override
  void serverRespond(
    int id,
    int status,
    String contentType,
    String body, {
    Map<String, String> headers = const {},
  }) {
    final r = _waiting.remove(id);
    if (r == null) return;
    r.complete(status, contentType, body, headers, _nowMs());
    _note('board answered ${r.path} with $status');
  }

  // ---------------------------------------------------------- TCP client

  final Map<int, _Tcp> _tcp = {};
  int _nextTcp = 1;

  @override
  int tcpConnect(String host, int port) {
    if (!wifiConnected) return -1;
    final serves = spec.http.any((h) {
      final u = Uri.tryParse(h.url);
      return u != null && u.host == host && u.port == port;
    });
    if (!serves) {
      _note('TCP to $host:$port refused');
      return -1;
    }
    final h = _nextTcp++;
    _tcp[h] = _Tcp(host, port);
    return h;
  }

  @override
  void tcpWrite(int handle, List<int> bytes) {
    final t = _tcp[handle];
    if (t == null || !t.open || t.answered) return;
    t.sent.addAll(bytes);
    final text = String.fromCharCodes(t.sent);
    final end = text.indexOf('\r\n\r\n');
    if (end < 0) return;
    final head = text.substring(0, end).split('\r\n');
    final length =
        int.tryParse(
          head
                  .where((l) => l.toLowerCase().startsWith('content-length:'))
                  .firstOrNull
                  ?.substring(15)
                  .trim() ??
              '0',
        ) ??
        0;
    if (text.length - end - 4 < length) return;
    final line = head.first.split(' ');
    final method = line.first;
    final path = line.length > 1 ? line[1] : '/';
    final url = Uri(
      scheme: 'http',
      host: t.host,
      port: t.port == 80 ? null : t.port,
    ).toString();
    final answer = answerFor(method, '$url$path');
    final status = answer?.status ?? 404;
    final body = answer?.body ?? 'Not found';
    requests.add((method, '$url$path', status));
    _note('TCP $method $url$path -> $status');
    t.inbox.addAll(
      ('HTTP/1.1 $status ${status == 200 ? 'OK' : 'Status'}\r\n'
              'Content-Type: ${answer?.contentType ?? 'text/plain'}\r\n'
              'Content-Length: ${body.length}\r\n'
              'Connection: close\r\n\r\n$body')
          .codeUnits,
    );
    t.answered = true;
  }

  @override
  int tcpAvailable(int handle) => _tcp[handle]?.inbox.length ?? 0;

  @override
  List<int> tcpRead(int handle, int max) {
    final t = _tcp[handle];
    if (t == null) return const [];
    final n = max < t.inbox.length ? max : t.inbox.length;
    final out = t.inbox.sublist(0, n);
    t.inbox.removeRange(0, n);
    return out;
  }

  /// The server closes once it has answered and the board read it all.
  @override
  bool tcpConnected(int handle) {
    final t = _tcp[handle];
    if (t == null || !t.open) return false;
    return !t.answered || t.inbox.isNotEmpty;
  }

  @override
  void tcpClose(int handle) => _tcp.remove(handle);

  // ------------------------------------------------- over-the-air updates

  final List<(int, SimOtaUpload)> _uploads = [];

  /// Whether the circuit's update was sent. A board restart keeps it, so
  /// the restart the update causes does not send it again.
  bool updateSent = false;

  /// What the board's update listener did with each upload, oldest first:
  /// `start`, `progress 26214/262144`, `end` or `error`.
  final List<String> otaEvents = [];

  /// A computer on the network sends the board a new sketch of [size]
  /// bytes, to its ArduinoOTA listener on [port] (3232 on the ESP32 family,
  /// 8266 on the ESP8266, 2040 on the Pico W; any port when null).
  void sendUpdate({int size = 262144, String password = '', int? port}) {
    _uploads.add((port ?? -1, SimOtaUpload(size: size, password: password)));
    _note('a computer sends a $size byte update');
  }

  @override
  SimOtaUpload? otaUpload(int port) {
    final o = spec.ota;
    if (o != null && !updateSent && _nowMs() >= o.atMs) {
      updateSent = true;
      sendUpdate(size: o.size, password: o.password);
    }
    if (!wifiConnected) return null;
    final i = _uploads.indexWhere((u) => u.$1 == -1 || u.$1 == port);
    if (i < 0) return null;
    return _uploads.removeAt(i).$2;
  }

  @override
  void otaReport(String event, {int done = 0, int total = 0}) {
    final line = event == 'progress' ? 'progress $done/$total' : event;
    otaEvents.add(line);
    _note(switch (event) {
      'start' => 'update of $total bytes starting',
      'progress' => 'update ${done * 100 ~/ (total == 0 ? 1 : total)}%',
      'end' => 'update in, board restarting',
      _ => 'update refused: wrong password',
    });
  }

  /// What the app shows of the network.
  Map<String, Object?> get state => {
    'wifi': ssid,
    'ip': localIp,
    'status': _status,
    'access_point': accessPoint?.$1,
    'mdns': mdnsName,
    'listening': listening.toList()..sort(),
    'mqtt': mqttConnected,
    'log': log.length > 50 ? log.sublist(log.length - 50) : List.of(log),
    if (otaEvents.isNotEmpty) 'ota': otaEvents.last,
  };
}

extension NetworkView on NetworkWorld {
  /// A number that changes whenever [view] would, cheap enough to check
  /// every frame.
  int get version => Object.hash(
    log.length,
    log.isEmpty ? '' : log.last,
    browser.history.length,
    browser.history.where((r) => r.done).length,
    broker?.log.length,
    broker?.boardClient,
    ble.notifications.length,
    ble.connected,
    ble.advert != null,
    Object.hashAll((ble.state['characteristics']! as Map).values),
  );

  /// Everything a screen shows of the network: the board's Wi-Fi, the
  /// browser's latest pages, the broker's latest messages and the phone's
  /// view of the board's Bluetooth LE radio.
  Map<String, Object?> view({int pages = 10, int messages = 40}) {
    List<T> last<T>(List<T> l, int n) =>
        l.length > n ? l.sublist(l.length - n) : List.of(l);
    final b = broker;
    return {
      ...state,
      'joined': wifiConnected,
      'networks': [for (final w in spec.wifi) w.ssid],
      'pages': [
        for (final r in last(browser.history, pages))
          {...r.toJson(), 'path': r.path},
      ],
      if (b != null)
        'broker': {
          'host': b.host,
          'port': b.port,
          'board': b.boardClient,
          'filters': b.boardFilters.toList()..sort(),
          'messages': [for (final m in last(b.log, messages)) m.toJson()],
        },
      'ble': {
        ...ble.state,
        'notifications': [
          for (final (k, v) in last(ble.notifications, messages))
            {'characteristic': k, 'value': String.fromCharCodes(v)},
        ],
      },
    };
  }
}

class _Tcp {
  _Tcp(this.host, this.port);
  final String host;
  final int port;
  final List<int> sent = [];
  final List<int> inbox = [];
  bool open = true;
  bool answered = false;
}
