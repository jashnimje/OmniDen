import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:test/test.dart';

LessonCheck check(Map<String, Object?> raw) {
  final issues = <LessonIssue>[];
  final c = readCheck(raw, 'check', issues);
  expect(issues, isEmpty);
  return c!;
}

const _circuit = '''
format: 1
board: esp32
parts:
  - {id: oled, kind: ssd1306}
  - {id: pad, kind: touch_pad}
nets:
  - [board.3V3, oled.vcc]
  - [board.GND, oled.gnd]
  - [board.IO21, oled.sda]
  - [board.IO22, oled.scl]
  - [board.IO4, pad.pad]
network:
  wifi: [{ssid: Home, password: password1}]
  mqtt: {host: broker.local}
''';

const _sketch = r'''
#include <WiFi.h>
#include <WebServer.h>
#include <PubSubClient.h>
#include <Adafruit_SSD1306.h>
WebServer server(80);
WiFiClient net;
PubSubClient mqtt(net);
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
bool touched = false;
void onMessage(char *topic, byte *payload, unsigned int length) {
  Serial.println("got command");
}
void setup() {
  Serial.begin(115200);
  oled.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  oled.clearDisplay();
  oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(0, 0);
  oled.print("Joining");
  oled.display();
  WiFi.begin("Home", "password1");
  while (WiFi.status() != WL_CONNECTED) delay(100);
  server.on("/", []() { server.send(200, "text/html", touched ? "<p>touched</p>" : "<p>idle</p>"); });
  server.begin();
  mqtt.setServer("broker.local", 1883);
  mqtt.setCallback(onMessage);
  mqtt.connect("den");
  mqtt.subscribe("den/cmd");
  oled.clearDisplay();
  oled.setCursor(0, 0);
  oled.print("Online");
  oled.display();
}
void loop() {
  server.handleClient();
  mqtt.loop();
  bool now = touchRead(4) < 40;
  if (now != touched) {
    touched = now;
    mqtt.publish("den/touch", touched ? "on" : "off");
  }
  delay(10);
}
''';

