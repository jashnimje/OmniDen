import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

const _net = '''
network:
  wifi:
    - {ssid: Home, password: password1}
  mqtt: {host: broker.local}
''';

Simulation _esp(String sketch, {String parts = 'parts: []\nnets: []'}) =>
    Simulation.load('format: 1\nboard: esp32\n$parts\n$_net', sketch: sketch);

const _page = '''
#include <WiFi.h>
#include <WebServer.h>
#include <PubSubClient.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#define SVC "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define CHR "beb5483e-36e1-4688-b7f5-ea07361b26a8"
WebServer server(80);
WiFiClient net;
PubSubClient mqtt(net);
BLECharacteristic *chr;
void onMessage(char *topic, byte *payload, unsigned int length) {
  Serial.print("got ");
  for (unsigned int i = 0; i < length; i++) Serial.print((char)payload[i]);
  Serial.println();
}
void setup() {
  Serial.begin(115200);
  WiFi.begin("Home", "password1");
  while (WiFi.status() != WL_CONNECTED) delay(100);
  server.on("/", []() {
    server.send(200, "text/html",
      "<html><head><title>Den</title><style>p{}</style></head><body>"
      "<h1>Den &amp; light</h1><p>It is&nbsp;off.</p><ul><li>One</li></ul>"
      "<p><a href=\\"/on\\">Turn <b>on</b></a> <a href='/off'>Off</a></p>"
      "<form action=\\"/set\\"><input name=x></form></body></html>");
  });
  server.begin();
  mqtt.setServer("broker.local", 1883);
  mqtt.setCallback(onMessage);
  mqtt.connect("den-1");
  mqtt.subscribe("den/set");
  BLEDevice::init("Den light");
  BLEServer *s = BLEDevice::createServer();
  BLEService *svc = s->createService(SVC);
  chr = svc->createCharacteristic(CHR, BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE);
  chr->setValue("off");
  svc->start();
  BLEDevice::startAdvertising();
}
void loop() {
  server.handleClient();
  mqtt.loop();
  if (chr->getValue() == "on") { Serial.println("ble on"); chr->setValue("done"); }
  delay(10);
}
''';

void main() {
  group('what the Network tool does', () {
    test('a page, a message and the phone, each through networkAction, '
        'and the view says so', () {
      final sim = _esp(_page);
      expect(sim.board.hasWifi, isTrue);
      final before = sim.network.version;
      sim.runFor(const Duration(seconds: 2));
      expect(sim.network.version, isNot(before));
      expect(sim.networkAction('fetch', {'url': '/'}), isTrue);
      expect(
        sim.networkAction('publish', {'topic': 'den/set', 'payload': 'on'}),
        isTrue,
      );
      expect(
        sim.networkAction('write', {
          'characteristic': '$_svc/$_chr',
          'value': 'on',
        }),
        isFalse,
        reason: 'not connected yet',
      );
      expect(sim.networkAction('connect', const {}), isTrue);
      expect(
        sim.networkAction('write', {
          'characteristic': '$_svc/$_chr',
          'value': 'on',
        }),
        isTrue,
      );
      sim.runFor(const Duration(milliseconds: 200));
      expect(sim.serialText, contains('got on'));
      expect(sim.serialText, contains('ble on'));

      final v = sim.network.view();
      expect(v['joined'], isTrue);
      expect(v['networks'], ['Home']);
      final page = (v['pages']! as List).single as Map;
      expect(page['status'], 200);
      expect(page['path'], '/');
      final broker = v['broker']! as Map;
      expect(broker['board'], 'den-1');
      expect(broker['filters'], ['den/set']);
      expect(
        (broker['messages']! as List).single,
        containsPair('payload', 'on'),
      );
      final ble = v['ble']! as Map;
      expect(ble['connected'], isTrue);
      expect((ble['props']! as Map).values.single, ['read', 'write']);

      expect(sim.networkAction('disconnect', const {}), isTrue);
      expect(() => sim.networkAction('dance', const {}), throwsArgumentError);
    });

    test('a page as the browser shows it, and where it leads', () {
      final sim = _esp(_page);
      sim.runFor(const Duration(seconds: 2));
      final r = sim.network.browser.fetch('/');
      sim.runUntil(() => r.done);
      expect(
        pageText(r.responseBody),
        'Den & light\nIt is off.\n- One\nTurn on Off',
      );
      expect(pageLinks(r.responseBody), [
        ('Turn on', '/on'),
        ('Off', '/off'),
        ('Send the form', '/set'),
      ]);
    });

    test('a board with no broker cannot publish, and an Uno has no radio', () {
      final sim = Simulation.load(
        'format: 1\nboard: esp32\nparts: []\nnets: []\n',
        sketch: 'void setup() {}\nvoid loop() {}\n',
      );
      expect(sim.networkAction('publish', {'topic': 'a'}), isFalse);
      expect(sim.network.view().containsKey('broker'), isFalse);
      expect(boardById('uno')!.hasWifi, isFalse);
      expect(boardById('pico2_w')!.hasWifi, isTrue);
    });
  });

  group('one program for every board', () {
    final hex = File('test/fixtures/hex/blink.hex').readAsStringSync();
    const sketch =
        'void setup() { Serial.begin(115200); Serial.println("source"); }\n'
        'void loop() {}\n';

    test('the source runs where the board has no chip model, given both', () {
      final sim = Simulation.load(
        'format: 1\nboard: esp32\nparts: []\nnets: []\n',
        hex: ':00000001FF\n',
        sketch: sketch,
      );
      expect(sim.simulatorNote, contains('Runs your code'));
      sim.runFor(const Duration(milliseconds: 50));
      expect(sim.serialText, contains('source'));
    });

    test('the compiled program runs on a chip model, given both', () {
      final sim = Simulation.load(
        'format: 1\nboard: uno\nparts: []\nnets: []\n',
        hex: hex,
        sketch: sketch,
      );
      expect(sim.simulatorNote, contains('compiled program'));
      sim.runFor(const Duration(milliseconds: 50));
      expect(sim.serialText, isNot(contains('source')));
    });
  });

  group('a circuit moved to another board', () {
    final blink = loadCircuit('''
format: 1
board: uno
parts:
  - {id: r1, kind: resistor, props: {ohms: 220}}
  - {id: led1, kind: led}
nets:
  - name: light
    pins: [board.D2, r1.a]
  - [r1.b, led1.anode]
  - [led1.cathode, board.GND]
''').orThrow;

    test(
      'its GPIO wires go to the new board\'s pins, its supplies by name',
      () {
        final moved = retargetCircuit(blink, 'pico_w', {2: 15})!;
        expect(moved.board, 'pico_w');
        expect('${moved.nets[0].pins}', '[board.GP15, r1.a]');
        expect(moved.nets[0].name, 'light');
        expect('${moved.nets[2].pins}', '[led1.cathode, board.GND]');
        expect(validateCircuit(moved).where((i) => i.isError), isEmpty);
      },
    );

    test('a pin with nowhere to go, or a board it does not know, gives '
        'null', () {
      expect(retargetCircuit(blink, 'esp32', const {}), isNull);
      expect(retargetCircuit(blink, 'esp32', {2: 99}), isNull);
      expect(retargetCircuit(blink, 'teensy', {2: 3}), isNull);
      final odd = loadCircuit('''
format: 1
board: uno
parts: [{id: r1, kind: resistor, props: {ohms: 220}}]
nets: [[board.RESET, r1.a]]
''').orThrow;
      expect(retargetCircuit(odd, 'esp32', const {}), isNull);
    });
  });
}

const _svc = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
const _chr = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
