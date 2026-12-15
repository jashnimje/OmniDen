// Lesson 04: an LED on pin 5, a PWM pin: full, a quarter, then off.
//
// Wiring:
//   pin 5 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 5;  // marked ~ on the board: timer 0 can drive it
const int QUARTER = 64;  // 64 / 255 is about 25 %
const unsigned long STEP_MS = 1000;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("LED on pin 5: full, a quarter, off.");
}

void loop() {
  // digitalWrite also stops any PWM left running on the pin.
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
