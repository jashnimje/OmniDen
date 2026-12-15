// Lesson 03, exercise 2: two LEDs take turns.
//
// Wiring:
//   pin 4 -> 220 Ohm resistor -> red LED long leg; short leg -> GND
//   pin 7 -> 220 Ohm resistor -> green LED long leg; short leg -> GND

const int RED_PIN = 4;
const int GREEN_PIN = 7;
const unsigned long TURN_MS = 1000;

void setup() {
  pinMode(RED_PIN, OUTPUT);
  pinMode(GREEN_PIN, OUTPUT);
}

void loop() {
  digitalWrite(RED_PIN, HIGH);
  digitalWrite(GREEN_PIN, LOW);
  delay(TURN_MS);

  digitalWrite(RED_PIN, LOW);
  digitalWrite(GREEN_PIN, HIGH);
  delay(TURN_MS);
}
