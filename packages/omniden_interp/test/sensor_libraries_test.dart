import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

import 'hardware_fakes.dart';

String _run(String src, FakeHal hal, {Board? board, int ms = 3000}) {
  board ??= Board.esp32;
  final run = Sketch.compile(src, board: board).start(hal);
  run.runFor(Duration(milliseconds: ms));
  expect(run.error, isNull, reason: run.error?.describe);
  return hal.serialText;
}

void main() {
  group('OneWire and DallasTemperature on the pin', () {
    test('a DS18B20 is found by the search and read, with the timing the '
        'library uses', () {
      final sensor = FakeDs18b20([0x11, 0x22, 0x33, 0x44, 0x55, 0x66]);
      final hal = OneWireHal(27, [sensor]);
      final out = _run('''
#include <OneWire.h>
#include <DallasTemperature.h>
OneWire oneWire(27);
DallasTemperature sensors(&oneWire);
void setup() {
  Serial.begin(115200);
  sensors.begin();
  Serial.println(sensors.getDeviceCount());
  Serial.println(sensors.getResolution());
  unsigned long t = millis();
  sensors.requestTemperatures();
  Serial.println(millis() - t >= 700 ? "waited" : "fast");
  Serial.println(sensors.getTempCByIndex(0), 2);
  Serial.println(sensors.getTempFByIndex(0), 1);
  DeviceAddress a;
  Serial.println(sensors.getAddress(a, 0));
  Serial.println(a[0], HEX);
  Serial.println(sensors.isConnected(a));
  Serial.println(sensors.getTempC(a), 1);
  Serial.println(sensors.getTempCByIndex(1), 0);
}
void loop() { delay(1000); }
''', hal);
      expect(out, '1\n12\nwaited\n21.50\n70.7\n1\n28\n1\n21.5\n-127\n');
      expect(hal.log.first, 'reset');
      expect(hal.log, contains('read 0'));
    });

    test('setResolution writes the scratchpad, and the conversion polls end '
        'early when the sensor is quick', () {
      final sensor = FakeDs18b20([1, 2, 3, 4, 5, 6], conversionUs: 90000);
      final hal = OneWireHal(4, [sensor]);
      final out = _run('''
#include <OneWire.h>
#include <DallasTemperature.h>
OneWire wire(4);
DallasTemperature ds(&wire);
void setup() {
  Serial.begin(115200);
  ds.begin();
  ds.setResolution(9);
  Serial.println(ds.getResolution());
  unsigned long t = millis();
  ds.requestTemperatures();
  unsigned long took = millis() - t;
  Serial.println(took >= 90 && took < 200 ? "polled" : "fixed");
  ds.setCheckForConversion(false);
  t = millis();
  ds.requestTemperatures();
  Serial.println(millis() - t);
  ds.setWaitForConversion(false);
  t = millis();
  ds.requestTemperatures();
  Serial.println(millis() - t < 5 ? "no wait" : "waited");
  Serial.println(ds.millisToWaitForConversion());
  Serial.println(ds.isParasitePowerMode());
}
void loop() { delay(1000); }
''', hal);
      expect(sensor.resolutionByte, 0x1F);
      // 94 ms of conversion, plus the reset and the command on the wire.
      expect(out, '9\npolled\n96\nno wait\n94\n0\n');
    });

    test('two sensors are told apart by the search, the one with a 0 at the '
        'first bit they differ in found first', () {
      final a = FakeDs18b20([0x10, 0, 0, 0, 0, 1], celsius: 18);
      final b = FakeDs18b20([0x20, 0, 0, 0, 0, 2], celsius: 30.25);
      final hal = OneWireHal(5, [a, b]);
      final out = _run('''
#include <OneWire.h>
#include <DallasTemperature.h>
OneWire wire(5);
DallasTemperature ds(&wire);
void setup() {
  Serial.begin(115200);
  ds.begin();
  Serial.println(ds.getDeviceCount());
  ds.requestTemperatures();
  Serial.println(ds.getTempCByIndex(0), 2);
  Serial.println(ds.getTempCByIndex(1), 2);
}
void loop() { delay(1000); }
''', hal);
      expect(out, '2\n30.25\n18.00\n');
    });

    test('the OneWire calls by hand: search, select, read and crc8', () {
      final sensor = FakeDs18b20([9, 8, 7, 6, 5, 4], celsius: -10.5);
      final hal = OneWireHal(15, [sensor]);
      final out = _run('''
#include <OneWire.h>
OneWire ds(15);
void setup() {
  Serial.begin(115200);
  byte addr[8];
  ds.reset_search();
  Serial.println(ds.search(addr));
  Serial.println(OneWire::crc8(addr, 7) == addr[7]);
  Serial.println(ds.search(addr));
  Serial.println(ds.reset());
  ds.select(addr);
  ds.write(0xBE);
  byte data[9];
  ds.read_bytes(data, 9);
  int16_t raw = (data[1] << 8) | data[0];
  Serial.println(raw / 16.0, 1);
  Serial.println(OneWire::crc8(data, 8) == data[8]);
  ds.reset();
  ds.skip();
  ds.write(0x44, 1);
  ds.depower();
  byte bytes[2] = {0xCC, 0xBE};
  ds.reset();
  ds.write_bytes(bytes, 2);
  Serial.println(ds.read() == data[0]);
  ds.target_search(0x28);
  Serial.println(ds.search(addr));
}
void loop() { delay(1000); }
''', hal);
      expect(out, '1\n1\n0\n1\n-10.5\n1\n1\n1\n');
    });

    test('with nothing on the wire, no device and the disconnected value', () {
      final out = _run('''
#include <OneWire.h>
#include <DallasTemperature.h>
OneWire wire(27);
DallasTemperature ds(&wire);
void setup() {
  Serial.begin(115200);
  ds.begin();
  Serial.println(ds.getDeviceCount());
  ds.requestTemperatures();
  Serial.println(ds.getTempCByIndex(0) == DEVICE_DISCONNECTED_C);
}
void loop() { delay(1000); }
''', FakeHal());
      expect(out, '0\n1\n');
    });
  });

  group('Adafruit_BME280 over I2C', () {
    test('begin reads the chip id and calibration, and the readings match '
        'the datasheet example', () {
      final bme = FakeBme280();
      final hal = FakeHal()..i2c[0x76] = bme;
      final out = _run('''
#include <Wire.h>
#include <Adafruit_BME280.h>
Adafruit_BME280 bme;
void setup() {
  Serial.begin(115200);
  Wire.begin(21, 22);
  Serial.println(bme.begin(0x77, &Wire));
  Serial.println(bme.begin(0x76, &Wire));
  Serial.println(bme.sensorID(), HEX);
  Serial.println(bme.readTemperature(), 2);
  Serial.println(bme.readPressure(), 2);
  Serial.println(bme.readHumidity(), 2);
  Serial.println(bme.readAltitude(1013.25), 1);
  bme.setTemperatureCompensation(1.0);
  Serial.println(bme.readTemperature(), 2);
  Serial.println(bme.getTemperatureCompensation(), 2);
}
void loop() { delay(1000); }
''', hal);
      final lines = out.split('\n');
      // The library divides where the datasheet shifts, so its pressure is
      // 100653.28 Pa for the datasheet's example, where the datasheet has
      // 100653.27.
      expect(lines.sublist(0, 5), ['0', '1', '60', '25.08', '100653.28']);
      final h = double.parse(lines[5]);
      expect(h, inInclusiveRange(0, 100));
      expect(double.parse(lines[6]), closeTo(56.0, 2.0));
      expect(lines.sublist(7, 9), ['26.08', '1.00']);
      // An empty write first: the library checks something answers.
      expect(bme.writes.take(2), [
        <int>[],
        [0xD0],
      ]);
      expect(bme.writes, anyElement(equals([0xE0, 0xB6])));
      expect(
        bme.writes,
        containsAllInOrder([
          [0xF4, 0x00],
          [0xF2, 0x05],
          [0xF5, 0x00],
          [0xF4, 0xB7],
        ]),
      );
    });

    test('forced mode takes one measurement on request', () {
      final bme = FakeBme280()..busyReads = 0;
      final hal = FakeHal()..i2c[0x77] = bme;
      final out = _run('''
#include <Adafruit_BME280.h>
Adafruit_BME280 bme;
void setup() {
  Serial.begin(115200);
  bme.begin();
  Serial.println(bme.takeForcedMeasurement());
  bme.setSampling(Adafruit_BME280::MODE_FORCED, Adafruit_BME280::SAMPLING_X1,
                  Adafruit_BME280::SAMPLING_X1, Adafruit_BME280::SAMPLING_NONE,
                  Adafruit_BME280::FILTER_OFF);
  Serial.println(bme.takeForcedMeasurement());
  Serial.println(isnan(bme.readHumidity()));
  Serial.println(bme.seaLevelForAltitude(100, 1000), 1);
}
void loop() { delay(1000); }
''', hal);
      expect(out, '0\n1\n1\n1011.9\n');
      expect(bme.writes, anyElement(equals([0xF4, 0x25])));
    });

    test('a chip that is not a BME280 is refused', () {
      final hal = FakeHal()..i2c[0x76] = FakeBme280(chipId: 0x58);
      final out = _run(
        '''
#include <Adafruit_BME280.h>
Adafruit_BME280 bme;
void setup() { Serial.begin(9600); Serial.println(bme.begin(0x76)); }
void loop() {}
''',
        hal,
        board: Board.uno,
        ms: 300,
      );
      expect(out, '0\n');
    });
  });

  group('Adafruit_SSD1306 and its graphics', () {
    test('begin sends the library\'s init sequence', () {
      final screen = RecordingI2c();
      final hal = FakeHal()..i2c[0x3C] = screen;
      _run(
        '''
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
Adafruit_SSD1306 display(128, 64, &Wire, -1);
void setup() { display.begin(SSD1306_SWITCHCAPVCC, 0x3C); }
void loop() {}
''',
        hal,
        ms: 10,
      );
      expect(screen.writes, [
        [0x00, 0xAE, 0xD5, 0x80, 0xA8],
        [0x00, 63],
        [0x00, 0xD3, 0x00, 0x40, 0x8D],
        [0x00, 0x14],
        [0x00, 0x20, 0x00, 0xA1, 0xC8],
        [0x00, 0xDA],
        [0x00, 0x12],
        [0x00, 0x81],
        [0x00, 0xCF],
        [0x00, 0xD9],
        [0x00, 0xF1],
        [0x00, 0xDB, 0x40, 0xA4, 0xA6, 0x2E, 0xAF],
      ]);
    });

    List<int> frame(RecordingI2c s) {
      final data = <int>[];
      for (final w in s.writes) {
        if (w.first == 0x40) data.addAll(w.skip(1));
      }
      return data.sublist(data.length - 1024);
    }

    test('display sends the buffer in Wire-sized chunks, and text uses the '
        'classic font', () {
      final screen = RecordingI2c();
      final hal = FakeHal()..i2c[0x3C] = screen;
      _run(
        '''
#include <Adafruit_SSD1306.h>
Adafruit_SSD1306 display(128, 64, &Wire, -1);
void setup() {
  display.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  display.clearDisplay();
  display.setTextColor(SSD1306_WHITE);
  display.setCursor(0, 0);
  display.print("A");
  display.display();
}
void loop() {}
''',
        hal,
        ms: 10,
      );
      final chunks = screen.writes.where((w) => w.first == 0x40).toList();
      expect(chunks.length, 9);
      expect(chunks.first.length, 128);
      final f = frame(screen);
      expect(f.sublist(0, 6), [0x7C, 0x12, 0x11, 0x12, 0x7C, 0x00]);
      expect(
        screen.writes,
        containsAllInOrder([
          [0x00, 0x22, 0x00, 0xFF, 0x21],
          [0x00, 0],
          [0x00, 127],
        ]),
      );
    });

    test('on the Uno the chunks are 32 bytes', () {
      final screen = RecordingI2c();
      final hal = FakeHal()..i2c[0x3C] = screen;
      _run(
        '''
#include <Adafruit_SSD1306.h>
Adafruit_SSD1306 display(128, 32, &Wire, -1);
void setup() { display.begin(SSD1306_SWITCHCAPVCC, 0x3C); display.display(); }
void loop() {}
''',
        hal,
        board: Board.uno,
        ms: 50,
      );
      final chunks = screen.writes.where((w) => w.first == 0x40).toList();
      expect(chunks.map((c) => c.length).toSet(), {32, 17});
      expect(screen.writes[1], [0x00, 31]);
    });

    test('shapes, size, background, wrap and rotation draw the library\'s '
        'pixels', () {
      final screen = RecordingI2c();
      final hal = FakeHal()..i2c[0x3C] = screen;
      final out = _run(
        '''
#include <Adafruit_SSD1306.h>
Adafruit_SSD1306 display(128, 64, &Wire, -1);
const unsigned char dot[] = {0x80, 0x00};
int lit() {
  int n = 0;
  for (int x = 0; x < display.width(); x++)
    for (int y = 0; y < display.height(); y++)
      if (display.getPixel(x, y)) n++;
  return n;
}
void setup() {
  Serial.begin(115200);
  display.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  display.drawPixel(5, 5, WHITE);
  Serial.println(lit());
  display.drawPixel(5, 5, SSD1306_INVERSE);
  display.drawLine(0, 0, 9, 3, WHITE);
  Serial.println(lit());
  display.clearDisplay();
  display.drawRect(0, 0, 10, 5, WHITE);
  Serial.println(lit());
  display.fillRect(0, 0, 10, 5, WHITE);
  Serial.println(lit());
  display.fillRect(0, 0, 10, 5, BLACK);
  display.drawCircle(30, 30, 5, WHITE);
  Serial.println(lit());
  display.fillCircle(30, 30, 5, WHITE);
  Serial.println(lit());
  display.clearDisplay();
  display.drawRoundRect(0, 0, 20, 10, 3, WHITE);
  Serial.println(lit());
  display.fillRoundRect(0, 0, 20, 10, 3, WHITE);
  Serial.println(lit());
  display.clearDisplay();
  display.drawTriangle(0, 0, 10, 0, 0, 10, WHITE);
  Serial.println(lit());
  display.fillTriangle(0, 0, 10, 0, 0, 10, WHITE);
  Serial.println(lit());
  display.clearDisplay();
  display.drawBitmap(3, 4, dot, 9, 1, WHITE);
  Serial.println(display.getPixel(3, 4));
  display.drawFastHLine(0, 60, 8, WHITE);
  display.drawFastVLine(120, 0, 4, WHITE);
  display.clearDisplay();
  display.print("x");
  Serial.println(lit());
  display.setTextColor(WHITE, BLACK);
  display.fillScreen(WHITE);
  display.setCursor(0, 0);
  display.setTextSize(2);
  display.print("i");
  Serial.println(display.getCursorX());
  display.setTextSize(1);
  display.setCursor(124, 0);
  display.print("ab");
  Serial.println(display.getCursorY());
  display.setTextWrap(false);
  display.println();
  Serial.println(display.getCursorY());
  display.setRotation(1);
  Serial.println(display.width());
  Serial.println(display.getRotation());
  display.clearDisplay();
  display.drawPixel(0, 0, WHITE);
  display.setRotation(0);
  Serial.println(display.getPixel(127, 0));
  display.setRotation(2);
  display.drawPixel(0, 0, WHITE);
  display.setRotation(0);
  Serial.println(display.getPixel(127, 63));
  display.setRotation(3);
  Serial.println(display.getPixel(0, 0) + display.getPixel(127, 63));
  display.cp437(true);
  display.drawChar(0, 0, 'Z', WHITE, BLACK, 1);
  display.invertDisplay(true);
  display.dim(true);
  display.startscrollright(0, 7);
  display.stopscroll();
}
void loop() {}
''',
        hal,
        ms: 20000,
      );
      expect(out.split('\n').where((l) => l.isNotEmpty).toList(), [
        '1',
        '10',
        '26',
        '50',
        // The circle and the rounded corners as the graphics library's
        // midpoint code draws them, checked against a transliteration of
        // its C source.
        '28',
        '97',
        '48',
        '188',
        '30',
        '66',
        '1',
        // Text in the default colour 0xFFFF draws nothing on this display.
        '0',
        '12',
        '8',
        '16',
        '64',
        '1',
        '1',
        '1',
        '0',
      ]);
      expect(
        screen.writes,
        containsAllInOrder([
          [0x00, 0xA7],
          [0x00, 0x81],
          [0x00, 0x00],
          [0x00, 0x26, 0x00],
          [0x00, 0x00, 0xFF, 0x2F],
          [0x00, 0x2E],
        ]),
      );
    });
  });

  group('rotary encoders', () {
    /// Turns an encoder on pins [a] and [b] [steps] quarter steps, one every
    /// millisecond from [fromMs], clockwise for positive.
    void turn(FakeHal hal, int a, int b, int steps, {int fromMs = 10}) {
      const cw = [(false, false), (true, false), (true, true), (false, true)];
      var at = fromMs * 1000;
      for (var i = 1; i <= steps.abs(); i++) {
        final (la, lb) = cw[(steps > 0 ? i : -i) % 4];
        hal.setInputAt(at, a, la);
        hal.setInputAt(at, b, lb);
        at += 1000;
      }
    }

    test('Encoder counts four a cycle through interrupts', () {
      final hal = FakeHal()
        ..inputs[14] = false
        ..inputs[12] = false;
      turn(hal, 14, 12, 8);
      final out = _run(
        '''
#include <Encoder.h>
Encoder knob(14, 12);
void setup() { Serial.begin(115200); }
void loop() {
  static long last = 0;
  long now = knob.read();
  if (now != last) { last = now; }
  if (millis() == 30) { Serial.println(knob.read()); Serial.println(knob.readAndReset()); Serial.println(knob.read()); knob.write(5); Serial.println(knob.read()); delay(1); }
}
''',
        hal,
        board: Board.esp8266,
        ms: 40,
      );
      expect(out, '-8\n-8\n0\n5\n');
      expect(hal.modes[14], PinMode.inputPullup);
    });

    test('on Uno pins with no interrupt the count moves when it is read', () {
      final hal = FakeHal()
        ..inputs[4] = false
        ..inputs[5] = false;
      turn(hal, 4, 5, 1);
      final out = _run(
        '''
#include <Encoder.h>
Encoder knob(4, 5);
void setup() { Serial.begin(9600); delay(20); Serial.println(knob.read()); }
void loop() {}
''',
        hal,
        board: Board.uno,
        ms: 30,
      );
      expect(out, '-1\n');
    });

    test('ESP32Encoder in full, half and single-edge modes', () {
      final hal = FakeHal();
      for (final p in [26, 27, 32, 33, 18, 19]) {
        hal.inputs[p] = false;
      }
      turn(hal, 27, 26, -8);
      turn(hal, 32, 33, -8);
      turn(hal, 18, 19, -8);
      final out = _run(
        '''
#include <ESP32Encoder.h>
ESP32Encoder full, half, single;
void setup() {
  Serial.begin(115200);
  ESP32Encoder::useInternalWeakPullResistors = puType::up;
  full.attachFullQuad(27, 26);
  half.attachHalfQuad(32, 33);
  single.attachSingleEdge(18, 19);
  full.clearCount();
  delay(30);
  Serial.println((long)full.getCount());
  Serial.println((long)half.getCount());
  Serial.println((long)single.getCount());
  full.setCount(100);
  Serial.println((long)full.getCount());
  full.pauseCount();
  full.resumeCount();
  Serial.println(full.isAttached());
  full.detach();
  Serial.println(full.isAttached());
  Serial.println((long)full.getCountRaw());
}
void loop() {}
''',
        hal,
        ms: 40,
      );
      expect(out, '8\n4\n2\n100\n1\n0\n100\n');
      expect(hal.modes[27], PinMode.inputPullup);
    });
  });
}
