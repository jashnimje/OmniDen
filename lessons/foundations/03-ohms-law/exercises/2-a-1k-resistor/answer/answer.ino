// Foundations 03, exercise 2: a 1 kOhm resistor.
//
// Wiring:
//   5V -> 1000 Ohm resistor -> LED long leg; LED short leg -> GND
//   A0 -> the junction of the resistor and the LED

const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;
// The sum must use the resistor that is really in the circuit.
const float RESISTOR_OHMS = 1000.0;

void setup() {
  Serial.begin(9600);
}

void loop() {
  float junctionVolts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  float resistorVolts = SUPPLY_VOLTS - junctionVolts;
  float currentMa = resistorVolts / RESISTOR_OHMS * 1000.0;
  Serial.print("current_ma: ");
  Serial.println(currentMa, 1);
  delay(500);
}
