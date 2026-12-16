// Foundations 01, exercise 1: a button opens and closes the loop.
//
// Wiring:
//   5V -> 330 Ohm -> LED long leg; LED short leg -> button -> GND
//
// Hold the button to close the loop.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("The LED is lit by the 5V pin, not by code.");
}

void loop() {
  // The button is in the loop itself, so no code reads it.
}
