// ESP32-S3 lesson 03, exercise 3: a strip of eight.
//
// Wiring:
//   strip 5V -> 5V, strip GND -> GND, strip DIN -> GPIO 5
//   The strip runs on 5 V and the S3 sends its data at 3.3 V: most strips
//   read it, and a level shifter makes it certain.

#include <Adafruit_NeoPixel.h>

const int STRIP_PIN = 5;
const int STRIP_PIXELS = 8;
const uint8_t LEVEL = 40;
const unsigned long STEP_MS = 150;

Adafruit_NeoPixel strip(STRIP_PIXELS, STRIP_PIN, NEO_GRB + NEO_KHZ800);

int dot = 0;

void setup() {
  Serial.begin(115200);
  strip.begin();
}

void loop() {
  strip.clear();
  strip.setPixelColor(dot, strip.Color(0, LEVEL, 0));
  strip.show();
  Serial.printf("Dot at %d\n", dot);
  dot = (dot + 1) % STRIP_PIXELS;
  delay(STEP_MS);
}
