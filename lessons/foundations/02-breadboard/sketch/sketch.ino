// Foundations 02: which holes of the breadboard are joined.
//
// Wiring:
//   5V rail -> 330 Ohm resistor, e10 to i10, across the middle gap
//   LED long leg in h10, the same strip as the resistor; short leg in h11
//   h11's strip -> GND rail
//
// The 5V pin lights the LED, so the sketch only says where the joins are.

void setup() {
  Serial.begin(9600);
  Serial.println("Five holes in a strip are one wire. The middle gap is not.");
}

void loop() {
  // Nothing to repeat: the breadboard's strips make the loop.
}
