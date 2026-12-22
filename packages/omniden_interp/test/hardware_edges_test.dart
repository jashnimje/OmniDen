import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

import 'hardware_fakes.dart';

/// The less common paths of the hardware libraries.
String _run(String src, FakeHal hal, {Board? board, int ms = 3000}) {
  board ??= Board.esp32;
  final run = Sketch.compile(src, board: board).start(hal);
  run.runFor(Duration(milliseconds: ms));
  expect(run.error, isNull, reason: run.error?.describe);
  return hal.serialText;
}

SketchError _failure(String src, {Board? board}) {
  board ??= Board.esp32;
  final hal = FakeHal();
  try {
    final run = Sketch.compile(src, board: board).start(hal);
    run.runFor(const Duration(milliseconds: 100));
    if (run.error != null) return run.error!;
  } on SketchError catch (e) {
    return e;
  }
  fail('no error');
}

void main() {
  test('DallasTemperature by address, by index, and its settings', () {
    final sensor = FakeDs18b20([3, 1, 4, 1, 5, 9], celsius: 25.0625);
    final hal = OneWireHal(4, [sensor]);
    final out = _run('''
#include <DallasTemperature.h>
OneWire wire(4);
DallasTemperature ds(&wire);
DeviceAddress a;
void setup() {
  Serial.begin(115200);
  ds.begin();
  Serial.println(ds.getDS18Count());
  ds.getAddress(a, 0);
  Serial.println(ds.validAddress(a));
  Serial.println(ds.getResolution(a));
  Serial.println(ds.setResolution(a, 11));
  Serial.println(ds.getResolution(a));
  Serial.println(ds.getResolution());
  ds.setAutoSaveScratchPad(false);
  ds.setResolution(a, 10);
  Serial.println(ds.getResolution(a));
  ds.requestTemperaturesByAddress(a);
  Serial.println(ds.isConversionComplete());
  ds.requestTemperaturesByIndex(0);
  ds.requestTemperaturesByIndex(3);
  Serial.println(ds.getTemp(a));
  Serial.println(ds.getTempF(a), 2);
  Serial.println(ds.getWaitForConversion());
  Serial.println(ds.getCheckForConversion());
  Serial.println(ds.millisToWaitForConversion(11));
  Serial.println(DallasTemperature::toFahrenheit(100), 1);
  Serial.println(DallasTemperature::toCelsius(212), 1);
  Serial.println(DallasTemperature::rawToCelsius(3200), 1);
  Serial.println(DallasTemperature::rawToCelsius(-8000), 0);
  ds.setResolution(12);
  Serial.println(ds.getResolution(a));
}
void loop() { delay(1000); }
''', hal);
    expect(
      out,
      '1\n1\n12\n1\n11\n11\n10\n1\n3208\n77.11\n1\n1\n375\n212.0\n100.0\n'
      '25.0\n-127\n12\n',
    );
  });

  test('OneWire needs its pin when it is made, and Dallas needs a bus', () {
    expect(
      _failure('''
#include <OneWire.h>
OneWire w;
void setup() { w.begin(4); }
void loop() {}
''').message,
      contains('give the pin'),
    );
    expect(
      _failure('''
#include <DallasTemperature.h>
DallasTemperature ds;
void setup() { ds.begin(); }
void loop() {}
''').message,
      contains('without a OneWire bus'),
    );
  });

  test('SSD1306: a 64-wide panel, opaque big text, a flat triangle and a '
      'bitmap with its background', () {
    final screen = RecordingI2c();
    final hal = FakeHal()..i2c[0x3C] = screen;
    final out = _run(
      '''
#include <Adafruit_SSD1306.h>
Adafruit_SSD1306 small(64, 32, &Wire, -1);
Adafruit_SSD1306 wide(96, 16, &Wire, -1);
Adafruit_SSD1306 old;
const unsigned char pat[] = {0xA0};
int lit(Adafruit_SSD1306 &d) {
  int n = 0;
  for (int x = 0; x < d.width(); x++)
    for (int y = 0; y < d.height(); y++)
      if (d.getPixel(x, y)) n++;
  return n;
}
void setup() {
  Serial.begin(115200);
  small.begin(SSD1306_EXTERNALVCC, 0);
  small.setTextColor(WHITE, BLACK);
  small.setTextSize(2);
  small.fillScreen(WHITE);
  small.setCursor(0, 0);
  small.write('-');
  Serial.println(lit(small));
  small.clearDisplay();
  small.fillTriangle(0, 5, 10, 5, 4, 5, WHITE);
  small.fillTriangle(20, 0, 30, 10, 10, 10, WHITE);
  Serial.println(lit(small));
  small.clearDisplay();
  small.drawBitmap(0, 0, pat, 4, 1, WHITE, BLACK);
  Serial.println(lit(small));
  small.setRotation(1);
  small.drawPixel(1, 2, WHITE);
  Serial.println(small.getPixel(1, 2));
  small.display();
  wide.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  Serial.println(old.width());
}
void loop() { delay(1000); }
''',
      hal,
      ms: 20000,
    );
    // 2048 lit, less the 12 by 16 cell of the opaque minus but its own 20;
    // 11 for the flat triangle and 121 for the other.
    expect(out, '1876\n132\n2\n1\n128\n');
    expect(screen.writes, anyElement(equals([0x00, 0x20])));
    expect(screen.writes, anyElement(equals([0x00, 0x10])));
  });

  test('a BME280 made for SPI is refused', () {
    expect(
      _failure('''
#include <Adafruit_BME280.h>
Adafruit_BME280 bme(5);
void setup() {}
void loop() {}
''').message,
      contains('SPI'),
    );
  });

  test('a BME280 still busy after its calibration read waits, and init '
      'starts it again', () {
    final bme = FakeBme280()..busyReads = 0;
    final hal = FakeHal()..i2c[0x77] = bme;
    bme.regs[0xF3] = 0;
    final out = _run('''
#include <Adafruit_BME280.h>
Adafruit_BME280 bme;
void setup() {
  Serial.begin(115200);
  Serial.println(bme.begin());
  Serial.println(bme.init());
}
void loop() { delay(1000); }
''', hal);
    expect(out, '1\n1\n');
  });

  test('a full queue makes a sender wait for room', () {
    final out = _run('''
QueueHandle_t q;
void taker(void *p) {
  for (;;) {
    vTaskDelay(20);
    int v;
    xQueueReceive(q, &v, 0);
  }
}
void setup() {
  Serial.begin(115200);
  q = xQueueCreate(1, sizeof(int));
  int a = 1;
  xQueueSend(q, &a, 0);
  xTaskCreatePinnedToCore(taker, "t", 2048, NULL, 1, NULL, 0);
  unsigned long t = millis();
  BaseType_t ok = xQueueSend(q, &a, 100);
  Serial.printf("%d after %lu\\n", ok, millis() - t);
  BaseType_t woken;
  Serial.println(xQueueSendFromISR(q, &a, &woken));
  int v;
  Serial.println(xQueueReceiveFromISR(q, &v));
}
void loop() { delay(1000); }
''', FakeHal());
    expect(out, '1 after 20\n0\n1\n');
  });

  test('task calls with a wrong handle or a wrong task function stop with '
      'a message', () {
    expect(
      _failure('''
int notATask = 0;
void setup() { vTaskResume(&notATask); }
void loop() {}
''').message,
      contains('not a task handle'),
    );
    expect(
      _failure('''
void two(void *a, int b) {}
void setup() { xTaskCreate(two, "x", 1000, NULL, 1, NULL); }
void loop() {}
''').message,
      contains('one argument'),
    );
    expect(
      _failure('''
QueueHandle_t q;
void setup() { q = xQueueCreate(1, 4); xQueueSend(q, 5, 0); }
void loop() {}
''').message,
      contains('point at the item'),
    );
  });

  test('every board says what its chip is', () {
    expect(
      {for (final b in Board.all) b.id: b.chipModel},
      {
        'uno': 'Uno',
        'nano': 'Nano',
        'esp32': 'ESP32-D0WD-V3',
        'esp32s3': 'ESP32-S3',
        'esp32c3': 'ESP32-C3',
        'esp8266': 'ESP8266',
        'd1_mini': 'ESP8266',
        'pico_w': 'RP2040',
        'pico2_w': 'RP2350',
      },
    );
    expect(Board.esp32s3.pinModeFor(0x09), PinMode.inputPulldown);
    expect(Board.esp32s3.interruptModeFor(4), InterruptMode.low);
  });
}
