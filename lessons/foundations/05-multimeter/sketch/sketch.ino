// Foundations 05: the multimeter.
//
// Wiring:
//   5V -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// The 5V pin lights the LED. The meter does the measuring in this lesson,
// so the sketch only reminds you how to hold it.

void setup() {
  Serial.begin(9600);
  Serial.println("Volts across a part. Current in series. Ohms with the power off.");
}

void loop() {
  // Nothing to repeat: the meter reads the loop, not the board.
}
