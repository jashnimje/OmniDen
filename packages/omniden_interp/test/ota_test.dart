import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// ArduinoOTA takes an upload the network sends: its callbacks run in
/// order, and the board restarts once the new sketch is in.
void main() {
  const sketch = '''
#include <WiFi.h>
#include <ArduinoOTA.h>
void setup() {
  Serial.begin(115200);
  ArduinoOTA.setHostname("omniden-ota");
  ArduinoOTA.setPassword("change-me-123");
  ArduinoOTA.onStart([]() { Serial.println("start"); });
  ArduinoOTA.onProgress([](unsigned int done, unsigned int total) {
    Serial.print("progress: ");
    Serial.println(done * 100UL / total);
  });
  ArduinoOTA.onEnd([]() { Serial.println("end"); });
  ArduinoOTA.onError([](ota_error_t error) {
    Serial.print("error ");
    Serial.println((int)error);
  });
  ArduinoOTA.begin();
}
void loop() { ArduinoOTA.handle(); }
''';

  test('an upload with the right password runs start, progress and end, '
      'then restarts the board', () {
    final net = FakeNetwork();
    final hal = FakeHal(network: net);
    final run = Sketch.compile(sketch, board: Board.esp32).start(hal);
    run.runFor(const Duration(milliseconds: 50));
    expect(hal.restarts, 0);
    net.sendOta(
      3232,
      const SimOtaUpload(size: 1000, password: 'change-me-123'),
    );
    run.runFor(const Duration(seconds: 3));
    expect(run.error, isNull, reason: run.error?.describe);
    expect(hal.serialText.trim().split('\n'), [
      'start',
      for (var p = 10; p <= 100; p += 10) 'progress: $p',
      'end',
    ]);
    expect(net.otaEvents.first, 'start');
    expect(net.otaEvents.last, 'end');
    expect(hal.restarts, 1);
  });

  test('a wrong password runs the error callback with OTA_AUTH_ERROR and '
      'keeps the sketch', () {
    final net = FakeNetwork();
    final hal = FakeHal(network: net);
    final run = Sketch.compile(sketch, board: Board.esp32).start(hal);
    run.runFor(const Duration(milliseconds: 50));
    net.sendOta(3232, const SimOtaUpload(size: 1000, password: 'wrong'));
    run.runFor(const Duration(seconds: 1));
    expect(hal.serialText.trim(), 'error 0');
    expect(hal.restarts, 0);
  });
}
