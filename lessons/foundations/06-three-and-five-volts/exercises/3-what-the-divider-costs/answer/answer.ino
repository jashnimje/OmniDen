// Foundations 06, exercise 3: the current the divider draws from pin 7.
//
// Wiring:
//   pin 7 -> 1 kOhm -> A0
//   A0 -> 1 kOhm -> 1 kOhm -> GND (2 kOhm in all)
//
// Pin 7 stands in for a 5 V signal, such as the Uno's TX. A0 stands in for
// the input pin of a 3.3 V board, and reads what that pin would get.

const int SIGNAL_PIN = 7;
const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;

void setup() {
  pinMode(SIGNAL_PIN, OUTPUT);
  digitalWrite(SIGNAL_PIN, HIGH);
  Serial.begin(9600);
}

void loop() {
  // 5 x 2 / (1 + 2) = 3.33 V: inside what a 3.3 V pin takes.
  float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  Serial.print("volts: ");
  Serial.println(volts, 2);
  delay(500);
}
