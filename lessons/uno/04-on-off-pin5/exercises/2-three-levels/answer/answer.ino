// Lesson 04, exercise 2: three brightness levels on pin 5.
//
// Wiring:
//   pin 5 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 5;
// About 13 %, 50 % and 100 % of the time on.
const int DIM = 32;
const int HALF = 128;
const int FULL = 255;
const unsigned long STEP_MS = 1000;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
}

void loop() {
  analogWrite(LED_PIN, DIM);
  Serial.println("Level 32");
  delay(STEP_MS);
  analogWrite(LED_PIN, HALF);
  Serial.println("Level 128");
  delay(STEP_MS);
  analogWrite(LED_PIN, FULL);
  Serial.println("Level 255");
  delay(STEP_MS);
}
