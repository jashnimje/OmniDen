// Counts boots in EEPROM address 0, so the count survives a reset.
#include <EEPROM.h>

void setup() {
  Serial.begin(115200);
  byte boots = EEPROM.read(0);
  if (boots == 255) boots = 0;
  boots++;
  EEPROM.write(0, boots);
  Serial.print("boot ");
  Serial.println(boots);
}

void loop() {
}
