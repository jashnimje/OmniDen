// Lesson 20: SPI and a 74HC595 shift register drive eight LEDs from three pins.
//
// Wiring:
//   74HC595 VCC (16) -> 5V, GND (8) -> GND, OE (13) -> GND, SRCLR (10) -> 5V
//   pin 11 (MOSI) -> SER (14)
//   pin 13 (SCK) -> SRCLK (11)
//   pin 10 -> RCLK (12), the latch
//   Q0 (15) and Q1 to Q7 (1 to 7) -> 1 kOhm resistor -> LED long leg; LED short leg -> GND

#include <SPI.h>

const int LATCH_PIN = 10;  // MOSI and SCK are fixed by the SPI hardware
const unsigned long STEP_MS = 500;
// 1 MHz is far below the 74HC595's limit, so long wires on a breadboard
// still give clean edges.
const SPISettings SHIFT_REGISTER(1000000, MSBFIRST, SPI_MODE0);

const byte PATTERNS[] = {
  0b11111111,
  0b10101010,
  0b01010101,
  0b11110000,
  0b00001111,
  0b00000000,
};
const int PATTERN_COUNT = sizeof(PATTERNS) / sizeof(PATTERNS[0]);

void writeLeds(byte bits) {
  SPI.beginTransaction(SHIFT_REGISTER);
  digitalWrite(LATCH_PIN, LOW);
  SPI.transfer(bits);
  // The rising edge copies all eight shifted bits to the outputs at once,
  // so the LEDs never show the bits sliding past.
  digitalWrite(LATCH_PIN, HIGH);
  SPI.endTransaction();
}

// Bit 7 first, so the text reads left to right like a row of LEDs with
// Q7's on the left.
void printPattern(byte bits) {
  Serial.print("Pattern: ");
  for (int i = 7; i >= 0; i--) {
    Serial.print(bitRead(bits, i));
  }
  Serial.println();
}

void setup() {
  // Pin 10 is also the SPI hardware's own select pin. As an output it keeps
  // the Uno in charge of the bus.
  pinMode(LATCH_PIN, OUTPUT);
  digitalWrite(LATCH_PIN, HIGH);
  SPI.begin();
  Serial.begin(9600);
  // The register wakes up holding random bits, so clear it straight away.
  writeLeds(0);
  Serial.println("Shift register ready.");
}

void loop() {
  for (int p = 0; p < PATTERN_COUNT; p++) {
    writeLeds(PATTERNS[p]);
    printPattern(PATTERNS[p]);
    delay(STEP_MS);
  }
}
