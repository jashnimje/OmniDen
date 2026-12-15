// Lesson 17, exercise 1: the light runs to the end and bounces back.

const int LED_PINS[] = {3, 4, 5, 6, 7};
const int LED_COUNT = sizeof(LED_PINS) / sizeof(LED_PINS[0]);
const unsigned long STEP_MS = 200;

void showOnly(int index) {
  for (int i = 0; i < LED_COUNT; i++) {
    digitalWrite(LED_PINS[i], i == index ? HIGH : LOW);
  }
}

void setup() {
  for (int i = 0; i < LED_COUNT; i++) {
    pinMode(LED_PINS[i], OUTPUT);
  }
}

void loop() {
  for (int i = 0; i < LED_COUNT; i++) {
    showOnly(i);
    delay(STEP_MS);
  }
  // Stop short of both ends on the way back, or the end LEDs get two turns.
  for (int i = LED_COUNT - 2; i > 0; i--) {
    showOnly(i);
    delay(STEP_MS);
  }
}
