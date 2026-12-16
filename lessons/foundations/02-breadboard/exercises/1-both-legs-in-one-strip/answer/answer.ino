// Foundations 02, exercise 1: both LED legs in one strip.
//
// Wiring:
//   5V rail -> 330 Ohm resistor, e10 to i10
//   LED long leg in f10, short leg in g10, GND wire in j10: one strip
//
// The strip joins both legs, so the current goes round the LED, not
// through it: 5 V / 330 Ohm = 15.2 mA goes down the strip to GND.
//
// Both legs on one strip: 0 V across the LED, so it stays dark.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("Five holes in a strip are one wire. The middle gap is not.");
}

void loop() {
}
