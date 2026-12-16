// Foundations 02, exercise 2: two loops share the rails.
//
// Wiring:
//   5V rail -> 330 Ohm, e10 to i10 -> LED h10 to h11 -> GND rail
//   5V rail -> 330 Ohm, e20 to i20 -> LED h20 to h21 -> GND rail
//
// Each LED has its own loop, and both loops share the rails.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("Five holes in a strip are one wire. The middle gap is not.");
}

void loop() {
}
