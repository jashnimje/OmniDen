// Foundations 01, exercise 3: one loop, one current.
//
// Wiring:
//   5V -> 330 Ohm resistor -> LED long leg; LED short leg -> GND
//
// One path, so the resistor and the LED carry the same current.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("The LED is lit by the 5V pin, not by code.");
}

void loop() {
}
