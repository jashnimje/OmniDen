import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// Runs [src] on [board] for [ms] and returns what it printed, then `!`
/// and the message of the error it stopped with, if any.
String _run(String src, {Board? board, FakeHal? hal, int ms = 100}) {
  board ??= Board.esp32;
  hal ??= FakeHal();
  final r = Sketch.compile(src, board: board).start(hal);
  r.runFor(Duration(milliseconds: ms));
  final out = hal.serialText;
  return r.error == null ? out : '$out!${r.error!.message}';
}

/// A sketch that runs [body] in setup(), after [before], with Serial open.
String _sk(String body, {String before = '', String loop = ''}) =>
    '$before\nvoid setup() {\n  Serial.begin(115200);\n$body\n}\n'
    'void loop() {\n$loop\n}\n';

/// A response the sketch sent, as a list that compares deeply.
List<Object> _resp(FakeNetwork net, int id) {
  final r = net.responses[id]!;
  return [r.$1, r.$2, r.$3, r.$4];
}

SketchError _compileError(String src, {Board? board}) {
  board ??= Board.esp32;
  try {
    Sketch.compile(src, board: board);
  } on SketchError catch (e) {
    return e;
  }
  fail('expected a compile error');
}

const _wifi = '#include <WiFi.h>';
const _server =
    '#include <WiFi.h>\n#include <WebServer.h>\nWebServer server(80);';

