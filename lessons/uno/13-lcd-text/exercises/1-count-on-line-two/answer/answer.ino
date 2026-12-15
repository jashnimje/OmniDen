// Lesson 13, exercise 1: count the seconds on line 2.

#include <Wire.h>
#include <LiquidCrystal_I2C.h>

const byte LCD_ADDRESS = 0x27;
const unsigned long COUNT_MS = 1000;
// "Count: " is 7 characters, so the number starts in column 7.
const int NUMBER_COLUMN = 7;

LiquidCrystal_I2C lcd(LCD_ADDRESS, 16, 2);

unsigned long lastCount = 0;
unsigned long count = 0;

void setup() {
  Serial.begin(9600);
  lcd.init();
  lcd.backlight();
  lcd.setCursor(0, 0);
  lcd.print("Hello, Omni Den");
  lcd.setCursor(0, 1);
  lcd.print("Count: 0");
}

void loop() {
  unsigned long now = millis();
  if (now - lastCount >= COUNT_MS) {
    lastCount = now;
    count++;
    // Rewrite only the number; the spaces clear any longer number's tail.
    lcd.setCursor(NUMBER_COLUMN, 1);
    lcd.print(count);
    lcd.print("   ");
    Serial.print("count: ");
    Serial.println(count);
  }
}
