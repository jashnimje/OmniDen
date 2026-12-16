// Foundations 05, exercise 1: the volts across the resistor.
//
// Wiring:
//   5V -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// The resistor and the LED share the 5 V between them.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("Volts across a part. Current in series. Ohms with the power off.");
}

void loop() {
}
