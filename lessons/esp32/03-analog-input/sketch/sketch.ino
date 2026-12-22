// ESP32 lesson 03: analog input, with a range you set.
//
// Wiring:
//   knob left leg -> GND, right leg -> 3V3, middle leg -> VP (GPIO 36)
//
// VP is on ADC1, which still reads once Wi-Fi is on.

const int KNOB_PIN = 36;
const int SAMPLES = 16;
const unsigned long PRINT_MS = 200;

void setup() {
  Serial.begin(115200);
  // 11 dB reads about 0.15 V to 3.1 V, the widest range.
  analogSetPinAttenuation(KNOB_PIN, ADC_11db);
}

void loop() {
  long rawSum = 0;
  long mvSum = 0;
  for (int i = 0; i < SAMPLES; i++) {
    rawSum += analogRead(KNOB_PIN);
    mvSum += analogReadMilliVolts(KNOB_PIN);
  }
  int raw = rawSum / SAMPLES;
  int mv = mvSum / SAMPLES;
  Serial.printf("raw: %d, mV: %d\n", raw, mv);
  delay(PRINT_MS);
}
