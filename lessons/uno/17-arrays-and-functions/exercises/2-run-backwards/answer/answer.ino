// Lesson 17, exercise 2: the chase runs from pin 7 down to pin 3, with a
// function that returns the next index.

const int LED_PINS[] = {3, 4, 5, 6, 7};
const int LED_COUNT = sizeof(LED_PINS) / sizeof(LED_PINS[0]);
const unsigned long STEP_MS = 200;

// Lives outside loop(), so it remembers where the light is between passes.
int current = LED_COUNT - 1;

void showOnly(int index) {
  for (int i = 0; i < LED_COUNT; i++) {
    digitalWrite(LED_PINS[i], i == index ? HIGH : LOW);
  }
}

// The chase runs right to left, so the next index is one lower, and the
// light wraps from the first LED back to the last.
int nextIndex(int index) {
  if (index == 0) {
    return LED_COUNT - 1;
  }
  return index - 1;
}

void setup() {
  for (int i = 0; i < LED_COUNT; i++) {
    pinMode(LED_PINS[i], OUTPUT);
  }
}

void loop() {
  showOnly(current);
  delay(STEP_MS);
  current = nextIndex(current);
}
