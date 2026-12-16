// Foundations 08, exercise 2: a dry hand modelled as a 10 kOhm resistor.
//
// Wiring:
//   5V -> 10 kOhm resistor -> GND
//
// 5 V / 10000 Ohm = 0.5 mA, a tingle. 12 V / 10000 Ohm = 1.2 mA, barely
// felt. At mains the skin breaks down and the path is back to 1 to 2 kOhm.
//
// 5 V: 0.5 mA. 12 V: 1.2 mA. Dry skin holds at low voltage.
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
