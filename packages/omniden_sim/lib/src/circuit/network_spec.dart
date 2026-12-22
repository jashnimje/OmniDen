/// The `network` key of a circuit: the simulated Wi-Fi a board on the
/// interpreter sees, the MQTT broker and the web servers on it.
library;

import 'circuit.dart';

/// An access point the board can join.
class WifiSpec {
  const WifiSpec(this.ssid, {this.password = '', this.rssi = -55});

  final String ssid;

  /// Empty for an open network.
  final String password;
  final int rssi;

  Map<String, Object?> toJson() => {
    'ssid': ssid,
    if (password.isNotEmpty) 'password': password,
    if (rssi != -55) 'rssi': rssi,
  };
}

/// The MQTT broker on the simulated network.
class MqttSpec {
  const MqttSpec({
    this.host = 'broker.local',
    this.port = 1883,
    this.user,
    this.password,
  });

  /// The name or address the board connects to.
  final String host;
  final int port;

  /// When set, the broker refuses any other user and password.
  final String? user;
  final String? password;

  Map<String, Object?> toJson() => {
    'host': host,
    if (port != 1883) 'port': port,
    'user': ?user,
    'password': ?password,
  };
}

/// One answer of a simulated web server the board can fetch from.
class HttpSpec {
  const HttpSpec(
    this.url, {
    this.method = 'GET',
    this.status = 200,
    this.body = '',
    this.contentType = 'text/plain',
  });

  final String url;
  final String method;
  final int status;
  final String body;
  final String contentType;

  Map<String, Object?> toJson() => {
    'url': url,
    if (method != 'GET') 'method': method,
    if (status != 200) 'status': status,
    'body': body,
    if (contentType != 'text/plain') 'content_type': contentType,
  };
}

/// A computer on the network sending the board a new sketch over the air,
/// to its ArduinoOTA listener.
class OtaSpec {
  const OtaSpec({this.atMs = 5000, this.size = 262144, this.password = ''});

  /// When it sends, in milliseconds from power-on.
  final int atMs;

  /// The new sketch's size in bytes.
  final int size;

  /// The password it gives, which the sketch's setPassword must match.
  final String password;

  Map<String, Object?> toJson() => {
    'at_ms': atMs,
    'size': size,
    if (password.isNotEmpty) 'password': password,
  };
}

/// The whole simulated network of a circuit.
class NetworkSpec {
  const NetworkSpec({
    this.wifi = const [],
    this.saved,
    this.mqtt,
    this.http = const [],
    this.joinMs = 1500,
    this.ota,
  });

  /// The update a computer sends, if any.
  final OtaSpec? ota;

  final List<WifiSpec> wifi;

  /// The SSID the board already remembers, as an ESP32 keeps its last
  /// network in flash. `WiFi.begin()` with no name and WiFiManager join it.
  final String? saved;
  final MqttSpec? mqtt;
  final List<HttpSpec> http;

  /// How long joining takes, in milliseconds.
  final int joinMs;

  Map<String, Object?> toJson() => {
    if (wifi.isNotEmpty) 'wifi': [for (final w in wifi) w.toJson()],
    'saved': ?saved,
    if (mqtt != null) 'mqtt': mqtt!.toJson(),
    if (http.isNotEmpty) 'http': [for (final h in http) h.toJson()],
    if (joinMs != 1500) 'join_ms': joinMs,
    if (ota != null) 'ota': ota!.toJson(),
  };
}

