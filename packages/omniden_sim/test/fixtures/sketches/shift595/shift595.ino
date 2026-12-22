// A 74HC595 on the SPI pins (MOSI 11 to SER, SCK 13 to SRCLK, pin 10 to
// RCLK) gets 0xA5 from SPI.transfer, and a second one on pins 4 (SER),
// 5 (SRCLK) and 6 (RCLK) gets 0x3C from shiftOut.
#include <SPI.h>

void setup() {
  Serial.begin(115200);
  pinMode(10, OUTPUT);
  pinMode(4, OUTPUT);
  pinMode(5, OUTPUT);
  pinMode(6, OUTPUT);
  SPI.begin();
  SPI.beginTransaction(SPISettings(1000000, MSBFIRST, SPI_MODE0));
  digitalWrite(10, LOW);
  SPI.transfer(0xA5);
  digitalWrite(10, HIGH);
  SPI.endTransaction();
  digitalWrite(6, LOW);
  shiftOut(4, 5, MSBFIRST, 0x3C);
  digitalWrite(6, HIGH);
  Serial.println("sent");
}

void loop() {}
