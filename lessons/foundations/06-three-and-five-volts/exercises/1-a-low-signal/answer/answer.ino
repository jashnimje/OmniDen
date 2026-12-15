// Foundations 06, exercise 1: a LOW signal through the divider.
//
// Wiring:
//   pin 7 -> 1 kOhm -> A0
//   A0 -> 1 kOhm -> 1 kOhm -> GND

const int SIGNAL_PIN = 7;
const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;

void setup() {
  pinMode(SIGNAL_PIN, OUTPUT);
  // 0 V in gives 0 V out: a divider scales, so LOW stays LOW.
  digitalWrite(SIGNAL_PIN, LOW);
  Serial.begin(9600);
}

void loop() {
  float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  Serial.print("volts: ");
  Serial.println(volts, 2);
  delay(500);
}
