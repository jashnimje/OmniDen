// Lesson 17, exercise 3: the LEDs play a pattern table, one byte a step.

const int LED_PINS[] = {3, 4, 5, 6, 7};
const int LED_COUNT = sizeof(LED_PINS) / sizeof(LED_PINS[0]);
const unsigned long STEP_MS = 200;

// Bit 0 is the LED on pin 3 and bit 4 the one on pin 7: the ends close in
// on the middle and open out again.
const byte PATTERNS[] = {0b10001, 0b01010, 0b00100, 0b01010};
const int PATTERN_COUNT = sizeof(PATTERNS) / sizeof(PATTERNS[0]);

void showPattern(byte bits) {
  for (int i = 0; i < LED_COUNT; i++) {
    digitalWrite(LED_PINS[i], bitRead(bits, i) ? HIGH : LOW);
  }
}

void setup() {
  for (int i = 0; i < LED_COUNT; i++) {
    pinMode(LED_PINS[i], OUTPUT);
  }
}

void loop() {
  for (int p = 0; p < PATTERN_COUNT; p++) {
    showPattern(PATTERNS[p]);
    delay(STEP_MS);
  }
}
