import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// A board on the interpreter, with [parts] and [nets] as YAML lists.
Simulation board(
  String id,
  String sketch, {
  String parts = '[]',
  String nets = '[]',
  String extra = '',
}) => Simulation.load(
  'format: 1\nboard: $id\nparts: $parts\nnets: $nets\n$extra',
  sketch: sketch,
);

void main() {
  test('every board with no chip model runs a sketch on the interpreter', () {
    for (final id in [
      'esp32',
      'esp32s3',
      'esp32c3',
      'esp8266',
      'd1_mini',
      'pico_w',
      'pico2_w',
    ]) {
      final sim = board(id, '''
void setup() { Serial.begin(115200); Serial.println("hello"); }
void loop() {}
''');
      sim.runFor(const Duration(milliseconds: 20));
      expect(sim.serialText, 'hello\r\n', reason: id);
      expect(sim.interpreted, isTrue);
      expect(sim.simulatorNote, contains('not the real chip'));
      expect(sim.chip!.instructions, greaterThan(0));
    }
  });

  test('the Uno names its chip model, and runs edited code too', () {
    final sim = board('uno', '''
void setup() { Serial.begin(9600); int x = 30000; x += 10000; Serial.println(x); }
void loop() {}
''');
    sim.runFor(const Duration(milliseconds: 20));
    expect(sim.serialText, '-25536\r\n');
    expect(boardById('uno')!.simulatorNote, contains('model of the chip'));
    expect(
      Simulation.load('format: 1\nboard: esp32\nparts: []\nnets: []\n')
          .simulatorNote,
      contains('not the real chip'),
    );
  });

  test('a sketch that does not compile leaves the circuit running', () {
    final sim = board('esp32', 'void setup() { nope(); } void loop() {}');
    expect(sim.sketchError, isNotNull);
    expect(sim.chip, isNull);
    sim.runFor(const Duration(milliseconds: 5));
    expect(sim.timeNs, 5 * nsPerMs);
  });

  test('an ESP32 blinks an LED at 3.3 V behind its output resistance', () {
    final sim = board(
      'esp32',
      '''
const int LED = 2;
void setup() { pinMode(LED, OUTPUT); }
void loop() { digitalWrite(LED, HIGH); delay(500); digitalWrite(LED, LOW); delay(500); }
''',
      parts: '[{id: r1, kind: resistor, props: {ohms: 100}}, {id: led1, kind: led}]',
      nets:
          '[[board.IO2, r1.a], [r1.b, led1.anode], [led1.cathode, board.GND]]',
    );
    sim.runFor(const Duration(milliseconds: 250));
    final ma = sim.partState('led1')['current_ma'] as double;
    // (3.3 - 1.8) / (100 + 33 + 10) = 10.5 mA.
    expect(ma, closeTo(10.5, 0.5));
    sim.runFor(const Duration(milliseconds: 500));
    expect(sim.partState('led1')['on'], isFalse);
    final rises = sim.history(2).where((c) => c.level == true).length;
    expect(rises, 1);
  });

  test('a knob on 3V3 reads across 12 bits at the default 11 dB', () {
    final sim = board(
      'esp32',
      '''
void setup() { Serial.begin(115200); }
void loop() { Serial.println(analogRead(34)); Serial.println(analogReadMilliVolts(34)); delay(100); }
''',
      parts: '[{id: pot, kind: knob, props: {position: 0.5}}]',
      nets: '[[board.3V3, pot.a], [pot.wiper, board.IO34], [pot.b, board.GND]]',
    );
    sim.runFor(const Duration(milliseconds: 50));
    final lines = sim.serialText.trim().split('\r\n');
    // The wiper sits at 1.65 V: (1.65 - 0.15) / (3.1 - 0.15) x 4096.
    expect(int.parse(lines[0]), closeTo(2082, 3));
    expect(int.parse(lines[1]), closeTo(1650, 2));
    sim.control('pot', 'position', 0.0);
    sim.runFor(const Duration(milliseconds: 100));
    // At the top of its range the ADC holds at full scale.
    expect(sim.serialText.trim().split('\r\n')[2], '4095');
  });

  test('attenuation narrows the range, and ADC2 cannot read with Wi-Fi on', () {
    final sim = board(
      'esp32',
      '''
#include <WiFi.h>
void setup() {
  Serial.begin(115200);
  analogSetPinAttenuation(34, ADC_0db);
  Serial.println(analogRead(34));
  Serial.println(analogRead(4));
  WiFi.begin("Home", "password1");
  while (WiFi.status() != WL_CONNECTED) delay(100);
  Serial.println(analogRead(4));
}
void loop() {}
''',
      parts: '[{id: a, kind: resistor, props: {ohms: 10000}}, {id: b, kind: resistor, props: {ohms: 10000}}]',
      nets: '[[board.3V3, a.a], [a.b, b.a, board.IO34, board.IO4], [b.b, board.GND]]',
      extra: 'network: {wifi: [{ssid: Home, password: password1}]}',
    );
    sim.runFor(const Duration(seconds: 3));
    final lines = sim.serialText.trim().split('\r\n');
    expect(lines[0], '4095');
    expect(int.parse(lines[1]), closeTo(2082, 3));
    expect(lines[2], '0');
    expect(sim.problems.map((p) => p.code), contains('adc2_with_wifi'));
  });

  test('LEDC drives the pin at its frequency and duty', () {
    final sim = board('esp32', '''
void setup() { ledcAttach(18, 5000, 8); ledcWrite(18, 64); }
void loop() {}
''');
    sim.historyLimit = 100000;
    sim.runFor(const Duration(milliseconds: 20));
    final h = sim.history(18).where((c) => c.time > 10 * nsPerMs).toList();
    final rises = h.where((c) => c.level == true).toList();
    expect(rises.length, closeTo(50, 1));
    final first = h.indexWhere((c) => c.level == true);
    final high = h[first + 1].time - h[first].time;
    // A quarter of a 200 us period.
    expect(high, 50 * nsPerUs);
  });

  test('the DAC sets a voltage, and a digital write takes the pin back', () {
    final sim = board(
      'esp32',
      '''
void setup() { dacWrite(25, 128); delay(10); pinMode(25, OUTPUT); digitalWrite(25, LOW); }
void loop() {}
''',
      parts: '[{id: r, kind: resistor, props: {ohms: 1000000}}]',
      nets: '[[board.IO25, r.a], [r.b, board.GND]]',
    );
    sim.runFor(const Duration(milliseconds: 5));
    expect(sim.wiring.pins[25]!.volts, closeTo(1.65, 0.01));
    sim.runFor(const Duration(milliseconds: 10));
    expect(sim.wiring.pins[25]!.volts, lessThan(0.01));
  });

  test('a touch pad lowers the ESP32 reading and raises the S3 one', () {
    const sketch = '''
void setup() { Serial.begin(115200); }
void loop() { Serial.println(touchRead(4)); delay(100); }
''';
    for (final (id, lowers) in [('esp32', true), ('esp32s3', false)]) {
      final sim = board(
        id,
        sketch,
        parts: '[{id: pad, kind: touch_pad}]',
        nets: '[[board.${id == 'esp32' ? 'IO4' : '4'}, pad.pad]]',
      );
      sim.runFor(const Duration(milliseconds: 50));
      sim.control('pad', 'touched', true);
      sim.runFor(const Duration(milliseconds: 100));
      final v = sim.serialText.trim().split('\r\n').map(int.parse).toList();
      expect(v[1] < v[0], lowers, reason: id);
    }
  });

  test('an input-only pin refuses OUTPUT and a missing pin is named', () {
    final sim = board('esp32', '''
void setup() { pinMode(35, OUTPUT); digitalWrite(35, HIGH); pinMode(41, OUTPUT); }
void loop() {}
''');
    sim.runFor(const Duration(milliseconds: 5));
    expect(sim.wiring.pins[35]!.isOutput, isFalse);
    final codes = sim.problems.map((p) => p.code).toSet();
    expect(codes, containsAll(['input_only_output', 'no_such_pin']));
  });

  test('deep sleep restarts the sketch with its RTC memory and the cause', () {
    final sim = board('esp32', '''
RTC_DATA_ATTR int boots = 0;
void setup() {
  Serial.begin(115200);
  boots++;
  Serial.print("boot "); Serial.print(boots);
  Serial.print(" cause "); Serial.println((int)esp_sleep_get_wakeup_cause());
  esp_sleep_enable_timer_wakeup(1000000);
  esp_deep_sleep_start();
}
void loop() {}
''');
    sim.runFor(const Duration(milliseconds: 2500));
    expect(
      sim.serialText,
      'boot 1 cause 0\r\nboot 2 cause 4\r\nboot 3 cause 4\r\n',
    );
    expect((sim.chip! as InterpretedChip).restarts, 2);
  });

  test('a pin wakes an ESP32 from deep sleep', () {
    final sim = board(
      'esp32',
      '''
void setup() {
  Serial.begin(115200);
  Serial.println((int)esp_sleep_get_wakeup_cause());
  esp_sleep_enable_ext0_wakeup(GPIO_NUM_33, 0);
  esp_deep_sleep_start();
}
void loop() {}
''',
      parts: '[{id: btn, kind: button}, {id: up, kind: resistor, props: {ohms: 10000}}]',
      nets:
          '[[board.IO33, btn.a, up.a], [up.b, board.3V3], [btn.b, board.GND]]',
    );
    sim.runFor(const Duration(milliseconds: 300));
    expect((sim.chip! as InterpretedChip).asleep, isTrue);
    sim.control('btn', 'pressed', true);
    sim.runFor(const Duration(microseconds: 1500));
    sim.control('btn', 'pressed', false);
    sim.runFor(const Duration(milliseconds: 5));
    expect(sim.serialText, startsWith('0\r\n2\r\n'));
    final woken = sim.serialText;
    // The wake pin is a level: once it is let go the board stays asleep.
    sim.runFor(const Duration(milliseconds: 50));
    expect(sim.serialText, woken);
  });

  test('an ESP8266 sleeps for good unless D0 is wired to RST', () {
    const sketch = '''
void setup() { Serial.begin(115200); Serial.println("up"); ESP.deepSleep(500000); }
void loop() {}
''';
    final alone = board('esp8266', sketch);
    alone.runFor(const Duration(seconds: 2));
    expect(alone.serialText, 'up\r\n');
    expect(alone.problems.map((p) => p.code), contains('never_wakes'));
    final wired = board('esp8266', sketch, nets: '[[board.D0, board.RST]]');
    wired.runFor(const Duration(milliseconds: 1200));
    expect(wired.serialText, 'up\r\nup\r\nup\r\n');
  });

  test('ESP.restart starts again, and Preferences survive it and a reset', () {
    final sim = board('esp32', '''
#include <Preferences.h>
Preferences prefs;
void setup() {
  Serial.begin(115200);
  prefs.begin("app", false);
  int n = prefs.getInt("starts", 0) + 1;
  prefs.putInt("starts", n);
  prefs.end();
  Serial.println(n);
  if (n < 3) ESP.restart();
}
void loop() {}
''');
    sim.runFor(const Duration(milliseconds: 100));
    expect(sim.serialText, '1\r\n2\r\n3\r\n');
    sim.reset();
    sim.runFor(const Duration(milliseconds: 50));
    expect(sim.serialText, '4\r\n');
    expect(sim.nvs.read('app', 'starts')!.value, 4);
  });

  test('the EEPROM emulation keeps its bytes across a reset', () {
    final sim = board('esp8266', '''
#include <EEPROM.h>
void setup() {
  Serial.begin(115200); EEPROM.begin(16);
  EEPROM.write(0, EEPROM.read(0) + 1); EEPROM.commit();
  Serial.println(EEPROM.read(0));
}
void loop() {}
''');
    sim.runFor(const Duration(milliseconds: 20));
    sim.reset();
    sim.runFor(const Duration(milliseconds: 20));
    expect(sim.serialText, '1\r\n');
  });

  test('Serial2 on its pins talks to an HC-05 at pin level', () {
    final sim = board(
      'esp32',
      '''
void setup() { Serial.begin(115200); Serial2.begin(9600, SERIAL_8N1, 16, 17); delay(5); Serial2.print("hi"); }
void loop() { while (Serial2.available()) Serial.write(Serial2.read()); }
''',
      parts: '[{id: bt, kind: hc05}]',
      nets: '[[board.5V, bt.vcc], [board.GND, bt.gnd], [bt.txd, board.IO16], [bt.rxd, board.IO17]]',
    );
    sim.control('bt', 'connected', true);
    sim.runFor(const Duration(milliseconds: 30));
    sim.control('bt', 'send', 'ok');
    sim.runFor(const Duration(milliseconds: 30));
    expect(sim.partState('bt')['received'], 'hi');
    expect(sim.serialText, 'ok');
  });

  test('the serial monitor reaches the sketch', () {
    final sim = board('esp32', '''
void setup() { Serial.begin(115200); }
void loop() { if (Serial.available()) { Serial.write(Serial.read() + 1); } }
''');
    sim.runFor(const Duration(milliseconds: 5));
    sim.writeSerial('abc');
    sim.runFor(const Duration(milliseconds: 5));
    expect(sim.serialText, 'bcd');
  });

  test('a DHT22, a strip and the I2C LCD answer the interpreted libraries', () {
    final sim = board(
      'esp32',
      '''
#include <DHT.h>
#include <Adafruit_NeoPixel.h>
DHT dht(4, DHT22);
Adafruit_NeoPixel strip(2, 5, NEO_GRB + NEO_KHZ800);
void setup() {
  Serial.begin(115200); dht.begin(); strip.begin();
  strip.setPixelColor(1, strip.Color(255, 0, 0)); strip.show();
  delay(2000);
  Serial.println(dht.readTemperature(), 1);
}
void loop() {}
''',
      parts: '[{id: t, kind: dht22, props: {temperature: 21.5}}, {id: s, kind: led_strip, props: {count: 2}}]',
      nets: '[[board.3V3, t.vcc], [board.GND, t.gnd, s.gnd], [t.data, board.IO4], [board.5V, s.vcc], [s.din, board.IO5]]',
    );
    sim.runFor(const Duration(milliseconds: 2100));
    expect(sim.serialText, '21.5\r\n');
    expect(sim.partState('s')['colors'], ['#000000', '#ff0000']);
  });

  test('step runs a microsecond, and a stopped sketch is reported', () {
    final sim = board('esp32', '''
int a[2];
void setup() { a[5] = 1; }
void loop() {}
''');
    sim.step();
    expect(sim.timeNs, nsPerUs);
    sim.runFor(const Duration(milliseconds: 5));
    expect(sim.chip!.halted, isNotNull);
    expect(sim.sketchError, isNotNull);
    expect(sim.chip!.clockHz, greaterThan(1e6));
    expect(sim.chip!.eeprom, isNotEmpty);
  });
}
