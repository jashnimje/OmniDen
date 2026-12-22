// ESP32-S3 lesson 03: the RGB LED on the board.
//
// Wiring: none. The DevKitC-1 has a WS2812 RGB LED of its own on GPIO 38
// (GPIO 48 on the first v1.0 boards).
//
// Library: the NeoPixel library, from the library manager.

#include <Adafruit_NeoPixel.h>

const int RGB_PIN = 38;
const int PIXELS = 1;

// 40 of 255 is bright enough to see and easy on the eyes and the supply.
const uint8_t LEVEL = 40;
const unsigned long STEP_MS = 500;

Adafruit_NeoPixel rgb(PIXELS, RGB_PIN, NEO_GRB + NEO_KHZ800);

// Sends one colour to the LED and prints what the library holds for it.
void show(const char *name, uint8_t red, uint8_t green, uint8_t blue) {
  rgb.setPixelColor(0, rgb.Color(red, green, blue));
  rgb.show();
  Serial.printf("LED: %s #%06lX\n", name, (unsigned long)rgb.getPixelColor(0));
}

void setup() {
  Serial.begin(115200);
  rgb.begin();
  Serial.printf("RGB LED on GPIO %d\n", RGB_PIN);
}

void loop() {
  show("red", LEVEL, 0, 0);
  delay(STEP_MS);
  show("green", 0, LEVEL, 0);
  delay(STEP_MS);
  show("blue", 0, 0, LEVEL);
  delay(STEP_MS);
}
