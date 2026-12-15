// Lesson 02, exercise 1: fade up and down with no blinks and no rest.
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 9;
const int FADE_STEP = 5;
const unsigned long FADE_STEP_MS = 20;

void setup() {
  pinMode(LED_PIN, OUTPUT);
}

void loop() {
  for (int level = 0; level <= 255; level += FADE_STEP) {
    analogWrite(LED_PIN, level);
    delay(FADE_STEP_MS);
  }
  for (int level = 255; level >= 0; level -= FADE_STEP) {
    analogWrite(LED_PIN, level);
    delay(FADE_STEP_MS);
  }
}
