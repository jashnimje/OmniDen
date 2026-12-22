/// A browser on the simulated network that fetches the board's own pages:
/// by its address, its mDNS name, or on its access point.
library;

import 'network_world.dart';

/// One fetch. It is answered once the sketch's `handleClient()` runs the
/// route and sends, in simulated time.
class BrowserRequest {
  BrowserRequest({
    required this.url,
    required this.method,
    required this.path,
    this.args = const {},
    this.headers = const {},
    this.body = '',
    this.client = '192.168.1.20',
    required this.sentMs,
  });

  final String url;
  final String method;
  final String path;
  final Map<String, String> args;
  final Map<String, String> headers;
  final String body;
  final String client;
  final int sentMs;

  /// The HTTP status, -1 when the connection was refused, or null while
  /// it waits.
  int? status;
  String contentType = '';
  String responseBody = '';
  Map<String, String> responseHeaders = const {};
  int? answeredMs;

  bool get done => status != null;

  /// Why it failed, in a line, when it did.
  String? error;

  void complete(
    int status,
    String contentType,
    String body,
    Map<String, String> headers,
    int atMs,
  ) {
    this.status = status;
    this.contentType = contentType;
    responseBody = body;
    responseHeaders = Map.of(headers);
    answeredMs = atMs;
  }

  void refuse(String why, int atMs) {
    status = -1;
    error = why;
    answeredMs = atMs;
  }

  Map<String, Object?> toJson() => {
    'url': url,
    'method': method,
    'status': status,
    if (contentType.isNotEmpty) 'content_type': contentType,
    'body': responseBody,
    'error': ?error,
  };
}

class Browser {
  Browser(this.world);

  final NetworkWorld world;

  /// Every fetch, oldest first.
  final List<BrowserRequest> history = [];

  /// Whether the browser's device joined the board's access point.
  bool onAccessPoint = false;

  void joinAccessPoint() {
    if (world.accessPoint != null) onAccessPoint = true;
  }

  void leaveAccessPoint() => onAccessPoint = false;

  /// Fetches [url] from the board: `http://192.168.1.100/`,
  /// `http://name.local/api`, or a bare path such as `/api/status` for the
  /// board at whichever address it has. [form] is sent as the query of a
  /// GET or the form body of a POST.
  BrowserRequest fetch(
    String url, {
    String method = 'GET',
    Map<String, String> form = const {},
    String body = '',
    int nowMs = 0,
  }) {
    final full = url.startsWith('/') ? 'http://${_boardHost()}$url' : url;
    final uri = Uri.tryParse(full);
    method = method.toUpperCase();
    final r = BrowserRequest(
      url: full,
      method: method,
      path: uri == null || uri.path.isEmpty ? '/' : uri.path,
      args: {...?uri?.queryParameters, ...form},
      headers: {
        'Host': uri?.host ?? '',
        if (method == 'POST' && form.isNotEmpty)
          'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: form.isNotEmpty && method != 'GET'
          ? form.entries
                .map(
                  (e) =>
                      '${Uri.encodeQueryComponent(e.key)}='
                      '${Uri.encodeQueryComponent(e.value)}',
                )
                .join('&')
          : body,
      client: onAccessPoint ? '192.168.4.2' : '192.168.1.20',
      sentMs: nowMs,
    );
    history.add(r);
    if (uri == null || uri.host.isEmpty) {
      r.refuse('That is not a web address.', nowMs);
      return r;
    }
    if (world.accessPoint != null && uri.host == world.softApIp) {
      joinAccessPoint();
    }
    if (!world.isBoard(uri.host)) {
      r.refuse(
        world.wifiConnected || world.accessPoint != null
            ? 'Nothing on the network answers at ${uri.host}.'
            : 'The board is not on the network yet.',
        nowMs,
      );
      return r;
    }
    if (!world.deliver(r, uri.hasPort ? uri.port : 80)) {
      r.refuse('The board is not listening on that port.', nowMs);
    }
    return r;
  }

  String _boardHost() {
    if (world.wifiConnected) return world.localIp;
    if (world.accessPoint != null) return world.softApIp;
    return world.mdnsName == null ? '0.0.0.0' : '${world.mdnsName}.local';
  }
}

/// A page as a browser shows its words: the head and the tags taken out,
/// a line for each block, and the common entities read.
String pageText(String html) {
  var t = html
      .replaceAll(
        RegExp(
          r'<(script|style|head)\b[^>]*>.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      )
      .replaceAll(
        RegExp(
          r'<(br|/p|/div|/h[1-6]|/li|/tr|/title)[^>]*>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '- ')
      .replaceAll(RegExp(r'<[^>]*>'), '');
  for (final MapEntry(:key, :value) in const {
    '&nbsp;': ' ',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&deg;': '°',
    '&amp;': '&',
  }.entries) {
    t = t.replaceAll(key, value);
  }
  return t
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .join('\n');
}

/// The places a page leads to, as (words, address): each link, and each
/// form, which the browser sends with its fields empty.
List<(String, String)> pageLinks(String html) => [
  for (final m in RegExp(
    r'''<a\s[^>]*href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(html))
    (pageText(m.group(2)!).replaceAll('\n', ' '), m.group(1)!),
  for (final m in RegExp(
    r'''<form\s[^>]*action\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).allMatches(html))
    ('Send the form', m.group(1)!),
];
