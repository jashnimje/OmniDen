// ESP32-S3 lesson 03, exercise 1: mix the colours.
//
// Wiring: none. The RGB LED is on GPIO 38 (48 on the first v1.0 boards).

#include <Adafruit_NeoPixel.h>

const int RGB_PIN = 38;
const int PIXELS = 1;
const uint8_t LEVEL = 40;
const unsigned long STEP_MS = 500;

Adafruit_NeoPixel rgb(PIXELS, RGB_PIN, NEO_GRB + NEO_KHZ800);

void show(const char *name, uint8_t red, uint8_t green, uint8_t blue) {
  rgb.setPixelColor(0, rgb.Color(red, green, blue));
  rgb.show();
  Serial.printf("LED: %s #%06lX\n", name, (unsigned long)rgb.getPixelColor(0));
  delay(STEP_MS);
}

void setup() {
  Serial.begin(115200);
  rgb.begin();
  Serial.printf("RGB LED on GPIO %d\n", RGB_PIN);
}

void loop() {
  show("red", LEVEL, 0, 0);
  show("green", 0, LEVEL, 0);
  show("blue", 0, 0, LEVEL);
  // Two or three colours at once mix in the eye.
  show("yellow", LEVEL, LEVEL, 0);
  show("cyan", 0, LEVEL, LEVEL);
  show("magenta", LEVEL, 0, LEVEL);
  show("white", LEVEL, LEVEL, LEVEL);
}
