// Lesson 19, exercise 2: a boot counter that can pass 255, kept as an
// unsigned int with EEPROM.put and EEPROM.get.

#include <EEPROM.h>

// Two bytes, at addresses 2 and 3, clear of the lesson's byte at 0.
const int BOOT_COUNT_ADDRESS = 2;
// Two erased bytes, 255 and 255, read back as 65535.
const unsigned int ERASED = 0xFFFF;

void setup() {
  Serial.begin(9600);

  unsigned int count;
  EEPROM.get(BOOT_COUNT_ADDRESS, count);
  if (count == ERASED) {
    count = 0;
  }
  count++;
  // put() uses update() for each byte, so a byte that did not change is
  // not written again.
  EEPROM.put(BOOT_COUNT_ADDRESS, count);

  Serial.print(F("Boot count: "));
  Serial.println(count);
  // The chip stores the low byte first, so 1 is the bytes 1 then 0.
  Serial.print(F("Bytes: "));
  Serial.print(EEPROM.read(BOOT_COUNT_ADDRESS));
  Serial.print(' ');
  Serial.println(EEPROM.read(BOOT_COUNT_ADDRESS + 1));
}

void loop() {
}
