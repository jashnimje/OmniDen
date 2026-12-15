// Foundations 03, exercise 3: the LED's own forward voltage.
//
// Wiring:
//   5V -> 470 Ohm resistor -> LED long leg; LED short leg -> GND
//   A0 -> the junction of the resistor and the LED

const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;
const float RESISTOR_OHMS = 470.0;

void setup() {
  Serial.begin(9600);
}

void loop() {
  // The LED sits between A0 and GND, so A0's voltage is the LED's.
  float ledVolts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  float currentMa = (SUPPLY_VOLTS - ledVolts) / RESISTOR_OHMS * 1000.0;
  Serial.print("led_volts: ");
  Serial.print(ledVolts, 2);
  Serial.print(" current_ma: ");
  Serial.println(currentMa, 1);
  delay(500);
}
