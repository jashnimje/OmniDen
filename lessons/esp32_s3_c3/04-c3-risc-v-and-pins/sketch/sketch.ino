// ESP32-C3 lesson 04: the C3's RISC-V core and its pins.
//
// Wiring:
//   IO10 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   knob: one end -> 3V3, the other -> GND, the wiper -> IO3
//
// IO10 and IO3 are free pins: not strapping (2, 8, 9), not USB (18, 19),
// not serial (20, 21). IO3 is on the first ADC.

const int LED_PIN = 10;
const int KNOB_PIN = 3;
const unsigned long BLINK_MS = 250;
const unsigned long READ_MS = 500;

// Runs as its own task. On the C3 every task shares the one core, and
// vTaskDelay hands it to the others while this one waits.
void blinkTask(void *arg) {
  Serial.printf("Blink task on core %d\n", xPortGetCoreID());
  for (;;) {
    digitalWrite(LED_PIN, HIGH);
    vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
    digitalWrite(LED_PIN, LOW);
    vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
  }
}

void setup() {
  Serial.begin(115200);
  Serial.printf("Chip: %s, %d core, %lu MHz\n", ESP.getChipModel(),
                ESP.getChipCores(), (unsigned long)ESP.getCpuFreqMHz());
  pinMode(LED_PIN, OUTPUT);
  // The widest range the C3's ADC has: 0 to about 2.5 V.
  analogSetPinAttenuation(KNOB_PIN, ADC_11db);
  xTaskCreate(blinkTask, "blink", 2048, NULL, 1, NULL);
}

void loop() {
  Serial.printf("mV: %d\n", analogReadMilliVolts(KNOB_PIN));
  delay(READ_MS);
}
