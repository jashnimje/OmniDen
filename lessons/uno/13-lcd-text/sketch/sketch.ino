// Lesson 13: find the LCD on the I2C bus, then write two lines on it.
//
// Wiring:
//   LCD GND -> GND, VCC -> 5V, SDA -> A4, SCL -> A5
// Needs the LiquidCrystal I2C library, version 1.1.2.

#include <Wire.h>
#include <LiquidCrystal_I2C.h>

// 0x27 for a PCF8574 backpack, 0x3F for a PCF8574A: the scan says which.
const byte LCD_ADDRESS = 0x27;

LiquidCrystal_I2C lcd(LCD_ADDRESS, 16, 2);

// Calls every address and prints the ones that answer.
void scanI2C() {
  int found = 0;
  for (byte address = 1; address < 127; address++) {
    Wire.beginTransmission(address);
    // 0 means a device answered its address.
    if (Wire.endTransmission() == 0) {
      Serial.print("I2C device at 0x");
      if (address < 16) Serial.print('0');
      Serial.println(address, HEX);
      found++;
    }
  }
  if (found == 0) Serial.println("No I2C devices found. Check SDA and SCL.");
}

void setup() {
  Serial.begin(9600);
  Wire.begin();
  Serial.println("Scanning I2C...");
  scanI2C();

  lcd.init();
  lcd.backlight();
  // Column first, then row, both from 0.
  lcd.setCursor(0, 0);
  lcd.print("Hello, Omni Den");
  lcd.setCursor(0, 1);
  lcd.print("Lesson 13");
  // Say on serial what the screen shows, so it can be checked from a port.
  Serial.println("Line 1: Hello, Omni Den");
  Serial.println("Line 2: Lesson 13");
}

void loop() {
  // The text stays on the screen by itself; nothing to redraw.
}
