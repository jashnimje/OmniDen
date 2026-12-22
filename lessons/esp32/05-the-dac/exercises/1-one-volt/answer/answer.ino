// ESP32 lesson 05, exercise 1: exactly 1 V.
//
// Wiring:
//   IO25 (the DAC) -> IO34, one jumper
//
// 1.0 x 256 / 3.3 = 77.6, so 78 is closest: 3.3 x 78 / 256 = 1.005 V.

const int DAC_PIN = 25;
const float SUPPLY_VOLTS = 3.3;
const int DAC_STEPS = 256;
const float WANT_VOLTS = 1.0;

void setup() {
  Serial.begin(115200);
  int value = round(WANT_VOLTS * DAC_STEPS / SUPPLY_VOLTS);
  dacWrite(DAC_PIN, value);
  Serial.printf("DAC %d: %.3f V\n", value, SUPPLY_VOLTS * value / DAC_STEPS);
}

void loop() {}
