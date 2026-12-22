// ESP32 lesson 03, exercise 2: percent of the way round.
//
// Wiring:
//   knob left leg -> GND, right leg -> 3V3, middle leg -> VP (GPIO 36)

const int KNOB_PIN = 36;
const int SAMPLES = 16;
// Where the 11 dB range ends: the reading flattens outside these.
const int BOTTOM_MV = 150;
const int TOP_MV = 3100;

int lastPercent = -1;

void setup() {
  Serial.begin(115200);
  analogSetPinAttenuation(KNOB_PIN, ADC_11db);
}

void loop() {
  long mvSum = 0;
  for (int i = 0; i < SAMPLES; i++) {
    mvSum += analogReadMilliVolts(KNOB_PIN);
  }
  int mv = mvSum / SAMPLES;
  int percent = constrain(map(mv, BOTTOM_MV, TOP_MV, 0, 100), 0, 100);
  if (percent != lastPercent) {
    lastPercent = percent;
    Serial.printf("Knob: %d %%\n", percent);
  }
  delay(50);
}
