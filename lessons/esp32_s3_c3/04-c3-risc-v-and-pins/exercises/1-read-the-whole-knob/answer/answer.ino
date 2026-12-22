// ESP32-C3 lesson 04, exercise 1: read the whole knob.
//
// Wiring:
//   IO10 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   3V3 -> 3.3 kOhm -> knob top; knob bottom -> GND; wiper -> IO3
//   The 3.3 kOhm keeps the top at 3.3 x 10 / 13.3 = 2.48 V, inside the
//   2.5 V the C3's ADC reads.

const int LED_PIN = 10;
const int KNOB_PIN = 3;
const int KNOB_TOP_MV = 2480;
const unsigned long BLINK_MS = 250;
const unsigned long READ_MS = 500;

void blinkTask(void *arg) {
  for (;;) {
    digitalWrite(LED_PIN, HIGH);
    vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
    digitalWrite(LED_PIN, LOW);
    vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  analogSetPinAttenuation(KNOB_PIN, ADC_11db);
  xTaskCreate(blinkTask, "blink", 2048, NULL, 1, NULL);
}

void loop() {
  long percent = (long)analogReadMilliVolts(KNOB_PIN) * 100 / KNOB_TOP_MV;
  Serial.printf("percent: %ld\n", min(percent, 100L));
  delay(READ_MS);
}
