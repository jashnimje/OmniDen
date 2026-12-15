// Foundations 01: voltage, current and a closed loop.
//
// Wiring:
//   5V -> 330 Ohm resistor -> LED long leg; LED short leg -> GND
//
// No pin drives the LED. The 5V pin is on whenever the board has power,
// so this sketch only says so on the serial monitor.

void setup() {
  Serial.begin(9600);
  Serial.println("The LED is lit by the 5V pin, not by code.");
}

void loop() {
  // Nothing to repeat: the loop of wire, resistor and LED does the work.
}
