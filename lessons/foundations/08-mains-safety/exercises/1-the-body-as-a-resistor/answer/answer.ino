// Foundations 08, exercise 1: a body modelled as a 1 kOhm resistor.
//
// Wiring:
//   5V -> 1 kOhm resistor -> GND
//
// 5 V / 1000 Ohm = 5 mA. The same resistor across 230 V would take
// 230 V / 1000 Ohm = 230 mA, many times the 30 mA at which the heart is at risk.

void setup() {
  Serial.begin(9600);
  Serial.println("5 V: 5 mA. 230 V: 230 mA. Same body, 46 times the current.");
}

void loop() {
}
