// Lesson 15, exercise 2: a bridge between the serial monitor and the HC-05,
// for talking to it in AT mode.
//
// Wiring: as the lesson. Hold the HC-05's button while you plug in the USB
// cable, and let go once its LED blinks slowly, about once every 2 s.

#include <SoftwareSerial.h>

const int BT_RX_PIN = 10;
const int BT_TX_PIN = 11;
// In AT mode the HC-05 always talks at 38400 baud, whatever its data speed.
const long AT_BAUD = 38400;

SoftwareSerial bluetooth(BT_RX_PIN, BT_TX_PIN);

void setup() {
  Serial.begin(9600);
  bluetooth.begin(AT_BAUD);
  Serial.println("AT bridge ready.");
}

void loop() {
  // Byte by byte both ways, so the module's answers come back as it sends
  // them.
  if (bluetooth.available() > 0) {
    Serial.write(bluetooth.read());
  }
  if (Serial.available() > 0) {
    bluetooth.write(Serial.read());
  }
}
