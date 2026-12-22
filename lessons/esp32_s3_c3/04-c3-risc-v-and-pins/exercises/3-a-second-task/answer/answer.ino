// ESP32-C3 lesson 04, exercise 3: a second task on the same core.
//
// Wiring:
//   IO10 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   knob: one end -> 3V3, the other -> GND, the wiper -> IO3

const int LED_PIN = 10;
const int KNOB_PIN = 3;
const unsigned long BLINK_MS = 250;
const unsigned long TICK_MS = 1000;
const unsigned long READ_MS = 500;

void blinkTask(void *arg) {
  for (;;) {
    digitalWrite(LED_PIN, HIGH);
    vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
    digitalWrite(LED_PIN, LOW);
    vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
  }
}

// A second task: it waits a second, prints, and waits again. The blink,
// this task and loop() take turns on the C3's one core.
void tickTask(void *arg) {
  int ticks = 0;
  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(TICK_MS));
    ticks++;
    Serial.printf("Tick %d on core %d\n", ticks, xPortGetCoreID());
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  analogSetPinAttenuation(KNOB_PIN, ADC_11db);
  xTaskCreate(blinkTask, "blink", 2048, NULL, 1, NULL);
  xTaskCreate(tickTask, "tick", 2048, NULL, 1, NULL);
}

void loop() {
  Serial.printf("mV: %d\n", analogReadMilliVolts(KNOB_PIN));
  delay(READ_MS);
}
