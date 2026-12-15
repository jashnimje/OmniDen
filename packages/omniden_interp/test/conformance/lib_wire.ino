// Wire talks to a test device at 0x48 that echoes what it was sent, plus one.
#include <Wire.h>

void setup() {
  Serial.begin(115200);
  Wire.begin();
  Wire.beginTransmission(0x48);
  Wire.write(0x10);
  Wire.write(0x20);
  byte status = Wire.endTransmission();
  Serial.println(status);
  byte got = Wire.requestFrom(0x48, 2);
  Serial.println(got);
  while (Wire.available()) {
    Serial.println(Wire.read(), HEX);
  }
  Serial.println(Wire.read());
  Wire.beginTransmission(0x50);
  Serial.println(Wire.endTransmission());
  for (byte addr = 0x40; addr < 0x50; addr++) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {
      Serial.print("found 0x");
      Serial.println(addr, HEX);
    }
  }
}

void loop() {}
