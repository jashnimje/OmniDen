// ESP32 lesson 05, exercise 2: a triangle wave.
//
// Wiring:
//   IO25 (the DAC) -> IO34, one jumper
//
// 256 steps of 4 ms take about a second each way.

const int DAC_PIN = 25;
const int READ_PIN = 34;
const int TOP = 255;
const unsigned long STEP_MS = 4;

void setup() {
  Serial.begin(115200);
  analogSetPinAttenuation(READ_PIN, ADC_11db);
}

void loop() {
  for (int value = 0; value <= TOP; value++) {
    dacWrite(DAC_PIN, value);
    delay(STEP_MS);
  }
  Serial.printf("Top: %d mV\n", analogReadMilliVolts(READ_PIN));
  for (int value = TOP; value >= 0; value--) {
    dacWrite(DAC_PIN, value);
    delay(STEP_MS);
  }
  Serial.printf("Bottom: %d mV\n", analogReadMilliVolts(READ_PIN));
}
