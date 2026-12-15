// EEPROM bytes, update, EEPROM[], and get and put of whole values.
#include <EEPROM.h>

struct Settings {
  byte version;
  int threshold;
  float gain;
};

void setup() {
  Serial.begin(115200);
  Serial.println(EEPROM.read(0));
  EEPROM.write(0, 42);
  Serial.println(EEPROM.read(0));
  EEPROM.update(1, 300);
  Serial.println(EEPROM.read(1));
  EEPROM[2] = 7;
  EEPROM[2] += 3;
  Serial.println(EEPROM[2]);
  Settings s = {3, -1200, 1.25};
  EEPROM.put(10, s);
  Settings back;
  EEPROM.get(10, back);
  Serial.println(back.version);
  Serial.println(back.threshold);
  Serial.println(back.gain);
  Serial.println(EEPROM.read(11));
  long counter = 123456;
  EEPROM.put(40, counter);
  long readBack = 0;
  EEPROM.get(40, readBack);
  Serial.println(readBack);
  Serial.println(EEPROM.read(40), HEX);
}

void loop() {}
