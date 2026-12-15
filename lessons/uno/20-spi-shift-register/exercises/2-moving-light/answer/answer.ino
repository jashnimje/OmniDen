// Lesson 20, exercise 2: one LED moves from Q0 to Q7, made with a shift
// instead of a table.

#include <SPI.h>

const int LATCH_PIN = 10;
const unsigned long STEP_MS = 200;
const SPISettings SHIFT_REGISTER(1000000, MSBFIRST, SPI_MODE0);

void writeLeds(byte bits) {
  SPI.beginTransaction(SHIFT_REGISTER);
  digitalWrite(LATCH_PIN, LOW);
  SPI.transfer(bits);
  digitalWrite(LATCH_PIN, HIGH);
  SPI.endTransaction();
}

void printPattern(byte bits) {
  Serial.print("Pattern: ");
  for (int i = 7; i >= 0; i--) {
    Serial.print(bitRead(bits, i));
  }
  Serial.println();
}

void setup() {
  pinMode(LATCH_PIN, OUTPUT);
  digitalWrite(LATCH_PIN, HIGH);
  SPI.begin();
  Serial.begin(9600);
  writeLeds(0);
  Serial.println("Shift register ready.");
}

void loop() {
  for (int i = 0; i < 8; i++) {
    // 1 << i is a byte with only bit i set: 1, 2, 4, 8 and so on.
    byte bits = 1 << i;
    writeLeds(bits);
    printPattern(bits);
    delay(STEP_MS);
  }
}
