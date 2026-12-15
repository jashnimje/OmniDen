// Adafruit_NeoPixel colour arithmetic, brightness and the wire bytes.
#include <Adafruit_NeoPixel.h>

Adafruit_NeoPixel strip(4, 6, NEO_GRB + NEO_KHZ800);

void setup() {
  Serial.begin(115200);
  strip.begin();
  Serial.println(strip.numPixels());
  uint32_t c = strip.Color(255, 128, 0);
  Serial.println(c, HEX);
  Serial.println(strip.ColorHSV(0), HEX);
  Serial.println(strip.ColorHSV(21845), HEX);
  Serial.println(strip.ColorHSV(43690, 128, 200), HEX);
  Serial.println(strip.gamma32(0x808080), HEX);
  Serial.println(strip.gamma8(200));
  strip.setPixelColor(0, c);
  strip.setPixelColor(1, 10, 20, 30);
  Serial.println(strip.getPixelColor(1), HEX);
  strip.setBrightness(50);
  Serial.println(strip.getPixelColor(0), HEX);
  strip.setPixelColor(2, 200, 100, 50);
  Serial.println(strip.getPixelColor(2), HEX);
  Serial.println(strip.getBrightness());
  strip.show();
  strip.fill(Adafruit_NeoPixel::Color(1, 2, 3), 1, 2);
  Serial.println(strip.getPixelColor(1), HEX);
  strip.clear();
  Serial.println(strip.getPixelColor(0));
}

void loop() {}
