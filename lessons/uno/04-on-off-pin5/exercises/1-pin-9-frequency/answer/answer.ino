// Lesson 04, exercise 1: the same three steps on pin 9.
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 9;  // timer 1: about 490 Hz, half of pin 5's speed
const int QUARTER = 64;
const unsigned long STEP_MS = 1000;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("LED on pin 9: full, a quarter, off.");
}

void loop() {
  digitalWrite(LED_PIN, HIGH);
  Serial.println("Full");
  delay(STEP_MS);

  analogWrite(LED_PIN, QUARTER);
  Serial.println("Quarter");
  delay(STEP_MS);

  digitalWrite(LED_PIN, LOW);
  Serial.println("Off");
  delay(STEP_MS);
}
