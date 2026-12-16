// Foundations 03, exercise 2: a 1 kOhm resistor.
//
// Wiring:
//   5V -> 1000 Ohm resistor -> LED long leg; LED short leg -> GND
//   A0 -> the junction of the resistor and the LED
//
// 3 V across 1000 Ohm is 3 mA, which the meter reads.
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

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
