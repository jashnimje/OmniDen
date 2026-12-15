// Lesson 03: an LED on pin 4, one second on and one second off.
//
// Wiring:
//   pin 4 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 4;  // no ~ on the board: on or off, no PWM
const unsigned long ON_MS = 1000;
const unsigned long OFF_MS = 1000;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("LED on pin 4: one second on, one second off.");
}

void loop() {
  digitalWrite(LED_PIN, HIGH);
  Serial.println("LED on");
  delay(ON_MS);

  digitalWrite(LED_PIN, LOW);
  Serial.println("LED off");
  delay(OFF_MS);
}
