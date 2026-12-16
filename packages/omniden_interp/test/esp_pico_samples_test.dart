import 'dart:convert';
import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// The samples for the ESP32, the ESP8266 and the Pico W have no chip
/// model, so the interpreter is what runs their source in a test. Each one
/// either runs on its board for three simulated seconds with no error, or
/// names the one library the interpreter has no model of yet.
void main() {
  final dir = Directory('../omniden_app/assets/samples');
  if (!dir.existsSync()) {
    test(
      'samples',
      () {},
      skip: 'the app samples are not next to this package',
    );
    return;
  }
  final index =
      jsonDecode(File('${dir.path}/index.json').readAsStringSync()) as Map;

  /// The libraries a sample uses that the interpreter has no model of, by
  /// sample and board. A model landing moves the sample to running, and
  /// this list then shrinks.
  const needsModel = {
    'bme280': 'Adafruit_BME280.h',
    'ds18b20': 'OneWire.h',
    'ir_send': {
      'esp32': 'IRremoteESP8266.h',
      'esp8266': 'IRremoteESP8266.h',
      'pico_w': 'IRremote.hpp',
    },
    'ir_receive': {
      'esp32': 'IRremoteESP8266.h',
      'esp8266': 'IRremoteESP8266.h',
      'pico_w': 'IRremote.hpp',
    },
    'rf433': 'RCSwitch.h',
    'oled_ssd1306': 'Adafruit_GFX.h',
    'rotary_encoder': {'esp32': 'ESP32Encoder.h', 'esp8266': 'Encoder.h'},
    'wifi_portal': {'esp32': 'WiFiManager.h', 'esp8266': 'WiFiManager.h'},
    'http_server': {
      'esp32': 'WebServer.h',
      'esp8266': 'ESP8266WebServer.h',
      'pico_w': 'WebServer.h',
    },
    'ota_update': 'ArduinoOTA.h',
    'ble_beacon': {'esp32': 'BLEDevice.h', 'pico_w': 'BTstackLib.h'},
    'nfc_rc522': 'MFRC522.h',
    'ld2410_presence': {'esp32': 'ld2410.h', 'pico_w': 'ld2410.h'},
  };

  String? missing(String sample, String board) => switch (needsModel[sample]) {
    final String header => header,
    final Map<String, String> byBoard => byBoard[board],
    _ => null,
  };

  var ran = 0;
  for (final s in (index['samples'] as List).cast<Map>()) {
    final src = File('${dir.path}/${s['file']}').readAsStringSync();
    for (final id in (s['boards'] as List).cast<String>()) {
      if (id == 'uno' || id == 'nano') continue;
      final board = Board.byId(id)!;
      final header = missing('${s['id']}', id);
      test(
        '${s['id']} on $id ${header == null ? 'runs' : 'names $header'}',
        () {
          if (header != null) {
            expect(
              () => Sketch.compile(src, board: board),
              throwsA(
                isA<SketchError>()
                    .having((e) => e.kind, 'kind', SketchErrorKind.unsupported)
                    .having((e) => e.message, 'message', contains('<$header>')),
              ),
            );
            return;
          }
          final hal = FakeHal();
          final run = Sketch.compile(src, board: board).start(hal);
          run.runFor(const Duration(seconds: 3));
          expect(run.error, isNull, reason: run.error?.describe);
          expect(run.state, RunState.running);
          expect(run.steps, greaterThan(0));
          ran++;
        },
      );
    }
  }

  test('most of them run', () => expect(ran, greaterThanOrEqualTo(45)));
}
