// Foundations 09, exercise 2: measure before you change anything. The code does
// not change; the fix is turning the LED round.
//
// Wiring:
//   5V rail -> 330 Ohm resistor, e10 to i10, across the centre channel
//   LED long leg in h10; short leg in h11; h11's strip -> GND rail
//
// The sketch says what it expects, so a reading that differs stands out.

void setup() {
  Serial.begin(9600);
  Serial.println("Version 1. Expect 5 V between the rails and about 9 mA through the LED.");
}

void loop() {
  // Nothing to repeat: the 5V pin powers the loop.
}
