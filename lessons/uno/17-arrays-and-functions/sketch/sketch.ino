// Lesson 17: a light chase on five LEDs, with an array and a function.
//
// Wiring:
//   pins 3, 4, 5, 6 and 7 -> 220 Ohm resistor -> LED long leg, one each
//   every LED short leg -> GND

// One list of pins, so adding a sixth LED means adding one number here.
const int LED_PINS[] = {3, 4, 5, 6, 7};
const int LED_COUNT = sizeof(LED_PINS) / sizeof(LED_PINS[0]);
const unsigned long STEP_MS = 200;

// Lights the LED at index and turns every other one off, so the chase
// never leaves an old LED on behind it.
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
}
