// An HC-05 on SoftwareSerial, RX on pin 10 and TX on pin 11: every byte
// from the serial monitor goes to the module, and every byte from it comes
// back, at 38400 baud, the module's speed in AT mode.
#include <SoftwareSerial.h>

SoftwareSerial bt(10, 11);

void setup() {
  Serial.begin(115200);
  bt.begin(38400);
  Serial.println("bridge");
}

void loop() {
  if (bt.available() > 0) {
    Serial.write(bt.read());
  }
  if (Serial.available() > 0) {
    bt.write(Serial.read());
  }
}
