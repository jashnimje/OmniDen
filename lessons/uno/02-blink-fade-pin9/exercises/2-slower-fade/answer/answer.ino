// Lesson 02, exercise 2: three blinks, then a fade of one level at a time.
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 9;
const int BLINKS = 3;
const unsigned long BLINK_MS = 300;
const int FADE_STEP = 1;
// 256 levels x 8 ms = 2048 ms, about 2 s each way.
const unsigned long FADE_STEP_MS = 8;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Three blinks, then a slow fade.");
}

void loop() {
  Serial.println("Blink");
  for (int i = 0; i < BLINKS; i++) {
    digitalWrite(LED_PIN, HIGH);
    delay(BLINK_MS);
    digitalWrite(LED_PIN, LOW);
    delay(BLINK_MS);
  }

  Serial.println("Fade up");
  for (int level = 0; level <= 255; level += FADE_STEP) {
    analogWrite(LED_PIN, level);
    delay(FADE_STEP_MS);
  }
  Serial.println("Fade down");
  for (int level = 255; level >= 0; level -= FADE_STEP) {
    analogWrite(LED_PIN, level);
    delay(FADE_STEP_MS);
  }
  delay(500);
}
