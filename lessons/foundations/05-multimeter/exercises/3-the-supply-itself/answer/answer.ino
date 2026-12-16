// Foundations 05, exercise 3: the supply the loop shares out.
//
// Wiring:
//   5V -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// The 5V pin is the whole push the loop shares out.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("Volts across a part. Current in series. Ohms with the power off.");
}

void loop() {
}
