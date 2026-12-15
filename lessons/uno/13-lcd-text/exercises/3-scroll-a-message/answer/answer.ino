// Lesson 13, exercise 3: scroll a long message along line 2.

#include <Wire.h>
#include <LiquidCrystal_I2C.h>

const byte LCD_ADDRESS = 0x27;
const int COLUMNS = 16;
const unsigned long STEP_MS = 300;

// The trailing spaces are the gap before the message comes round again.
const char MESSAGE[] = "Omni Den scrolls text across the screen.    ";
const int MESSAGE_LENGTH = sizeof(MESSAGE) - 1;

LiquidCrystal_I2C lcd(LCD_ADDRESS, 16, 2);

unsigned long lastStep = 0;
int start = 0;
bool first = true;

void setup() {
  Serial.begin(9600);
  lcd.init();
  lcd.backlight();
  lcd.setCursor(0, 0);
  lcd.print("Hello, Omni Den");
}

void loop() {
  unsigned long now = millis();
  if (!first && now - lastStep < STEP_MS) return;
  first = false;
  lastStep = now;

  // One spare byte for the end-of-text marker print() looks for.
  char view[COLUMNS + 1];
  for (int i = 0; i < COLUMNS; i++) {
    view[i] = MESSAGE[(start + i) % MESSAGE_LENGTH];
  }
  view[COLUMNS] = '\0';

  lcd.setCursor(0, 1);
  lcd.print(view);
  Serial.print('[');
  Serial.print(view);
  Serial.println(']');

  start = (start + 1) % MESSAGE_LENGTH;
}
