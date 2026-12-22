// A 128x64 SSD1306 at 0x3C, drawn with the Adafruit SSD1306 and GFX
// libraries: a line of text at size 1, a number at size 2, and a frame.
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>

Adafruit_SSD1306 display(128, 64, &Wire, -1);

void setup() {
  Serial.begin(115200);
  if (!display.begin(SSD1306_SWITCHCAPVCC, 0x3C)) {
    Serial.println("no display");
    while (true) {
    }
  }
  display.clearDisplay();
  display.setTextColor(SSD1306_WHITE);
  display.setTextSize(1);
  display.setCursor(4, 4);
  display.print("Hello, den");
  display.setTextSize(2);
  display.setCursor(10, 30);
  display.print("42");
  display.drawRect(0, 0, 128, 64, SSD1306_WHITE);
  display.display();
  Serial.println("drawn");
}

void loop() {}
