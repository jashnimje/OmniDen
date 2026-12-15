// Lesson 12: drive a magnetic buzzer through an NPN transistor.
//
// Wiring:
//   pin 8 -> 1 kOhm -> transistor base
//   transistor emitter -> GND
//   5V -> buzzer + ; buzzer - -> transistor collector
//   1N4148 across the buzzer: stripe (cathode) to 5V, other end to the collector

const int BUZZER_PIN = 8;
// Near the resonance of a small magnetic buzzer, where it is loudest.
const unsigned int BEEP_HZ = 2700;
const unsigned long BEEP_MS = 200;
const unsigned long GAP_MS = 800;

void setup() {
  pinMode(BUZZER_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Buzzer on pin 8, through the transistor.");
}

void loop() {
  // The pin only feeds the base, about 4.3 mA. The buzzer's current
  // flows from 5V through the transistor and never through the pin.
  tone(BUZZER_PIN, BEEP_HZ, BEEP_MS);
  Serial.println("Beep");
  delay(BEEP_MS + GAP_MS);
}
