// Lesson 03, exercise 1: analogWrite on pin 4, which has no PWM.
//
// Wiring:
//   pin 4 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 4;
const unsigned long STEP_MS = 1000;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
}

void loop() {
  // Below 128 the core can only write LOW on a pin with no timer.
  analogWrite(LED_PIN, 100);
  Serial.println("analogWrite 100");
  delay(STEP_MS);

  // 128 and up becomes HIGH: fully on, not 78 % on.
  analogWrite(LED_PIN, 200);
  Serial.println("analogWrite 200");
  delay(STEP_MS);
}
