// ESP32 lesson 05, exercise 3: two channels, mirrored.
//
// Wiring:
//   IO25 (DAC 1) -> IO34, and IO26 (DAC 2) -> IO35, one jumper each

const int DAC_PIN = 25;
const int MIRROR_PIN = 26;
const int READ_PIN = 34;
const int MIRROR_READ_PIN = 35;
const int TOP = 255;
const int LEVELS[] = {0, 64, 128, 192, 255};
const int LEVEL_COUNT = sizeof(LEVELS) / sizeof(LEVELS[0]);
const unsigned long HOLD_MS = 500;

void setup() {
  Serial.begin(115200);
  analogSetPinAttenuation(READ_PIN, ADC_11db);
  analogSetPinAttenuation(MIRROR_READ_PIN, ADC_11db);
}

void loop() {
  for (int i = 0; i < LEVEL_COUNT; i++) {
    dacWrite(DAC_PIN, LEVELS[i]);
    dacWrite(MIRROR_PIN, TOP - LEVELS[i]);
    delay(10);
    Serial.printf("DAC %d: %d mV, mirror %d: %d mV\n", LEVELS[i],
                  analogReadMilliVolts(READ_PIN), TOP - LEVELS[i],
                  analogReadMilliVolts(MIRROR_READ_PIN));
    delay(HOLD_MS - 10);
  }
}