void main() {
  group('WiFi as a station', () {
    test('a wrong password fails, the right one joins and is remembered', () {
      final net = FakeNetwork(acceptPassword: 'right');
      final hal = FakeHal(network: net);
      expect(
        _run(
          _sk(
            '  Serial.println(WiFi.localIP());\n'
            '  WiFi.begin("home", "wrong");\n'
            '  Serial.println(WiFi.waitForConnectResult());\n'
            '  WiFi.begin("home", "right");\n'
            '  Serial.println(WiFi.waitForConnectResult(10000));\n'
            '  Serial.println(WiFi.localIP());\n'
            '  Serial.println(WiFi.gatewayIP());\n'
            '  Serial.println(WiFi.subnetMask());\n'
            '  Serial.println(WiFi.dnsIP());\n'
            '  Serial.println(WiFi.SSID());\n'
            '  Serial.println(WiFi.RSSI());',
            before: _wifi,
          ),
          hal: hal,
          ms: 5000,
        ),
        '0.0.0.0\n4\n3\n192.168.1.50\n192.168.1.1\n255.255.255.0\n'
        '192.168.1.1\nhome\n-58\n',
      );
      expect(net.savedNetwork, ('home', 'right'));
    });

    test('begin with no name joins the remembered network', () {
      final net = FakeNetwork()..savedNetwork = ('kept', 'pw');
      expect(
        _run(
          _sk(
            '  WiFi.begin();\n  delay(2000);\n'
            '  Serial.println(WiFi.SSID());\n'
            '  WiFi.disconnect(true, true);\n'
            '  Serial.println(WiFi.isConnected());\n'
            '  Serial.println(WiFi.subnetMask());\n'
            '  Serial.println(WiFi.RSSI());\n'
            '  Serial.println(WiFi.gatewayIP());\n'
            '  WiFi.begin();\n  Serial.println(WiFi.SSID());\n'
            '  Serial.println(WiFi.reconnect());',
            before: _wifi,
          ),
          hal: FakeHal(network: net),
          ms: 3000,
        ),
        'kept\n0\n0.0.0.0\n0\n0.0.0.0\nkept\n1\n',
      );
      expect(net.savedNetwork, isNull);
    });

    test('reconnect with nothing joined yet does nothing', () {
      expect(
        _run(
          _sk(
            '  Serial.println(WiFi.reconnect());\n  WiFi.begin();\n'
            '  Serial.println(WiFi.SSID().length());\n'
            '  Serial.println(WiFi.waitForConnectResult(300));',
            before: _wifi,
          ),
          ms: 1000,
        ),
        '0\n0\n6\n',
      );
    });

    test('a static address, the hostname, the mode and the MAC bytes', () {
      expect(
        _run(
          _sk(
            '  WiFi.mode(WIFI_STA);\n  Serial.println(WiFi.getMode());\n'
            '  WiFi.setHostname("den");\n'
            '  Serial.println(WiFi.getHostname());\n'
            '  WiFi.hostname("den2");\n  Serial.println(WiFi.hostname());\n'
            '  WiFi.config(IPAddress(10, 0, 0, 9), IPAddress(10, 0, 0, 254),'
            ' IPAddress(255, 255, 0, 0));\n'
            '  WiFi.begin("home", "pw");\n  delay(2000);\n'
            '  Serial.println(WiFi.localIP());\n'
            '  Serial.println(WiFi.gatewayIP());\n'
            '  Serial.println(WiFi.subnetMask());\n'
            '  uint8_t mac[6];\n  WiFi.macAddress(mac);\n'
            '  Serial.println(mac[0], HEX);\n  Serial.println(mac[5], HEX);\n'
            '  Serial.println(WiFi.macAddress());\n'
            '  Serial.println(WiFi.channel());',
            before: _wifi,
          ),
          ms: 3000,
        ),
        '1\nden\nden2\n10.0.0.9\n10.0.0.254\n255.255.0.0\n24\nCC\n'
        '24:6F:28:AA:BB:CC\n0\n',
      );
    });

    test('a scan takes its time and lists the networks', () {
      final net = FakeNetwork()
        ..accessPoints.addAll(const [
          SimAccessPoint('home', rssi: -40, channel: 1),
          SimAccessPoint('cafe', rssi: -75, secure: false, channel: 11),
        ]);
      expect(
        _run(
          _sk(
            '  Serial.println(WiFi.scanComplete());\n'
            '  unsigned long t = millis();\n'
            '  int n = WiFi.scanNetworks();\n'
            '  Serial.println(millis() - t >= 1500);\n'
            '  Serial.println(n);\n'
            '  for (int i = 0; i < n; i++) {\n'
            '    Serial.print(WiFi.SSID(i));\n    Serial.print(" ");\n'
            '    Serial.print(WiFi.RSSI(i));\n    Serial.print(" ");\n'
            '    Serial.print(WiFi.channel(i));\n    Serial.print(" ");\n'
            '    Serial.println(WiFi.encryptionType(i) == WIFI_AUTH_OPEN);\n'
            '  }\n'
            '  Serial.println(WiFi.SSID(7).length());\n'
            '  Serial.println(WiFi.RSSI(-1));\n'
            '  Serial.println(WiFi.encryptionType(9));\n'
            '  Serial.println(WiFi.scanComplete());\n'
            '  WiFi.scanDelete();\n  Serial.println(WiFi.scanComplete());',
            before: _wifi,
          ),
          hal: FakeHal(network: net),
          ms: 3000,
        ),
        '-2\n1\n2\nhome -40 1 0\ncafe -75 11 1\n0\n0\n0\n2\n-2\n',
      );
    });

    test('the ESP8266 names its encryption types its own way', () {
      final net = FakeNetwork()
        ..accessPoints.addAll(const [
          SimAccessPoint('home'),
          SimAccessPoint('open', secure: false),
        ]);
      expect(
        _run(
          _sk(
            '  int n = WiFi.scanNetworks();\n'
            '  Serial.println(WiFi.encryptionType(0) == ENC_TYPE_CCMP);\n'
            '  Serial.println(WiFi.encryptionType(1) == ENC_TYPE_NONE);',
            before: '#include <ESP8266WiFi.h>',
          ),
          board: Board.esp8266,
          hal: FakeHal(network: net),
          ms: 3000,
        ),
        '1\n1\n',
      );
    });
  });

  group('WiFi as an access point', () {
    test('softAP starts, refuses a short password and stops', () {
      final net = FakeNetwork()..softApStations = 2;
      expect(
        _run(
          _sk(
            '  Serial.println(WiFi.softAPIP());\n'
            '  Serial.println(WiFi.softAP("den", "short"));\n'
            '  Serial.println(WiFi.softAP("den", "long enough"));\n'
            '  WiFi.softAPConfig(IPAddress(192, 168, 4, 1), '
            'IPAddress(192, 168, 4, 1), IPAddress(255, 255, 255, 0));\n'
            '  Serial.println(WiFi.softAPIP());\n'
            '  Serial.println(WiFi.softAPgetStationNum());\n'
            '  Serial.println(WiFi.getMode());\n'
            '  Serial.println(WiFi.softAPmacAddress());\n'
            '  Serial.println(WiFi.softAPdisconnect(true));\n'
            '  Serial.println(WiFi.softAPIP());\n'
            '  Serial.println(WiFi.softAP("open"));\n'
            '  WiFi.mode(WIFI_STA);\n  Serial.println(WiFi.softAPIP());',
            before: _wifi,
          ),
          hal: FakeHal(network: net),
        ),
        '0.0.0.0\n0\n1\n192.168.4.1\n2\n3\n24:6F:28:AA:BB:CC\n1\n0.0.0.0\n1\n'
        '0.0.0.0\n',
      );
      expect(net.accessPoint, isNull);
    });
  });

  group('WiFiClient over TCP', () {
    test('a request and its answer, line by line and in blocks', () {
      final net = FakeNetwork();
      net.tcpServers['example.test:80'] = (sent) {
        final text = String.fromCharCodes(sent);
        return text.endsWith('\r\n\r\n')
            ? 'HTTP/1.1 200 OK\r\n\r\nhello world'.codeUnits
            : const [];
      };
      final hal = FakeHal(network: net);
      expect(
        _run(
          _sk(
            '  WiFiClient c;\n  if (!c) Serial.println("closed");\n'
            '  Serial.println(c.connect("nowhere.test", 80));\n'
            '  Serial.println(c.read());\n'
            '  Serial.println(c.connect("example.test", 80));\n'
            '  if (c) Serial.println("open");\n'
            '  c.setTimeout(500);\n'
            '  c.print("GET / HTTP/1.1\\r\\n");\n'
            '  c.printf("Host: %s\\r\\n\\r\\n", "example.test");\n'
            '  c.flush();\n'
            '  Serial.println(c.available());\n'
            '  Serial.println(c.readStringUntil(\'\\n\'));\n'
            '  Serial.println((char)c.peek());\n'
            '  Serial.println(c.available());\n'
            '  c.read();\n  c.read();\n'
            '  char buf[6];\n'
            '  Serial.println(c.readBytes(buf, 5));\n  buf[5] = 0;\n'
            '  Serial.println(buf);\n'
            '  uint8_t raw[8];\n  int n = c.read(raw, 8);\n'
            '  Serial.println(n);\n  Serial.println((char)raw[1]);\n'
            '  Serial.println(c.read(raw, 8));\n'
            '  Serial.println(c.peek());\n'
            '  Serial.println(c.remoteIP());\n'
            '  Serial.println(c.connected());\n'
            '  c.stop();\n  Serial.println(c.connected());\n'
            '  c.write(\'x\');\n'
            '  Serial.println(c.readString().length());',
            before: _wifi,
          ),
          hal: hal,
          ms: 3000,
        ),
        'closed\n0\n-1\n1\nopen\n30\nHTTP/1.1 200 OK\r\n\r\n13\n5\nhello\n'
        '6\nw\n-1\n-1\n0.0.0.0\n1\n0\n0\n',
      );
      expect(
        String.fromCharCodes(net.tcpSent(1)),
        'GET / HTTP/1.1\r\nHost: example.test\r\n\r\n',
      );
    });

    test('readBytes and readString stop at the timeout', () {
      final net = FakeNetwork();
      net.tcpServers['10.0.0.2:23'] = (sent) => 'ab'.codeUnits;
      expect(
        _run(
          _sk(
            '  WiFiClient c;\n'
            '  c.connect(IPAddress(10, 0, 0, 2), 23);\n'
            '  c.setTimeout(200);\n  c.write("?", 1);\n'
            '  unsigned long t = millis();\n'
            '  char buf[8];\n'
            '  Serial.println(c.readBytes(buf, 8));\n'
            '  Serial.println(millis() - t >= 200);\n'
            '  c.write(\'?\');\n'
            '  Serial.println(c.readString());',
            before: _wifi,
          ),
          hal: FakeHal(network: net),
          ms: 2000,
        ),
        '2\n1\nab\n',
      );
    });
  });

  group('WiFiServer', () {
    test('a browser request read as bytes, and the answer sent back', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      var id = 0;
      hal.at(
        100000,
        () => id = net.request(
          '/',
          args: {'led': 'on'},
          headers: {'Host': '192.168.1.50'},
        ),
      );
      hal.at(200000, () => net.request('/plain'));
      hal.at(300000, () => net.request('/form', method: 'POST', body: 'a=1'));
      expect(
        _run(
          '$_wifi\nWiFiServer server(80);\n'
          'void setup() {\n  Serial.begin(115200);\n  server.begin();\n}\n'
          'int served = 0;\n'
          'void loop() {\n'
          '  WiFiClient client = server.available();\n'
          '  if (!client) return;\n'
          '  String line = client.readStringUntil(\'\\n\');\n'
          '  Serial.println(line);\n'
          '  Serial.println(client.remoteIP());\n'
          '  served++;\n'
          '  if (served == 1) {\n'
          '    client.print("HTTP/1.1 200 OK\\r\\nContent-Type: text/html\\r\\n'
          'X-Led: on\\r\\nbad header\\r\\n\\r\\n<p>on</p>");\n'
          '  } else if (served == 2) {\n'
          '    client.print("just text");\n'
          '  } else {\n'
          '    Serial.println(client.readString());\n'
          '    client.print("HTTP/1.1 204 No Content\\r\\n");\n'
          '  }\n'
          '  client.stop();\n  client.stop();\n'
          '  client.print("late");\n'
          '}\n',
          hal: hal,
          ms: 2000,
        ),
        'GET /?led=on HTTP/1.1\r\n192.168.1.20\n'
        'GET /plain HTTP/1.1\r\n192.168.1.20\n'
        'POST /form HTTP/1.1\r\n192.168.1.20\n'
        'Content-Length: 3\n\na=1\n',
      );
      expect(_resp(net, id), [
        200,
        'text/html',
        '<p>on</p>',
        {'X-Led': 'on'},
      ]);
      expect(_resp(net, id + 1), [200, '', 'just text', <String, String>{}]);
      expect(net.responses[id + 2]!.$1, 204);
    });

    test('a server on an address, stopped, and a wrong constructor', () {
      final net = FakeNetwork();
      _run(
        _sk(
          '  server.begin(80);\n  server.setNoDelay(true);\n'
          '  Serial.println(server.accept().available());\n'
          '  server.stop();',
          before:
              '$_wifi\nIPAddress any(0, 0, 0, 0);\nWiFiServer server(any, 8080);',
        ),
        hal: FakeHal(network: net),
      );
      expect(net.listening, isEmpty);
      expect(
        _compileError(
          '$_wifi\nWiFiServer s(1, 2);\nvoid setup() {}\nvoid loop() {}\n',
        ).message,
        contains('WiFiServer takes a port'),
      );
    });
  });

  group('WebServer', () {
    const routes = '''
void root() { server.send(200, "text/html", "<h1>hi</h1>"); }
void status() {
  server.sendHeader("Cache-Control", "no-cache");
  server.send(200, "application/json", String("{\\"ok\\":") + server.args() + "}");
}
void set() {
  Serial.println(server.method() == HTTP_POST);
  Serial.println(server.arg("level"));
  Serial.println(server.hasArg("level"));
  Serial.println(server.hasArg("nope"));
  Serial.println(server.argName(0));
  Serial.println(server.arg(0));
  Serial.println(server.arg(5).length());
  Serial.println(server.argName(5).length());
  Serial.println(server.uri());
  Serial.println(server.header("x-key"));
  Serial.println(server.hasHeader("X-Key"));
  Serial.println(server.hasHeader("Nope"));
  Serial.println(server.headers());
  Serial.println(server.headerName(0));
  Serial.println(server.header(0));
  Serial.println(server.header(3).length());
  Serial.println(server.headerName(3).length());
  Serial.println(server.hostHeader());
  Serial.println(server.client().remoteIP());
  server.send(201);
}
''';

    test('routes, arguments, headers and the 404', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      final ids = <int>[];
      hal.at(100000, () => ids.add(net.request('/')));
      hal.at(110000, () => ids.add(net.request('/api', args: {'a': '1'})));
      hal.at(
        120000,
        () => ids.add(
          net.request(
            '/set',
            method: 'POST',
            args: {'level': '7'},
            headers: {
              'X-Key': 'k',
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: 'level=7',
          ),
        ),
      );
      hal.at(130000, () => ids.add(net.request('/nope')));
      hal.at(140000, () => ids.add(net.request('/api', method: 'POST')));
      final src =
          '$_server\n$routes'
          'void setup() {\n  Serial.begin(115200);\n'
          '  server.on("/", root);\n'
          '  server.on("/api", HTTP_GET, status);\n'
          '  server.on("/set", HTTP_POST, set, set);\n'
          '  server.begin();\n}\n'
          'void loop() { server.handleClient(); }\n';
      expect(
        _run(src, hal: hal, ms: 300),
        '1\n7\n1\n0\nlevel\n7\n0\n0\n/set\nk\n1\n0\n2\nX-Key\nk\n0\n0\n\n'
        '192.168.1.20\n',
      );
      expect(_resp(net, ids[0]), [200, 'text/html', '<h1>hi</h1>', {}]);
      expect(_resp(net, ids[1]), [
        200,
        'application/json',
        '{"ok":1}',
        {'Cache-Control': 'no-cache'},
      ]);
      expect(net.responses[ids[2]]!.$1, 201);
      expect(net.responses[ids[2]]!.$2, 'text/html');
      expect(_resp(net, ids[3]), [404, 'text/html', 'Not found: /nope', {}]);
      expect(net.responses[ids[4]]!.$1, 404);
      expect(net.listening, {80});
    });

    test('a JSON body is the plain argument, and onNotFound answers', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      final ids = <int>[];
      hal.at(
        50000,
        () => ids.add(
          net.request(
            '/json',
            method: 'PUT',
            headers: {'Content-Type': 'application/json'},
            body: '{"on":true}',
          ),
        ),
      );
      hal.at(60000, () => ids.add(net.request('/x')));
      expect(
        _run(
          '$_server\n'
          'void setup() {\n  Serial.begin(115200);\n'
          '  server.on("/json", HTTP_PUT, []() {\n'
          '    Serial.println(server.arg("plain"));\n'
          '    Serial.println(server.method() == HTTP_PUT);\n'
          '    server.send_P(200, "text/plain", "ok");\n  });\n'
          '  server.onNotFound([]() { server.send(410, "text/plain", "gone"); });\n'
          '  server.enableCORS();\n  server.enableDelay(false);\n'
          '  server.collectAllHeaders();\n'
          '  server.begin();\n}\n'
          'void loop() { server.handleClient(); }\n',
          hal: hal,
          ms: 200,
        ),
        '{"on":true}\n1\n',
      );
      expect(_resp(net, ids[0]), [
        200,
        'text/plain',
        'ok',
        {'Access-Control-Allow-Origin': '*'},
      ]);
      expect(net.responses[ids[1]]!.$3, 'gone');
    });

    test('an answer of unknown length is streamed in parts', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      final ids = <int>[];
      hal.at(50000, () => ids.add(net.request('/big')));
      hal.at(60000, () => ids.add(net.request('/open')));
      hal.at(70000, () => ids.add(net.request('/')));
      expect(
        _run(
          '$_server\n'
          'void big() {\n'
          '  server.setContentLength(CONTENT_LENGTH_UNKNOWN);\n'
          '  server.send(200, "text/html", "<ul>");\n'
          '  server.sendContent("<li>a</li>");\n'
          '  server.sendContent_P("</ul>");\n'
          '  server.sendContent("");\n'
          '  server.sendContent("after");\n}\n'
          'void open() {\n'
          '  server.setContentLength(CONTENT_LENGTH_UNKNOWN);\n'
          '  server.send(200, "text/plain", "part");\n'
          '  server.sendContent("more", 4);\n}\n'
          'void root() { server.send(200, "text/plain", "r"); '
          'server.send(500); }\n'
          'void setup() {\n  server.on("/big", big);\n'
          '  server.on("/open", open);\n  server.on("/", root);\n'
          '  server.collectHeaders(0, 0);\n'
          '  server.begin();\n}\n'
          'void loop() { server.handleClient(); }\n',
          hal: hal,
          ms: 200,
        ),
        '',
      );
      expect(net.responses[ids[0]]!.$3, '<ul><li>a</li></ul>');
      expect(net.responses[ids[1]]!.$3, 'partmore');
      expect(net.responses[ids[2]]!.$1, 200);
    });

    test('the ESP32 core waits a millisecond in an idle handleClient', () {
      int loops(Board board, String include, String cls) {
        final hal = FakeHal();
        final r = Sketch.compile(
          '$include\n$cls server;\n'
          'void setup() { server.begin(); }\n'
          'void loop() { server.handleClient(); }\n',
          board: board,
        ).start(hal);
        r.runFor(const Duration(milliseconds: 100));
        return r.loopCount;
      }

      expect(
        loops(Board.esp32, '#include <WebServer.h>', 'WebServer'),
        lessThanOrEqualTo(101),
      );
      expect(
        loops(
          Board.esp8266,
          '#include <ESP8266WebServer.h>',
          'ESP8266WebServer',
        ),
        greaterThan(1000),
      );
    });

    test('the ESP8266 server numbers its methods as its core does', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      final ids = <int>[];
      hal.at(10000, () => ids.add(net.request('/', method: 'PATCH')));
      expect(
        _run(
          '#include <ESP8266WiFi.h>\n#include <ESP8266WebServer.h>\n'
          'ESP8266WebServer server;\n'
          'void setup() {\n  Serial.begin(115200);\n'
          '  Serial.println(HTTP_PATCH);\n  Serial.println(HTTP_ANY);\n'
          '  server.on("/", HTTP_PATCH, []() {\n'
          '    Serial.println(server.method());\n    server.send(200);\n  });\n'
          '  server.begin(8080);\n  server.stop();\n  server.begin(80);\n}\n'
          'void loop() { server.handleClient(); }\n',
          board: Board.esp8266,
          hal: hal,
          ms: 50,
        ),
        '5\n0\n5\n',
      );
      expect(net.responses[ids[0]]!.$1, 200);
      expect(
        _run(_sk('  Serial.println(HTTP_PATCH);', before: _server)),
        '28\n',
      );
    });
  });

  group('mDNS and OTA', () {
    test('MDNS names the board and its services', () {
      final net = FakeNetwork();
      expect(
        _run(
          _sk(
            '  Serial.println(MDNS.begin("den"));\n'
            '  MDNS.addService("http", "tcp", 80);\n'
            '  MDNS.addService("_ws", "_tcp", 81);\n'
            '  MDNS.addServiceTxt("http", "tcp", "v", "1");\n'
            '  MDNS.setInstanceName("Den");\n  MDNS.enableArduino(3232);\n'
            '  MDNS.update();\n'
            '  Serial.println(MDNS.queryService("http", "tcp"));\n'
            '  MDNS.end();',
            before: '#include <ESPmDNS.h>',
          ),
          hal: FakeHal(network: net),
        ),
        '1\n0\n',
      );
      expect(net.mdnsName, 'den');
      expect(net.mdnsServices, [('http', 'tcp', 80), ('ws', 'tcp', 81)]);
      expect(
        _compileError(
          '#include <ESPmDNS.h>\nMDNSResponder r;\nvoid setup() {}\nvoid loop() {}\n',
        ).message,
        contains('Use the MDNS object.'),
      );
    });

    for (final (board, port) in [
      (Board.esp32, 3232),
      (Board.esp8266, 8266),
      (Board.picoW, 2040),
    ]) {
      test('ArduinoOTA on ${board.id} listens on $port and never updates', () {
        final net = FakeNetwork();
        expect(
          _run(
            _sk(
              '  ArduinoOTA.setHostname("den-ota");\n'
              '  ArduinoOTA.setPassword("pw");\n'
              '  ArduinoOTA.setPasswordHash("x");\n'
              '  ArduinoOTA.setMdnsEnabled(true);\n'
              '  ArduinoOTA.setRebootOnSuccess(true);\n'
              '  ArduinoOTA.onStart([]() { Serial.println("start"); });\n'
              '  ArduinoOTA.onEnd([]() { Serial.println("end"); });\n'
              '  ArduinoOTA.onProgress([](unsigned int a, unsigned int b) {});\n'
              '  ArduinoOTA.onError([](ota_error_t e) { Serial.println(e); });\n'
              '  ArduinoOTA.begin();\n'
              '  Serial.println(ArduinoOTA.getHostname());\n'
              '  Serial.println(ArduinoOTA.getCommand() == U_FLASH);',
              before: '#include <ArduinoOTA.h>',
              loop: '  ArduinoOTA.handle();',
            ),
            board: board,
            hal: FakeHal(network: net),
          ),
          'den-ota\n1\n',
        );
        expect(net.mdnsName, 'den-ota');
        expect(net.mdnsServices, [('arduino', 'tcp', port)]);
      });
    }

    test('OTA on another port, ended, and a callback of the wrong shape', () {
      final net = FakeNetwork();
      _run(
        _sk(
          '  ArduinoOTA.setPort(4000);\n  ArduinoOTA.begin();\n'
          '  ArduinoOTA.end();',
          before: '#include <ArduinoOTA.h>',
        ),
        hal: FakeHal(network: net),
      );
      expect(net.mdnsName, isNull);
      expect(net.mdnsServices, [('arduino', 'tcp', 4000)]);
      expect(
        _compileError(
          _sk(
            '  ArduinoOTA.onProgress([]() {});',
            before: '#include <ArduinoOTA.h>',
          ),
        ).message,
        contains('takes 2 arguments'),
      );
      expect(
        _compileError(
          _sk(
            '  ArduinoOTA.onError(f);',
            before: '#include <ArduinoOTA.h>\nvoid f() {}',
          ),
        ).message,
        contains('takes 1 argument.'),
      );
    });
  });

  group('WiFiManager', () {
    const head = '#include <WiFiManager.h>\nWiFiManager wm;';

    test('autoConnect joins the remembered network', () {
      final net = FakeNetwork()..savedNetwork = ('home', 'pw');
      expect(
        _run(
          _sk(
            '  Serial.println(wm.getWiFiSSID());\n'
            '  Serial.println(wm.getWiFiPass());\n'
            '  Serial.println(wm.autoConnect("Setup", "password1"));\n'
            '  Serial.println(WiFi.SSID());\n'
            '  Serial.println(wm.getConfigPortalActive());',
            before: head,
          ),
          hal: FakeHal(network: net),
          ms: 3000,
        ),
        'home\npw\n1\nhome\n0\n',
      );
      expect(net.accessPoint, isNull);
    });

    test('with nothing remembered the portal picks a network', () {
      final net = FakeNetwork(acceptPassword: 'right')
        ..accessPoints.add(const SimAccessPoint('home', rssi: -50));
      final hal = FakeHal(network: net);
      final ids = <int>[];
      hal.at(500000, () {
        expect(net.accessPoint, ('Setup', 'password1'));
        ids.add(net.request('/'));
        ids.add(net.request('/generate_204'));
        ids.add(net.request('/wifisave', args: {'s': 'home', 'p': 'wrong'}));
      });
      hal.at(3000000, () {
        ids.add(net.request('/wifisave', args: {'s': 'home', 'p': 'right'}));
      });
      expect(
        _run(
          _sk(
            '  wm.setConfigPortalTimeout(180);\n  wm.setConnectTimeout(20);\n'
            '  wm.setDebugOutput(false);\n  wm.setTitle("x");\n'
            '  wm.setMinimumSignalQuality(10);\n'
            '  Serial.println(wm.autoConnect("Setup", "password1"));\n'
            '  Serial.println(WiFi.SSID());\n'
            '  Serial.println(millis() > 3000);',
            before: head,
          ),
          hal: hal,
          ms: 6000,
        ),
        '1\nhome\n1\n',
      );
      expect(net.responses[ids[0]]!.$3, contains('<li>home (-50 dBm)</li>'));
      expect(net.responses[ids[1]]!.$1, 302);
      expect(net.responses[ids[1]]!.$4, {'Location': 'http://192.168.4.1/'});
      expect(net.responses[ids[2]]!.$3, contains('Credentials saved'));
      expect(net.accessPoint, isNull);
      expect(net.listening, isEmpty);
      expect(net.savedNetwork, ('home', 'right'));
    });

    test('the portal gives up at its timeout', () {
      final net = FakeNetwork();
      expect(
        _run(
          _sk(
            '  wm.setTimeout(2);\n'
            '  Serial.println(wm.autoConnect());\n'
            '  Serial.println(millis() >= 2000);\n'
            '  Serial.println(wm.getConfigPortalSSID());',
            before: head,
          ),
          hal: FakeHal(network: net),
          ms: 3000,
        ),
        '0\n1\nESP_AABBCC\n',
      );
      expect(net.accessPoint, isNull);
    });

    test('a remembered network that fails opens the portal', () {
      final net = FakeNetwork(acceptPassword: 'other')
        ..savedNetwork = ('home', 'pw');
      expect(
        _run(
          _sk(
            '  wm.setConfigPortalTimeout(1);\n'
            '  Serial.println(wm.autoConnect("Setup"));',
            before: head,
          ),
          hal: FakeHal(network: net),
          ms: 5000,
        ),
        '0\n',
      );
    });

    test('a non-blocking portal runs in process()', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      hal.at(
        200000,
        () => net.request('/wifisave', args: {'s': 'home', 'p': 'pw'}),
      );
      expect(
        _run(
          '$head\nbool done = false;\n'
          'void setup() {\n  Serial.begin(115200);\n'
          '  Serial.println(wm.process());\n'
          '  wm.setConfigPortalBlocking(false);\n'
          '  Serial.println(wm.autoConnect("Setup"));\n'
          '  Serial.println(wm.getConfigPortalActive());\n}\n'
          'void loop() {\n'
          '  if (!done && wm.process()) {\n'
          '    done = true;\n    Serial.println(WiFi.SSID());\n  }\n'
          '}\n',
          hal: hal,
          ms: 3000,
        ),
        '0\n0\n1\nhome\n',
      );
    });

    test('startConfigPortal, stopConfigPortal and resetSettings', () {
      final net = FakeNetwork()..savedNetwork = ('home', 'pw');
      expect(
        _run(
          _sk(
            '  wm.setConfigPortalBlocking(false);\n'
            '  wm.startConfigPortal("Fix");\n'
            '  Serial.println(wm.getConfigPortalActive());\n'
            '  Serial.println(wm.stopConfigPortal());\n'
            '  Serial.println(wm.stopConfigPortal());\n'
            '  wm.resetSettings();\n'
            '  Serial.println(wm.getWiFiSSID().length());',
            before: head,
          ),
          hal: FakeHal(network: net),
        ),
        '1\n1\n0\n0\n',
      );
      expect(net.savedNetwork, isNull);
    });
  });

  group('BLE', () {
    test('a beacon sends its frame as manufacturer data', () {
      final net = FakeNetwork();
      expect(
        _run(
          _sk(
            '  BLEDevice::init("beacon");\n'
            '  BLEBeacon b;\n  b.setManufacturerId(0x4C00);\n'
            '  uint8_t id[16] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,'
            ' 14, 15, 16};\n'
            '  b.setProximityUUID(BLEUUID(id, 16, false));\n'
            '  b.setMajor(0x0102);\n  b.setMinor(7);\n'
            '  b.setSignalPower(-59);\n'
            '  Serial.println(b.getMajor(), HEX);\n'
            '  Serial.println(b.getMinor());\n'
            '  Serial.println(b.getManufacturerId(), HEX);\n'
            '  BLEAdvertisementData d;\n  d.setFlags(0x06);\n'
            '  d.setManufacturerData(b.getData());\n'
            '  BLEAdvertising *a = BLEDevice::getAdvertising();\n'
            '  a->setAdvertisementData(d);\n  a->start();\n'
            '  Serial.println(BLEDevice::getInitialized());',
            before: '#include <BLEDevice.h>\n#include <BLEBeacon.h>',
          ),
          hal: FakeHal(network: net),
        ),
        '201\n1792\n4C\n1\n',
      );
      expect(net.ble.name, 'beacon');
      expect(net.ble.advert!.name, isNull);
      expect(net.ble.advert!.manufacturerData, [
        0x4C, 0x00, 0x02, 0x15, //
        for (var i = 1; i <= 16; i++) i,
        0x01, 0x02, 0x00, 0x07, 0xC5,
      ]);
    });

    test('UUIDs from text, numbers and bytes', () {
      expect(
        _run(
          _sk(
            '  BLEUUID a("8F3B6A2E-5C1D-4E7A-9B0F-2D4C6E8A1B3C");\n'
            '  Serial.println(a.toString());\n'
            '  Serial.println(BLEUUID((uint16_t)0x180F));\n'
            '  Serial.println(BLEUUID("180f").equals(BLEUUID((uint16_t)0x180F)));\n'
            '  Serial.println(a.equals(BLEUUID("x")));\n'
            '  uint8_t m[16] = {0x8F, 0x3B, 0x6A, 0x2E, 0x5C, 0x1D, 0x4E, 0x7A,'
            ' 0x9B, 0x0F, 0x2D, 0x4C, 0x6E, 0x8A, 0x1B, 0x3C};\n'
            '  Serial.println(BLEUUID(m, 16, true).equals(a));',
            before: '#include <BLEDevice.h>',
          ),
        ),
        '8f3b6a2e-5c1d-4e7a-9b0f-2d4c6e8a1b3c\n'
        '0000180f-0000-1000-8000-00805f9b34fb\n1\n0\n1\n',
      );
      expect(
        _run(
          _sk(
            '  uint8_t m[4] = {1, 2, 3, 4};\n  BLEUUID u(m, 4, false);',
            before: '#include <BLEDevice.h>',
          ),
        ),
        contains('!A BLEUUID made from bytes takes 16 of them.'),
      );
    });

    const service = '''
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#define SERVICE_UUID "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define CHAR_UUID "beb5483e-36e1-4688-b7f5-ea07361b26a8"
BLECharacteristic *ch = NULL;
bool connected = false;
int writes = 0;
class ServerEvents : public BLEServerCallbacks {
  void onConnect(BLEServer *s) { connected = true; Serial.println("connect"); }
  void onDisconnect(BLEServer *s) override { connected = false; Serial.println("leave"); }
};
class CharEvents : public BLECharacteristicCallbacks {
  virtual void onWrite(BLECharacteristic *c) {
    writes++;
    Serial.print("got ");
    Serial.println(c->getValue());
  }
};
void setup() {
  Serial.begin(115200);
  BLEDevice::init("den");
  BLEServer *server = BLEDevice::createServer();
  server->setCallbacks(new ServerEvents());
  BLEService *svc = server->createService(SERVICE_UUID);
  ch = svc->createCharacteristic(CHAR_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE |
      BLECharacteristic::PROPERTY_NOTIFY);
  ch->addDescriptor(new BLE2902());
  ch->setCallbacks(new CharEvents);
  ch->setValue("hello");
  svc->start();
  BLEAdvertising *adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID);
  adv->setScanResponse(true);
  adv->setMinPreferred(0x06);
  BLEDevice::startAdvertising();
  Serial.println(svc->getUUID().toString());
  Serial.println(ch->getUUID().toString());
}
int sent = 0;
void loop() {
  if (connected && sent < 2) {
    sent++;
    ch->setValue(sent);
    ch->notify();
  }
  delay(100);
}
''';

    test('a service the phone reads, writes and hears notifications from', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      const s = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
      const c = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
      hal.at(200000, () => net.ble.phoneConnected(true));
      hal.at(500000, () => net.ble.phoneWrite(s, c, 'on'.codeUnits));
      hal.at(700000, () => net.ble.phoneConnected(false));
      final out = _run(service, hal: hal, ms: 1000);
      expect(out, '$s\n$c\nconnect\ngot on\nleave\n');
      expect(net.ble.properties['$s/$c'], (true, true, true));
      expect(net.ble.advert!.name, 'den');
      expect(net.ble.advert!.serviceUuids, [s]);
      expect(
        [
          for (final (k, v) in net.ble.notified) [k, v],
        ],
        [
          [
            '$s/$c',
            [1, 0, 0, 0],
          ],
          [
            '$s/$c',
            [2, 0, 0, 0],
          ],
        ],
      );
      expect(net.ble.value(s, c), 'on'.codeUnits);
    });

    test('values of every width, read back, and the server calls', () {
      final net = FakeNetwork();
      const s = '0000180f-0000-1000-8000-00805f9b34fb';
      const c = '00002a19-0000-1000-8000-00805f9b34fb';
      expect(
        _run(
          _sk(
            '  BLEDevice::init("den");\n'
            '  BLEServer *srv = BLEDevice::createServer();\n'
            '  BLEService *svc = srv->createService(BLEUUID((uint16_t)0x180F));\n'
            '  BLECharacteristic *ch = svc->createCharacteristic((uint16_t)0x2A19,'
            ' BLECharacteristic::PROPERTY_READ);\n'
            '  uint16_t v16 = 0x0102;\n  ch->setValue(v16);\n'
            '  Serial.println(ch->getLength());\n'
            '  float f = 1.0;\n  ch->setValue(f);\n'
            '  Serial.println(ch->getData()[3], HEX);\n'
            '  double d = 1.0;\n  ch->setValue(d);\n'
            '  Serial.println(ch->getLength());\n'
            '  uint8_t raw[3] = {9, 8, 7};\n  ch->setValue(raw, 3);\n'
            '  Serial.println(ch->getData()[2]);\n'
            '  Serial.println(srv->getConnectedCount());\n'
            '  srv->getAdvertising()->start();\n'
            '  srv->startAdvertising();\n  srv->advertiseOnDisconnect(true);\n'
            '  svc->stop();\n  ch->indicate();\n'
            '  BLEDevice::setPower(ESP_PWR_LVL_P9);\n'
            '  BLEDevice::setMTU(100);\n'
            '  BLEDevice::setDeviceName("den2");\n'
            '  BLEDevice::getAdvertising()->setAppearance(0);\n'
            '  BLEAdvertisementData ad;\n  ad.setName("adv");\n'
            '  ad.setShortName("a");\n'
            '  ad.setCompleteServices(BLEUUID("180f"));\n'
            '  ad.setPartialServices(BLEUUID("180a"));\n'
            '  ad.setAppearance(1);\n  ad.addData("x");\n'
            '  BLEDevice::getAdvertising()->setAdvertisementData(ad);\n'
            '  BLEDevice::getAdvertising()->setScanResponseData(ad);\n'
            '  BLEDevice::getAdvertising()->setMaxPreferred(1);\n'
            '  BLEDevice::getAdvertising()->setMinInterval(1);\n'
            '  BLEDevice::getAdvertising()->setMaxInterval(1);\n'
            '  BLEDevice::getAdvertising()->setAdvertisementType(0);\n'
            '  BLEDevice::startAdvertising();\n'
            '  Serial.println(BLEDevice::getAdvertising() != NULL);\n'
            '  BLEDevice::getAdvertising()->stop();\n'
            '  BLEDevice::getAdvertising()->reset();\n'
            '  BLEDevice::stopAdvertising();\n'
            '  BLEDevice::deinit(false);\n'
            '  Serial.println(BLEDevice::getInitialized());',
            before:
                '#include <BLEDevice.h>\n#include <BLE2902.h>\n'
                '#define ESP_PWR_LVL_P9 7',
          ),
          hal: FakeHal(network: net),
        ),
        '2\n3F\n8\n7\n0\n1\n0\n',
      );
      expect(net.ble.value(s, c), [9, 8, 7]);
      expect(net.ble.properties['$s/$c'], (true, false, false));
      expect(net.ble.name, isNull);
    });

    test('a server before init stops the sketch, and bad arguments say so', () {
      expect(
        _run(
          _sk('  BLEDevice::createServer();', before: '#include <BLEDevice.h>'),
        ),
        contains('!BLEDevice::init() must come before createServer().'),
      );
      expect(
        _compileError(
          _sk(
            '  BLEDevice::init("x");\n'
            '  BLEServer *s = BLEDevice::createServer();\n'
            '  s->setCallbacks(5);',
            before: '#include <BLEDevice.h>',
          ),
        ).message,
        contains('setCallbacks takes a pointer'),
      );
      for (final (src, message) in [
        ('BLEDevice d;', 'BLEDevice is used through its static calls'),
        ('BLEServer s;', 'createServer'),
        ('BLEService s;', 'createService'),
        ('BLECharacteristic c;', 'createCharacteristic'),
        ('BLEAdvertising a;', 'getAdvertising'),
      ]) {
        expect(
          _compileError(
            '#include <BLEDevice.h>\n$src\nvoid setup() {}\nvoid loop() {}\n',
          ).message,
          contains(message),
        );
      }
      expect(
        _compileError(
          _sk(
            '  BLEDevice::init("x");\n'
            '  BLECharacteristic *c = BLEDevice::createServer()->'
            'createService("180f")->createCharacteristic("2a19", 1);\n'
            '  IPAddress ip;\n  c->setValue(ip);',
            before: '#include <BLEDevice.h>\n#include <WiFi.h>',
          ),
        ).message,
        contains('setValue takes text'),
      );
    });

    test(
      'callbacks with no matching method, and a writes with no callback',
      () {
        final net = FakeNetwork();
        final hal = FakeHal(network: net);
        hal.at(100000, () {
          net.ble.phoneConnected(true);
          net.ble.phoneWrite('180f', '2a19', [1]);
        });
        expect(
          _run(
            _sk(
              '  BLEDevice::init("x");\n'
              '  BLEServer *s = BLEDevice::createServer();\n'
              '  s->setCallbacks(new Quiet());\n'
              '  s->getAdvertising()->addServiceUUID("180f");',
              before:
                  '#include <BLEDevice.h>\n'
                  'class Quiet : public BLEServerCallbacks {};',
              loop: '  delay(10);',
            ),
            hal: hal,
            ms: 300,
          ),
          '',
        );
        expect(net.ble.nextWrite(), isNotNull);
      },
    );
  });

  group('the language a callback needs', () {
    test('a lambda with a return type is a function value', () {
      expect(
        _run(
          _sk(
            '  int (*f)(int) = [](int x) -> int { return x * 2; };\n'
            '  Serial.println(f(21));\n'
            '  auto g = [&]() mutable { Serial.println("g"); };\n  g();\n'
            '  const char *(*h)() = []() -> const char * { return "h"; };\n'
            '  Serial.println(h());',
          ),
        ),
        '42\ng\nh\n',
      );
    });

    test('what a lambda, new and inheritance still refuse', () {
      for (final (src, message) in [
        (
          'void setup() { int a = 1; auto f = [a]() {}; }',
          'A lambda that captures a local variable is not supported',
        ),
        (
          'void setup() { auto f = []() -> { }; }',
          'Expected the lambda\'s return type after "->".',
        ),
        (
          'void setup() { auto f = [] int; }',
          'Expected "{" to start the lambda',
        ),
        (
          'void setup() { int *p = new int; }',
          'new for anything but one object',
        ),
        (
          'struct P { int x; };\nvoid setup() { P *p = new P[3]; }',
          'An array made with new is not supported',
        ),
        (
          '#include <BLEDevice.h>\nclass A : public BLEUUID {};\nvoid setup() {}',
          'Class inheritance is not supported',
        ),
        (
          '#include <BLEDevice.h>\nclass A : public BLEServerCallbacks, '
              'public BLECharacteristicCallbacks {};\nvoid setup() {}',
          'Class inheritance is not supported',
        ),
        ('class A : public {};\nvoid setup() {}', 'Class inheritance'),
        (
          'class A { virtual void f() {} };\nvoid setup() {}',
          'A virtual method is not supported',
        ),
      ]) {
        expect(
          _compileError('$src\nvoid loop() {}\n').message,
          startsWith(message),
          reason: src,
        );
      }
    });

    test('new makes one object, and delete only reads the pointer', () {
      expect(
        _run(
          'struct P { int x; P(int v) { x = v; } };\n'
          'void setup() {\n  Serial.begin(9600);\n'
          '  P *p = new P(5);\n  Serial.println(p->x);\n'
          '  delete p;\n  int *a = 0;\n  delete[] a;\n}\nvoid loop() {}\n',
          board: Board.uno,
        ),
        '5\n',
      );
    });
  });

  group('edges of the network models', () {
    test('NULL buffers stop the sketch with a message', () {
      expect(
        _run(_sk('  uint8_t *p = NULL;\n  WiFi.macAddress(p);', before: _wifi)),
        contains('!This writes through a NULL pointer.'),
      );
      expect(
        _run(
          _sk(
            '  BLEDevice::init("x");\n'
            '  BLECharacteristic *c = BLEDevice::createServer()->'
            'createService("180f")->createCharacteristic("2a19", 1);\n'
            '  uint8_t *p = NULL;\n  c->setValue(p, 2);',
            before: '#include <BLEDevice.h>',
          ),
        ),
        contains('!This reads through a NULL pointer.'),
      );
    });

    test('a served request can be peeked, and a server bound to an address', () {
      final net = FakeNetwork();
      final hal = FakeHal(network: net);
      final ids = <int>[];
      hal.at(10000, () => ids.add(net.request('/p', port: 8080)));
      expect(
        _run(
          '$_wifi\nWiFiServer raw(81);\n'
          '#include <WebServer.h>\nIPAddress any(0, 0, 0, 0);\n'
          'WebServer server(any, 8080);\n'
          'void setup() {\n  Serial.begin(115200);\n  raw.begin();\n'
          '  server.on("/p", []() { server.send(200, "text/plain", "p"); });\n'
          '  server.begin();\n}\n'
          'void loop() { server.handleClient(); }\n',
          hal: hal,
          ms: 50,
        ),
        '',
      );
      expect(net.responses[ids[0]]!.$3, 'p');
      final h2 = FakeHal(network: FakeNetwork());
      h2.at(10000, () => h2.network.request('/q'));
      expect(
        _run(
          '$_wifi\nWiFiServer server(80);\n'
          'void setup() {\n  Serial.begin(115200);\n  server.begin();\n}\n'
          'void loop() {\n  WiFiClient c = server.available();\n'
          '  if (c) {\n    Serial.println((char)c.peek());\n'
          '    Serial.println(c.available() > 0);\n    c.stop();\n'
          '    Serial.println(c.peek() == \'G\');\n  }\n}\n',
          hal: h2,
          ms: 50,
        ),
        'G\n1\n1\n',
      );
    });

    test('a library object made in the sketch is refused', () {
      for (final (inc, src, message) in [
        ('<ArduinoOTA.h>', 'ArduinoOTAClass o;', 'Use the ArduinoOTA object.'),
        ('<WiFi.h>', 'WiFiClass w;', 'Use the WiFi object.'),
        (
          '<BLEDevice.h>',
          'BLEAdvertising a;',
          'Use BLEDevice::getAdvertising().',
        ),
      ]) {
        expect(
          _compileError(
            '#include $inc\n$src\nvoid setup() {}\nvoid loop() {}\n',
          ).message,
          contains(message),
        );
      }
    });

    test(
      'a UUID of an odd length is padded, and text that is not hex is zero',
      () {
        expect(
          _run(
            _sk(
              '  Serial.println(BLEUUID("0123456789"));\n'
              '  Serial.println(BLEUUID("zz"));',
              before: '#include <BLEDevice.h>',
            ),
          ),
          '01234567-8900-0000-0000-000000000000\n'
          '00000000-0000-0000-0000-000000000000\n',
        );
      },
    );
  });
}
