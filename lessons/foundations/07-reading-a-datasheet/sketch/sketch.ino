// Foundations 07: reading a datasheet to pick a resistor.
//
// Wiring:
//   5V -> 220 Ohm resistor -> blue LED long leg; LED short leg -> GND
//
// From the LED's datasheet: about 3.1 V at 10 mA. So
// (5 - 3.1) / 0.010 = 190 Ohm, and the next kit value up is 220 Ohm.

void setup() {
  Serial.begin(9600);
  Serial.println("1.9 V across 220 Ohm is 8.6 mA, under the LED's 20 mA.");
}

void loop() {
  // Nothing to repeat: the 5V pin and the resistor set the current.
}