/// Reads the `network` key, adding what is wrong to [issues].
NetworkSpec? readNetworkSpec(Object? raw, List<CircuitIssue> issues) {
  void err(String p, String m) =>
      issues.add(CircuitIssue(IssueLevel.error, p, m));
  void warn(String p, String m) =>
      issues.add(CircuitIssue(IssueLevel.warning, p, m));
  if (raw == null) return null;
  if (raw is! Map) {
    err('network', '"network" is a map with wifi, mqtt and http.');
    return null;
  }
  for (final k in raw.keys) {
    if (!const {
      'wifi',
      'saved',
      'mqtt',
      'http',
      'join_ms',
      'ota',
    }.contains(k)) {
      warn('network.$k', 'Unknown key "$k" is ignored.');
    }
  }
  final wifi = <WifiSpec>[];
  final rawWifi = raw['wifi'] ?? const [];
  if (rawWifi is! List) {
    err('network.wifi', '"wifi" is a list of {ssid, password}.');
  } else {
    for (final (i, w) in rawWifi.indexed) {
      final at = 'network.wifi[$i]';
      if (w is! Map || w['ssid'] is! String || (w['ssid'] as String).isEmpty) {
        err(at, 'An access point has an ssid.');
        continue;
      }
      final pass = w['password'] ?? '';
      if (pass is! String) {
        err('$at.password', 'The password is text.');
        continue;
      }
      if (pass.isNotEmpty && pass.length < 8) {
        err('$at.password', 'A Wi-Fi password has at least 8 characters.');
        continue;
      }
      final rssi = w['rssi'] ?? -55;
      if (rssi is! int || rssi > 0 || rssi < -100) {
        err('$at.rssi', 'rssi is a whole number from -100 to 0 dBm.');
        continue;
      }
      wifi.add(WifiSpec(w['ssid'] as String, password: pass, rssi: rssi));
    }
  }
  final saved = raw['saved'];
  if (saved != null &&
      (saved is! String || !wifi.any((w) => w.ssid == saved))) {
    err('network.saved', 'saved names one of the wifi networks.');
  }
  MqttSpec? mqtt;
  final m = raw['mqtt'];
  if (m != null) {
    if (m is! Map) {
      err('network.mqtt', '"mqtt" is a map with host and port.');
    } else {
      final host = m['host'] ?? 'broker.local';
      final port = m['port'] ?? 1883;
      final user = m['user'], pass = m['password'];
      if (host is! String || host.isEmpty) {
        err('network.mqtt.host', 'The host is text.');
      } else if (port is! int || port < 1 || port > 65535) {
        err('network.mqtt.port', 'The port is from 1 to 65535.');
      } else if ((user != null && user is! String) ||
          (pass != null && pass is! String)) {
        err('network.mqtt', 'user and password are text.');
      } else {
        mqtt = MqttSpec(
          host: host,
          port: port,
          user: user as String?,
          password: pass as String?,
        );
      }
    }
  }
  final http = <HttpSpec>[];
  final rawHttp = raw['http'] ?? const [];
  if (rawHttp is! List) {
    err('network.http', '"http" is a list of {url, status, body}.');
  } else {
    for (final (i, h) in rawHttp.indexed) {
      final at = 'network.http[$i]';
      if (h is! Map || h['url'] is! String || Uri.tryParse(h['url']) == null) {
        err(at, 'A web answer has a url, such as http://weather.local/now.');
        continue;
      }
      final status = h['status'] ?? 200;
      final method = h['method'] ?? 'GET';
      final body = h['body'] ?? '';
      final type = h['content_type'] ?? 'text/plain';
      if (status is! int || status < 100 || status > 599) {
        err('$at.status', 'status is an HTTP status, 100 to 599.');
      } else if (method is! String || body is! String || type is! String) {
        err(at, 'method, body and content_type are text.');
      } else {
        http.add(
          HttpSpec(
            h['url'] as String,
            method: method.toUpperCase(),
            status: status,
            body: body,
            contentType: type,
          ),
        );
      }
    }
  }
  OtaSpec? ota;
  final o = raw['ota'];
  if (o != null) {
    final at = o is Map ? o['at_ms'] ?? 5000 : null;
    final size = o is Map ? o['size'] ?? 262144 : null;
    final pass = o is Map ? o['password'] ?? '' : null;
    if (at is! int || at < 0 || size is! int || size < 1 || pass is! String) {
      err(
        'network.ota',
        '"ota" is a map with at_ms, size and password: when a computer sends the board a new sketch.',
      );
    } else {
      ota = OtaSpec(atMs: at, size: size, password: pass);
    }
  }
  final join = raw['join_ms'] ?? 1500;
  if (join is! int || join < 0 || join > 60000) {
    err('network.join_ms', 'join_ms is from 0 to 60000.');
  }
  return NetworkSpec(
    wifi: wifi,
    saved: saved is String ? saved : null,
    mqtt: mqtt,
    http: http,
    joinMs: join is int ? join : 1500,
    ota: ota,
  );
}
