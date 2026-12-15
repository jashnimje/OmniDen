// Foundations 07, exercise 3: the forward voltage graph at a lower current.
//
// Wiring:
//   5V -> 470 Ohm resistor -> blue LED long leg; LED short leg -> GND
//
// The graph gives about 2.9 V near 4 mA. (5 - 2.9) / 470 = 4.5 mA, a
// quarter of the 20 mA the datasheet measures brightness at.

void setup() {
  Serial.begin(9600);
  Serial.println("2.1 V across 470 Ohm is 4.5 mA.");
}

void loop() {
}
