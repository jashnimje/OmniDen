// ESP32 lesson 05: the DAC.
//
// Wiring:
//   IO25 (the DAC) -> IO34 (an ADC1 input), one jumper
//
// The DAC turns a number from 0 to 255 into a voltage of about
// 3.3 V x value / 256. IO34 reads it back.

const int DAC_PIN = 25;
const int READ_PIN = 34;
const int LEVELS[] = {0, 64, 128, 192, 255};
const int LEVEL_COUNT = sizeof(LEVELS) / sizeof(LEVELS[0]);
const unsigned long HOLD_MS = 500;

void setup() {
  Serial.begin(115200);
  analogSetPinAttenuation(READ_PIN, ADC_11db);
}

void loop() {
  for (int i = 0; i < LEVEL_COUNT; i++) {
    dacWrite(DAC_PIN, LEVELS[i]);
    delay(10);
    Serial.printf("DAC %d: %d mV\n", LEVELS[i], analogReadMilliVolts(READ_PIN));
    delay(HOLD_MS - 10);
  }
}
