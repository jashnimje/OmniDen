// Foundations 01, exercise 2: a bigger resistor, a smaller current.
//
// Wiring:
//   5V -> 1 kOhm resistor -> LED long leg; LED short leg -> GND
//
// 3 V across 1000 Ohm is 3 mA.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("The LED is lit by the 5V pin, not by code.");
}

void loop() {
}
