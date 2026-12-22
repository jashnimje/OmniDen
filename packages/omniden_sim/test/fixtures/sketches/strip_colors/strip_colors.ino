// Four WS2812 LEDs on pin 6, set with the Adafruit NeoPixel library: red,
// green, blue and a dim white.
#include <Adafruit_NeoPixel.h>

Adafruit_NeoPixel strip(4, 6, NEO_GRB + NEO_KHZ800);

void setup() {
  Serial.begin(115200);
  strip.begin();
  strip.setPixelColor(0, strip.Color(255, 0, 0));
  strip.setPixelColor(1, strip.Color(0, 255, 0));
  strip.setPixelColor(2, strip.Color(0, 0, 255));
  strip.setPixelColor(3, strip.Color(16, 16, 16));
  strip.show();
  Serial.println("shown");
}

void loop() {}
