// LiquidCrystal_I2C writes two lines. The test reads them back from a
// simulated display at 0x27.
#include <Wire.h>
#include <LiquidCrystal_I2C.h>

LiquidCrystal_I2C lcd(0x27, 16, 2);

void setup() {
  Serial.begin(115200);
  unsigned long start = millis();
  lcd.init();
  Serial.println(millis() - start >= 1000 ? "init waited" : "init too fast");
  lcd.backlight();
  lcd.setCursor(0, 0);
  lcd.print("Temp ");
  lcd.print(21.5, 1);
  lcd.print((char)223);
  lcd.print("C");
  lcd.setCursor(3, 1);
  lcd.print(42);
  lcd.print(" ok");
  Serial.println("done");
}

void loop() {}
