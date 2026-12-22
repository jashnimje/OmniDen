// ESP32-S3 lesson 05, exercise 3: only a firm touch.
//
// Wiring:
//   GPIO 4 (touch channel T4) -> a wire end or a copper pad
//   GPIO 17 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int TOUCH_PIN = 4;
const int LED_PIN = 17;
const int BASELINE_READS = 8;
const unsigned long READ_MS = 20;

uint32_t threshold = 0;

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  uint32_t sum = 0;
  for (int i = 0; i < BASELINE_READS; i++) {
    sum += touchRead(TOUCH_PIN);
    delay(READ_MS);
  }
  // A firm finger at least doubles the reading; a brush does not.
  threshold = sum / BASELINE_READS * 2;
  Serial.printf("Threshold: %lu\n", (unsigned long)threshold);
}

void loop() {
  bool touched = touchRead(TOUCH_PIN) >= threshold;
  digitalWrite(LED_PIN, touched ? HIGH : LOW);
  delay(READ_MS);
}
