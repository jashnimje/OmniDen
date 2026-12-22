import '../board.dart';
import '../core_lib.dart';
import '../errors.dart';
import '../natives.dart';
import 'bme280.dart';
import 'btstack.dart';
import 'dht.dart';
import 'eeprom.dart';
import 'encoder.dart';
import 'ir_esp8266.dart';
import 'ir_remote.dart';
import 'keypad.dart';
import 'lcd_i2c.dart';
import 'ld2410.dart';
import 'mfrc522.dart';
import 'neopixel.dart';
import 'onewire.dart';
import 'preferences.dart';
import 'rc_switch.dart';
import 'network.dart';
import 'servo.dart';
import 'ssd1306.dart';
import 'spi.dart';
import 'stepper.dart';
import 'wire.dart';

/// The libraries the interpreter has models of, by header.
List<Library> modelledLibraries(Board b) => [
  wireLibrary,
  softwareSerialLibrary,
  spiLibrary,
  servoLibrary,
  lcdI2cLibrary,
  neoPixelLibrary,
  dhtLibrary,
  keypadLibrary,
  stepperLibrary,
  eepromLibrary(b),
  oneWireLibrary,
  dallasLibrary,
  bme280Library,
  ssd1306Library,
  encoderLibrary,
  irRemoteLibrary,
  irEspLibrary,
  rcSwitchLibrary,
  mfrc522Library,
  ld2410Library,
  if (b.isRp2) btstackLibrary,
  if (b.isEsp32Family) esp32EncoderLibrary,
  if (b.isEsp32Family) preferencesLibrary,
  ...networkLibraries(b),
];

final _cache = <Board, Map<String, Library>>{};

/// Headers that only add declarations the interpreter already has.
const _harmless = {
  'Arduino.h',
  'avr/pgmspace.h',
  'pgmspace.h',
  'stdint.h',
  'stdlib.h',
  'string.h',
  'math.h', //
  'stdio.h',
  'ctype.h',
  'avr/io.h',
  'avr/interrupt.h',
  'util/delay.h',
  'inttypes.h',
  'limits.h', //
  'stdbool.h',
  'WString.h',
  'Print.h',
  'Stream.h',
  'HardwareSerial.h',
  'binary.h',
  'Adafruit_Sensor.h',
  'Adafruit_I2CDevice.h',
  'esp_sleep.h',
  'esp_system.h',
  'esp32-hal-ledc.h',
  'driver/rtc_io.h',
  'driver/adc.h',
  'driver/dac.h',
  'driver/touch_pad.h',
  'driver/ledc.h',
  'freertos/FreeRTOS.h',
  'freertos/task.h',
  'freertos/queue.h',
  'freertos/semphr.h',
};

/// The library model for [header], null for a harmless system header.
/// Throws a plain [SketchError] naming the library when there is no model.
Library? libraryFor(String header, Board board, SourceLoc loc) {
  if (_harmless.contains(header)) return null;
  final byHeader = _cache.putIfAbsent(board, () {
    final map = <String, Library>{};
    for (final lib in modelledLibraries(board)) {
      for (final h in lib.headers) {
        map[h] = lib;
      }
    }
    return map;
  });
  final lib = byHeader[header];
  if (lib != null) return lib;
  if (header.startsWith('"')) {
    throw unsupported('Including a second file ($header)', loc);
  }
  throw SketchError(
    SketchErrorKind.unsupported,
    'The offline interpreter has no model of the library behind <$header>, so it cannot run this sketch. '
    '$runsExactlyElsewhere',
    loc,
  );
}
