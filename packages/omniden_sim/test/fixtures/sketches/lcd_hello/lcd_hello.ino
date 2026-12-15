// LiquidCrystal_I2C hello on a 16x2 at 0x27, with one custom character.
#include <Wire.h>
#include <LiquidCrystal_I2C.h>

LiquidCrystal_I2C lcd(0x27, 16, 2);

byte heart[8] = {0, 10, 31, 31, 14, 4, 0, 0};

void setup() {
  Serial.begin(115200);
  lcd.init();
  lcd.backlight();
  lcd.createChar(0, heart);
  lcd.setCursor(0, 0);
  lcd.print("Hello, world!");
  lcd.setCursor(0, 1);
  lcd.print("Omni Den ");
  lcd.write(0);
  Serial.println("done");
}

void loop() {
}
