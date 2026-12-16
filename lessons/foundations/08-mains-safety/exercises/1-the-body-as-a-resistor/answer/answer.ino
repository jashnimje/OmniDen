// Foundations 08, exercise 1: a body modelled as a 1 kOhm resistor.
//
// Wiring:
//   5V -> 1 kOhm resistor -> GND
//
// 5 V / 1000 Ohm = 5 mA. The same resistor across 230 V would take
// 230 V / 1000 Ohm = 230 mA, many times the 30 mA at which the heart is at risk.
//
// 5 V: 5 mA. 230 V: 230 mA. Same body, 46 times the current.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

void setup() {
  Serial.begin(9600);
  Serial.println("Rule 1: nothing touches mains until the capstone stage.");
  Serial.println("Rule 2: prove every relay build on a 12 V load first.");
  Serial.println("Rule 3: a mains build needs an enclosure, a fuse and rated wire.");
  Serial.println("Rule 4: an electrician checks it before it is switched on.");
}

void loop() {
  // The rules print once; press reset to see them again.
}
