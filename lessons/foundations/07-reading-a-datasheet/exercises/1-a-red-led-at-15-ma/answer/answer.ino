// Foundations 07, exercise 1: a red LED at about 15 mA.
//
// Wiring:
//   5V -> 220 Ohm resistor -> red LED long leg; LED short leg -> GND
//
// Datasheet: about 2.0 V. (5 - 2.0) / 0.015 = 200 Ohm, so 220 Ohm, which
// gives 3.0 / 220 = 13.6 mA.

void setup() {
  Serial.begin(9600);
  Serial.println("3.0 V across 220 Ohm is 13.6 mA.");
}

void loop() {
}
