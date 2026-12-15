// Lesson 13, exercise 2: a heart as custom character 0.

#include <Wire.h>
#include <LiquidCrystal_I2C.h>

const byte LCD_ADDRESS = 0x27;
const byte HEART = 0;

LiquidCrystal_I2C lcd(LCD_ADDRESS, 16, 2);

// Eight rows of five dots; the low five bits of each byte are the dots.
byte heart[8] = {
  0b00000,
  0b01010,
  0b11111,
  0b11111,
  0b01110,
  0b00100,
  0b00000,
  0b00000,
};

void setup() {
  Serial.begin(9600);
  lcd.init();
  lcd.backlight();
  lcd.createChar(HEART, heart);
  Serial.println("Heart saved as character 0");
  // createChar leaves the display writing into character memory;
  // setCursor points it back at the screen.
  lcd.setCursor(0, 0);
  lcd.print("I ");
  lcd.write(HEART);
  lcd.print(" Omni Den");
  Serial.println("Line 1: I <heart> Omni Den");
}

void loop() {
}
