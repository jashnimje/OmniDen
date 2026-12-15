// Lesson 19, exercise 1: save a setting with EEPROM.update, which writes
// the byte only when the new value is different.

#include <EEPROM.h>

const int BOOT_COUNT_ADDRESS = 0;
const int BRIGHTNESS_ADDRESS = 10;
const byte ERASED = 255;
const byte BRIGHTNESS = 128;

void setup() {
  Serial.begin(9600);

  byte count = EEPROM.read(BOOT_COUNT_ADDRESS);
  if (count == ERASED) {
    count = 0;
  }
  count++;
  EEPROM.write(BOOT_COUNT_ADDRESS, count);
  Serial.print(F("Boot count: "));
  Serial.println(count);

  // Read first only to say what update() did. update() does the same
  // compare inside, and skips the write, and the wear, when they match.
  bool changed = EEPROM.read(BRIGHTNESS_ADDRESS) != BRIGHTNESS;
  EEPROM.update(BRIGHTNESS_ADDRESS, BRIGHTNESS);
  Serial.println(changed ? F("Brightness written") : F("Brightness kept"));
}

void loop() {
}
