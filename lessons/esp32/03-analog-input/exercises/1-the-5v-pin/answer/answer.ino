// ESP32 lesson 03, exercise 1: measure the 5V pin.
//
// Wiring:
//   5V -> 10 kOhm -> VN (GPIO 39) -> 10 kOhm -> GND
//
// The divider halves 5 V to 2.5 V, inside the 11 dB range of 0.15 to
// 3.1 V. Even at 5.5 V it gives 2.75 V, still in range.

const int SENSE_PIN = 39;
const float DIVIDER_RATIO = 2.0;
const int SAMPLES = 16;
const unsigned long PRINT_MS = 200;

void setup() {
  Serial.begin(115200);
  analogSetPinAttenuation(SENSE_PIN, ADC_11db);
}

void loop() {
  long mvSum = 0;
  for (int i = 0; i < SAMPLES; i++) {
    mvSum += analogReadMilliVolts(SENSE_PIN);
  }
  float volts = mvSum / SAMPLES * DIVIDER_RATIO / 1000.0;
  Serial.printf("volts: %.2f\n", volts);
  delay(PRINT_MS);
}
