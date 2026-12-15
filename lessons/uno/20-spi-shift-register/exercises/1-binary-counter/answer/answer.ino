// Lesson 20, exercise 1: the eight LEDs count in binary, 0 to 255.

#include <SPI.h>

const int LATCH_PIN = 10;
const unsigned long STEP_MS = 200;
const SPISettings SHIFT_REGISTER(1000000, MSBFIRST, SPI_MODE0);

// A byte goes from 255 back to 0 on its own, so the count wraps round.
byte count = 0;

void writeLeds(byte bits) {
  SPI.beginTransaction(SHIFT_REGISTER);
  digitalWrite(LATCH_PIN, LOW);
  SPI.transfer(bits);
  digitalWrite(LATCH_PIN, HIGH);
  SPI.endTransaction();
}

void setup() {
  pinMode(LATCH_PIN, OUTPUT);
  digitalWrite(LATCH_PIN, HIGH);
  SPI.begin();
  Serial.begin(9600);
  Serial.println("Shift register ready.");
}

void loop() {
  writeLeds(count);
  Serial.print("Count: ");
  Serial.println(count);
  count++;
  delay(STEP_MS);
}
