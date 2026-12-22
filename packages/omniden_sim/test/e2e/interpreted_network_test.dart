import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

const _net = '''
network:
  wifi:
    - {ssid: Home, password: password1, rssi: -48}
    - {ssid: Cafe}
  mqtt: {host: broker.local}
  http:
    - {url: "http://weather.local/now", body: "21.5", content_type: text/plain}
''';

Simulation esp(
  String sketch, {
  String network = _net,
  String board = 'esp32',
}) => Simulation.load(
  'format: 1\nboard: $board\nparts: []\nnets: []\n$network',
  sketch: sketch,
);

const _join = '''
void join() {
  WiFi.begin("Home", "password1");
  while (WiFi.status() != WL_CONNECTED) delay(100);
}
''';

void main() {
  test('the network key reads, writes back and is checked', () {
    final load = loadCircuit('format: 1\nboard: esp32\n$_net');
    expect(load.ok, isTrue);
    final again = loadCircuit(load.circuit!.toJsonString());
    expect(again.circuit!.network!.toJson(), load.circuit!.network!.toJson());
    final bad = loadCircuit('''
format: 1
board: esp32
network:
  wifi: [{ssid: A, password: short}, {password: x}, {ssid: B, rssi: 5}]
  saved: Nope
  mqtt: {port: 0}
  http: [{url: 5}, {url: "http://a/", status: 900}]
  join_ms: -1
  extra: 1
''');
    final paths = bad.issues.map((i) => i.path).toSet();
    expect(
      paths,
      containsAll([
        'network.wifi[0].password',
        'network.wifi[1]',
        'network.wifi[2].rssi',
        'network.saved',
        'network.mqtt.port',
        'network.http[0]',
        'network.http[1].status',
        'network.join_ms',
        'network.extra',
      ]),
    );
    expect(loadCircuit('format: 1\nboard: esp32\nnetwork: 3').ok, isFalse);
  });

  test(
    'joining takes time, gets a DHCP address, and a wrong password fails',
    () {
      final sim = esp('''
#include <WiFi.h>
void setup() {
  Serial.begin(115200);
  WiFi.begin("Home", "wrong-pass");
  delay(2000);
  Serial.println(WiFi.status());
  WiFi.begin("Nowhere", "password1");
  delay(2000);
  Serial.println(WiFi.status());
  WiFi.begin("Home", "password1");
  Serial.println(WiFi.status());
  delay(2000);
  Serial.println(WiFi.status());
  Serial.println(WiFi.localIP());
  Serial.println(WiFi.RSSI());
  int n = WiFi.scanNetworks();
  Serial.println(n);
  Serial.println(WiFi.SSID(1));
}
void loop() {}
''');
      sim.runFor(const Duration(seconds: 9));
      expect(sim.serialText.trim().split('\r\n'), [
        '4',
        '1',
        '6',
        '3',
        '192.168.1.100',
        '-48',
        '2',
        'Cafe',
      ]);
      expect(sim.network.log.join('\n'), contains('refused the password'));
      expect(sim.network.state['ip'], '192.168.1.100');
    },
  );

  test('the browser fetches the board\'s pages by address and by name', () {
    final sim = esp('''
#include <WiFi.h>
#include <WebServer.h>
#include <ESPmDNS.h>
WebServer server(80);
$_join
void setup() {
  join();
  MDNS.begin("garden");
  server.on("/", []() { server.send(200, "text/html", "<h1>Garden</h1>"); });
  server.on("/set", []() { server.send(200, "text/plain", "level " + server.arg("level")); });
  server.begin();
}
void loop() { server.handleClient(); }
''');
    final early = sim.network.browser.fetch('/');
    expect(early.status, -1);
    expect(early.error, contains('not on the network'));
    sim.runFor(const Duration(seconds: 2));
    final page = sim.network.browser.fetch('http://192.168.1.100/');
    final named = sim.network.browser.fetch('http://garden.local/set?level=7');
    final missing = sim.network.browser.fetch('/nothing');
    final wrong = sim.network.browser.fetch('http://192.168.1.99/');
    final port = sim.network.browser.fetch('http://192.168.1.100:8080/');
    sim.runUntil(() => page.done && named.done && missing.done);
    expect(page.status, 200);
    expect(page.responseBody, '<h1>Garden</h1>');
    expect(page.contentType, 'text/html');
    expect(named.responseBody, 'level 7');
    expect(missing.status, 404);
    expect(wrong.error, contains('Nothing on the network'));
    expect(port.error, contains('not listening'));
    expect(sim.network.browser.fetch('nope').error, isNotNull);
    expect(page.toJson()['status'], 200);
  });

  test('a form POST reaches the sketch as its arguments', () {
    final sim = esp('''
#include <WiFi.h>
#include <WebServer.h>
WebServer server(80);
$_join
void setup() { Serial.begin(115200); join(); server.on("/led", HTTP_POST, []() { Serial.println(server.arg("on")); server.send(204, "text/plain", ""); }); server.begin(); }
void loop() { server.handleClient(); }
''');
    sim.runFor(const Duration(seconds: 2));
    final r = sim.network.browser.fetch(
      '/led',
      method: 'post',
      form: {'on': 'yes'},
    );
    sim.runUntil(() => r.done);
    expect(r.status, 204);
    expect(sim.serialText.trim(), 'yes');
  });

  test('the board serves its own access point, and the browser joins it', () {
    final sim = esp('''
#include <WiFi.h>
#include <WebServer.h>
WebServer server(80);
void setup() {
  Serial.begin(115200);
  Serial.println(WiFi.softAP("Den-Setup", "12345678") ? "up" : "down");
  Serial.println(WiFi.softAPIP());
  server.on("/", []() { server.send(200, "text/plain", "setup"); });
  server.begin();
}
void loop() { server.handleClient(); }
''');
    sim.runFor(const Duration(milliseconds: 50));
    final r = sim.network.browser.fetch('http://192.168.4.1/');
    sim.runUntil(() => r.done);
    expect(sim.serialText.trim().split('\r\n'), ['up', '192.168.4.1']);
    expect(r.responseBody, 'setup');
    expect(sim.network.softApStations, 1);
    expect(sim.network.softAp('x', 'short'), isFalse);
    sim.network.softApStop();
    expect(sim.network.softApStations, 0);
  });

  test('MQTT: the lesson watches the board and publishes to it', () {
    final sim = esp('''
#include <WiFi.h>
#include <PubSubClient.h>
WiFiClient net;
PubSubClient mqtt(net);
$_join
void onMessage(char *topic, byte *payload, unsigned int length) {
  Serial.print(topic); Serial.print(" ");
  for (unsigned int i = 0; i < length; i++) Serial.print((char)payload[i]);
  Serial.println();
}
void setup() {
  Serial.begin(115200);
  join();
  mqtt.setServer("broker.local", 1883);
  mqtt.setCallback(onMessage);
  mqtt.connect("den-1");
  mqtt.subscribe("den/cmd/#");
  mqtt.publish("den/state", "on", true);
}
void loop() { mqtt.loop(); delay(10); }
''');
    final broker = sim.network.broker!;
    final seen = <String>[];
    broker.onMessage = (m) => seen.add('${m.from}:${m.topic}');
    broker.publish('den/cmd/old', 'kept', retain: true);
    sim.runFor(const Duration(seconds: 2));
    broker.publish('den/cmd/light', 'off');
    broker.publish('other', 'x');
    sim.runFor(const Duration(milliseconds: 100));
    expect(broker.fromBoardOn('den/+').single.text, 'on');
    expect(broker.retained['den/state']!.text, 'on');
    expect(sim.serialText.trim().split('\r\n'), [
      'den/cmd/old kept',
      'den/cmd/light off',
    ]);
    expect(seen, contains('board:den/state'));
    expect(broker.log.first.toJson()['from'], 'lesson');
    broker.publish('den/state', '', retain: true);
    expect(broker.retained, isNot(contains('den/state')));
    expect(topicMatches('a/#', 'a/b/c'), isTrue);
    expect(topicMatches('a/+/c', 'a/b/c'), isTrue);
    expect(topicMatches('a/+', 'a/b/c'), isFalse);
    expect(topicMatches('a/b/c', 'a/b'), isFalse);
    expect(topicMatches('#/x', 'a'), isFalse);
  });

  test('MQTT refuses a wrong host, no Wi-Fi and wrong credentials', () {
    final world = NetworkWorld(
      const NetworkSpec(
        wifi: [WifiSpec('Home', password: 'password1')],
        mqtt: MqttSpec(user: 'u', password: 'p'),
        joinMs: 0,
      ),
    );
    expect(world.mqttConnect('broker.local', 1883, 'c'), isFalse);
    world
      ..wifiBegin('Home', 'password1', 0)
      ..wifiStatus(0);
    expect(world.mqttConnect('elsewhere', 1883, 'c'), isFalse);
    expect(world.mqttState, -2);
    expect(world.mqttConnect('broker.local', 1883, 'c'), isFalse);
    expect(world.mqttState, 5);
    expect(
      world.mqttConnect('broker.local', 1883, 'c', user: 'u', password: 'x'),
      isFalse,
    );
    expect(world.mqttState, 4);
    expect(
      world.mqttConnect('192.168.1.2', 1883, 'c', user: 'u', password: 'p'),
      isTrue,
    );
    expect(world.mqttPublish('t', [1]), isTrue);
    expect(world.mqttSubscribe('t'), isTrue);
    expect(world.mqttUnsubscribe('t'), isTrue);
    expect(world.mqttNextMessage(), isNull);
    world.wifiDisconnect();
    expect(world.mqttConnected, isFalse);
    expect(world.mqttPublish('t', [1]), isFalse);
    expect(world.mqttSubscribe('t'), isFalse);
    expect(world.mqttNextMessage(), isNull);
    world.mqttDisconnect();
    expect(world.mqttState, -1);
  });

  test('HTTPClient and WiFiClient reach the circuit\'s web servers', () {
    final sim = esp('''
#include <WiFi.h>
#include <HTTPClient.h>
$_join
void setup() {
  Serial.begin(115200);
  HTTPClient http;
  http.begin("http://weather.local/now");
  Serial.println(http.GET());
  Serial.println(http.getString());
  http.begin("http://weather.local/gone");
  Serial.println(http.GET());
  join();
  http.begin("http://weather.local/now");
  Serial.println(http.GET());
  Serial.println(http.getString());
  WiFiClient c;
  Serial.println(c.connect("nowhere.local", 80));
  if (c.connect("weather.local", 80)) {
    c.print("GET /now HTTP/1.1\\r\\nHost: weather.local\\r\\n\\r\\n");
    while (c.connected()) { while (c.available()) Serial.write(c.read()); }
    c.stop();
  }
  Serial.println();
}
void loop() {}
''');
    sim.runFor(const Duration(seconds: 3));
    final out = sim.serialText;
    expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
    expect(
      out,
      startsWith('-1\r\n\r\n-1\r\n200\r\n21.5\r\n0\r\nHTTP/1.1 200 OK'),
    );
    expect(out, contains('Content-Length: 4\r\n'));
    expect(out, endsWith('Connection: close\r\n\r\n21.5\r\n'));
    expect(sim.network.requests.last.$3, 200);
  });

  test(
    'a TCP request with no answer gets a 404 and a body waits for its length',
    () {
      final world = NetworkWorld(
        const NetworkSpec(
          wifi: [WifiSpec('Open')],
          http: [
            HttpSpec(
              'http://api.local:8080/x',
              method: 'POST',
              status: 201,
              body: 'ok',
            ),
          ],
          joinMs: 0,
        ),
      );
      expect(world.tcpConnect('api.local', 8080), -1);
      world
        ..wifiBegin('Open', '', 0)
        ..wifiStatus(0);
      final h = world.tcpConnect('api.local', 8080);
      world.tcpWrite(
        h,
        'POST /x HTTP/1.1\r\nContent-Length: 2\r\n\r\n'.codeUnits,
      );
      expect(world.tcpAvailable(h), 0);
      world.tcpWrite(h, 'hi'.codeUnits);
      expect(
        String.fromCharCodes(world.tcpRead(h, 100)),
        startsWith('HTTP/1.1 201'),
      );
      expect(world.tcpConnected(h), isFalse);
      final g = world.tcpConnect('api.local', 8080);
      world.tcpWrite(g, 'GET /y HTTP/1.1\r\n\r\n'.codeUnits);
      expect(String.fromCharCodes(world.tcpRead(g, 12)), 'HTTP/1.1 404');
      expect(world.tcpConnected(g), isTrue);
      world.tcpClose(g);
      expect(world.tcpRead(g, 1), isEmpty);
      expect(world.tcpAvailable(99), 0);
      world.tcpWrite(99, [1]);
      expect(world.httpRequest('GET', 'http://api.local:8080/x').status, -1);
    },
  );

  test('the remembered network joins with no name, and survives a reset', () {
    final sim = esp(
      '''
#include <WiFi.h>
void setup() { Serial.begin(115200); WiFi.begin(); delay(2000); Serial.println(WiFi.SSID()); }
void loop() {}
''',
      network:
          'network: {wifi: [{ssid: Home, password: password1}], saved: Home}',
    );
    sim.runFor(const Duration(milliseconds: 2100));
    sim.reset();
    sim.runFor(const Duration(milliseconds: 2100));
    expect(sim.serialText.trim(), 'Home');
    expect(sim.network.savedNetwork, ('Home', 'password1'));
    sim.network.forgetSavedNetwork();
    sim.network.wifiBegin('', '', 0);
    expect(sim.network.wifiStatus(0), 1);
  });

  test('a beacon\'s bytes reach the phone, and the phone writes a value', () {
    final sim = esp('''
#include <BLEDevice.h>
#include <BLEServer.h>
#define SVC "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define CHR "beb5483e-36e1-4688-b7f5-ea07361b26a8"
BLECharacteristic *chr;
void setup() {
  Serial.begin(115200);
  BLEDevice::init("Den light");
  BLEServer *server = BLEDevice::createServer();
  BLEService *svc = server->createService(SVC);
  chr = svc->createCharacteristic(CHR, BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_NOTIFY);
  chr->setValue("off");
  svc->start();
  BLEDevice::getAdvertising()->addServiceUUID(SVC);
  BLEDevice::startAdvertising();
}
void loop() {
  String v = chr->getValue();
  if (v == "on") { Serial.println("light on"); chr->setValue("done"); chr->notify(); }
  delay(20);
}
''');
    sim.runFor(const Duration(milliseconds: 50));
    final phone = sim.network.ble;
    expect(phone.deviceName, 'Den light');
    expect(
      phone.advert!.serviceUuids,
      contains('4fafc201-1fb5-459e-8fcc-c5c9c331914b'),
    );
    const svc = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
    const chr = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
    expect(phone.read(svc, chr), isNull);
    expect(phone.connect(), isTrue);
    expect(String.fromCharCodes(phone.read(svc, chr)!), 'off');
    expect(phone.write(svc, chr, 'on'.codeUnits), isTrue);
    sim.runFor(const Duration(milliseconds: 50));
    expect(sim.serialText, contains('light on'));
    expect(String.fromCharCodes(phone.notifications.first.$2), 'done');
    expect(phone.state['connected'], isTrue);
    expect(phone.characteristics, isNotEmpty);
    phone.disconnect();
    expect(phone.write(svc, chr, [1]), isFalse);
    phone
      ..stopAdvertising()
      ..deinit();
    expect(phone.connect(), isFalse);
  });

  test('the mDNS name and its services are kept', () {
    final w = NetworkWorld(null);
    expect(w.mdnsBegin(''), isFalse);
    expect(w.mdnsBegin('Den'), isTrue);
    w.mdnsAddService('http', 'tcp', 80);
    expect(w.services.single.$3, 80);
    expect(w.isBoard('den.local'), isFalse);
    expect(w.macAddress, '24:6F:28:4E:6D:10');
    expect(w.ssid, '');
    expect(w.rssi, 0);
    w.serverBegin(80);
    w.serverStop(80);
    expect(w.serverNextRequest(80), isNull);
    w.serverRespond(42, 200, 'text/plain', 'x');
  });
}
