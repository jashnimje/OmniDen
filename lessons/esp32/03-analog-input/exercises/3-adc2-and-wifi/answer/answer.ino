// ESP32 lesson 03, exercise 3: what Wi-Fi does to ADC2.
//
// Wiring:
//   two knobs, each with its left leg on GND and right leg on 3V3
//   one wiper -> IO4 (ADC2), the other wiper -> IO32 (ADC1)

#include <WiFi.h>

const int ADC2_PIN = 4;
const int ADC1_PIN = 32;

void printBoth(const char *when) {
  Serial.printf("%s: IO4 %d mV, IO32 %d mV\n", when,
                analogReadMilliVolts(ADC2_PIN), analogReadMilliVolts(ADC1_PIN));
}

void setup() {
  Serial.begin(115200);
  analogSetPinAttenuation(ADC2_PIN, ADC_11db);
  analogSetPinAttenuation(ADC1_PIN, ADC_11db);
  printBoth("Before Wi-Fi");
  WiFi.begin();
  while (WiFi.status() != WL_CONNECTED) {
    delay(100);
  }
  Serial.println("Joined Wi-Fi");
  printBoth("With Wi-Fi");
}

void loop() {}