void main() {
  test('a web check fetches the board\'s page after a touch', () {
    final r = runCheckOnInterpreter(
      check({
        'kind': 'web',
        'run_ms': 4000,
        'steps': [
          {'at_ms': 2500, 'set': 'pad', 'control': 'touched', 'value': true},
        ],
        'url': '/',
        'at_ms': 3000,
        'contains': ['touched', '/<p>\\w+</p>/'],
      }),
      circuit: _circuit,
      source: _sketch,
    );
    expect(r.passed, isTrue, reason: _why(r));
    final missing = runCheckOnInterpreter(
      check({'kind': 'web', 'url': '/nope', 'status': 200, 'at_ms': 2900}),
      circuit: _circuit,
      source: _sketch,
    );
    expect(missing.passed, isFalse);
    expect(missing.lines.first.got, 'answered 404');
    final early = runCheckOnInterpreter(
      check({'kind': 'web', 'url': '/', 'at_ms': 10, 'run_ms': 100}),
      circuit: _circuit,
      source: _sketch,
    );
    expect(early.lines.first.got, contains('not on the network'));
  });

  test('an mqtt check reads what the board published, in order', () {
    final r = runCheckOnInterpreter(
      check({
        'kind': 'mqtt',
        'run_ms': 4000,
        'steps': [
          {'at_ms': 2500, 'set': 'pad', 'control': 'touched', 'value': true},
          {'at_ms': 3000, 'set': 'pad', 'control': 'touched', 'value': false},
          {'at_ms': 3500, 'publish': 'den/cmd', 'value': 'go'},
        ],
        'topic': 'den/+',
        'samples': 2,
        'contains': ['on', 'off'],
      }),
      circuit: _circuit,
      source: _sketch,
    );
    expect(r.passed, isTrue, reason: _why(r));
    expect(r.serial, contains('got command'));
    final none = runCheckOnInterpreter(
      check({
        'kind': 'mqtt',
        'topic': 'other',
        'contains': ['x'],
      }),
      circuit: _circuit,
      source: _sketch,
    );
    expect(none.passed, isFalse);
    expect(none.lines.last.got, 'nothing');
  });

  test('a display check finds the OLED\'s text, at a time or at the end', () {
    final r = runCheckOnInterpreter(
      check({
        'kind': 'display',
        'part': 'oled',
        'run_ms': 3000,
        'contains': ['Online'],
      }),
      circuit: _circuit,
      source: _sketch,
    );
    expect(r.passed, isTrue, reason: _why(r));
    final early = runCheckOnInterpreter(
      check({
        'kind': 'display',
        'part': 'oled',
        'at_ms': 500,
        'contains': ['Joining', 'Online'],
      }),
      circuit: _circuit,
      source: _sketch,
    );
    expect([for (final l in early.lines) l.ok], [true, false]);
  });

  test('a display check reads an LCD\'s lines', () {
    final r = runCheckOnInterpreter(
      check({
        'kind': 'display',
        'part': 'lcd',
        'run_ms': 1500,
        'contains': ['Hello', '/R\\w+y/'],
      }),
      circuit: '''
format: 1
board: uno
parts: [{id: lcd, kind: lcd1602_i2c}]
nets: [[board.5V, lcd.vcc], [board.GND, lcd.gnd], [board.A4, lcd.sda], [board.A5, lcd.scl]]
''',
      source: '''
#include <Wire.h>
#include <LiquidCrystal_I2C.h>
LiquidCrystal_I2C lcd(0x27, 16, 2);
void setup() { lcd.init(); lcd.print("Hello"); lcd.setCursor(0, 1); lcd.print("Ready"); }
void loop() {}
''',
    );
    expect(r.passed, isTrue, reason: _why(r));
  });

  test('runLessonCheck picks the chip model or the interpreter', () {
    final r = runLessonCheck(
      check({
        'kind': 'serial',
        'lines': ['hi'],
      }),
      circuit: 'format: 1\nboard: esp32s3\n',
      source: 'void setup() { Serial.begin(115200); Serial.println("hi"); } void loop() {}',
    );
    expect(r.passed, isTrue);
    final bad = runCheckOnInterpreter(
      check({
        'kind': 'serial',
        'lines': ['hi'],
      }),
      circuit: 'format: 1\nboard: esp32\n',
      source: 'void setup() { nope(); } void loop() {}',
    );
    expect(bad.passed, isFalse);
    expect(bad.sketchError, isNotNull);
  });

  test('the new keys are read, written and checked', () {
    final c = check({
      'kind': 'web',
      'url': '/',
      'status': 201,
      'contains': ['x'],
      'steps': [
        {'at_ms': 1, 'fetch': '/a'},
        {'at_ms': 2, 'publish': 't', 'value': 'v'},
        {'at_ms': 3, 'set': 'bt', 'control': 'send', 'value': 'hi'},
      ],
    });
    expect(c.toJson()['status'], 201);
    expect(c.atMs, 1500);
    expect(c.steps.map((s) => s.words), [
      'open /a in a browser',
      'publish "v" to t',
      'set bt send to hi',
    ]);
    final issues = <LessonIssue>[];
    readCheck({'kind': 'web', 'url': '/', 'at_ms': 5000}, 'c', issues);
    readCheck(
      {
        'kind': 'mqtt',
        'contains': ['/(/'],
      },
      'c',
      issues,
    );
    readCheck({'kind': 'display', 'part': 'oled'}, 'c', issues);
    readCheck(
      {
        'kind': 'serial',
        'lines': ['a'],
        'run_ms': 100000,
      },
      'c',
      issues,
    );
    readCheck(
      {
        'kind': 'serial',
        'lines': ['a'],
        'steps': [
          {'at_ms': 1, 'publish': 't', 'value': 3},
        ],
      },
      'c',
      issues,
    );
    final text = issues.map((i) => '$i').join('\n');
    expect(text, contains('Is after run_ms'));
    expect(text, contains('topic'));
    expect(text, contains('Not a pattern'));
    expect(text, contains('contains'));
    expect(text, contains('90000'));
    expect(text, contains('the text to publish'));
  });
}

String _why(CheckResult r) => [
  for (final l in r.lines) '${l.ok ? 'ok' : 'NO'} ${l.want}: ${l.got}',
  for (final p in r.problems) '${p.severity.name} ${p.code}: ${p.message}',
  if (r.sketchError != null) '${r.sketchError}',
  r.serial,
].join('\n');
