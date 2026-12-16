// Foundations 05, exercise 2: the current, with the meter in the loop.
//
// Wiring:
//   5V -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// The meter on mA becomes a wire in the loop.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("Volts across a part. Current in series. Ohms with the power off.");
}

void loop() {
}
