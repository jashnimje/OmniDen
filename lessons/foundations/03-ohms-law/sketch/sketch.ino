// Foundations 03: Ohm's law, V = I x R.
//
// Wiring:
//   5V -> 470 Ohm resistor -> LED long leg; LED short leg -> GND
//   A0 -> the junction of the resistor and the LED
//
// The resistor sits between 5V and A0, so the volts across it are
// 5 - V(A0), and Ohm's law turns that into the current: I = V / R.

const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;
const float RESISTOR_OHMS = 470.0;

void setup() {
  Serial.begin(9600);
}

void loop() {
  // The ADC gives 0 to 1023 for 0 to 5 V.
  float junctionVolts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  float resistorVolts = SUPPLY_VOLTS - junctionVolts;
  float currentMa = resistorVolts / RESISTOR_OHMS * 1000.0;
  Serial.print("current_ma: ");
  Serial.println(currentMa, 1);
  delay(500);
}
