// ESP32-S3 lesson 03, exercise 2: a status light.
//
// Wiring: none. The RGB LED is on GPIO 38 (48 on the first v1.0 boards).

#include <Adafruit_NeoPixel.h>

const int RGB_PIN = 38;
const int PIXELS = 1;
const uint8_t LEVEL = 40;
const uint8_t AMBER_GREEN = 16;

Adafruit_NeoPixel rgb(PIXELS, RGB_PIN, NEO_GRB + NEO_KHZ800);

void status(const char *name, uint8_t red, uint8_t green, uint8_t blue) {
  rgb.setPixelColor(0, rgb.Color(red, green, blue));
  rgb.show();
  Serial.printf("Status: %s #%06lX\n", name,
                (unsigned long)rgb.getPixelColor(0));
}

void setup() {
  Serial.begin(115200);
  rgb.begin();
  status("joining", LEVEL, AMBER_GREEN, 0);
}

void loop() {
  if (!Serial.available()) {
    return;
  }
  String command = Serial.readStringUntil('\n');
  command.trim();
  if (command == "online") {
    status("online", 0, LEVEL, 0);
  } else if (command == "error") {
    status("error", LEVEL, 0, 0);
  } else if (command == "joining") {
    status("joining", LEVEL, AMBER_GREEN, 0);
  }
}
