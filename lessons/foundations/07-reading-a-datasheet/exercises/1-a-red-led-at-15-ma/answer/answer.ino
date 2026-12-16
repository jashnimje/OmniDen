// Foundations 07, exercise 1: a red LED at about 15 mA.
//
// Wiring:
//   5V -> 220 Ohm resistor -> red LED long leg; LED short leg -> GND
//
// Datasheet: about 2.0 V. (5 - 2.0) / 0.015 = 200 Ohm, so 220 Ohm, which
// gives 3.0 / 220 = 13.6 mA.
//
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

// Pin 9 is a 5 V output too, for exercise 2. The Uno track's first lesson
// explains these lines.
const int LED_PIN = 9;

void setup() {
  Serial.begin(9600);
  Serial.println("1.9 V across 220 Ohm is 8.6 mA, under the LED's 20 mA.");
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, HIGH);
}

void loop() {
  // Nothing to repeat: the 5V pin and the resistor set the current.
}
