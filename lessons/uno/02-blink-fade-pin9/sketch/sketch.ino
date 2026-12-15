// Lesson 02: your own LED on pin 9, blinked three times and then faded.
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 9;  // marked ~ on the board: it can do PWM
const int BLINKS = 3;
const unsigned long BLINK_MS = 300;
const int FADE_STEP = 5;
const unsigned long FADE_STEP_MS = 20;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Three blinks, then a fade.");
}

void loop() {
  Serial.println("Blink");
  for (int i = 0; i < BLINKS; i++) {
    digitalWrite(LED_PIN, HIGH);
    delay(BLINK_MS);
    digitalWrite(LED_PIN, LOW);
    delay(BLINK_MS);
  }

  // 0 to 255 in steps of 5 is 52 levels, 20 ms each: about 1 s up.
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
