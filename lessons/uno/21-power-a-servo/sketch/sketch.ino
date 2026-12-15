// Lesson 21: power a servo safely.
//
// Wiring:
//   servo signal (yellow or orange) -> pin 9
//   servo + (red) -> 5 V, from its own supply on the bench
//   servo - (brown or black) -> GND, joined to the Uno's GND

#include <Servo.h>

const int SERVO_PIN = 9;
const unsigned long HOLD_MS = 1000;

Servo arm;

void setup() {
  Serial.begin(9600);
  arm.attach(SERVO_PIN);
  arm.write(90);
  Serial.println("Servo at 90");
  delay(HOLD_MS);
  arm.write(0);
  Serial.println("Servo at 0");
  delay(HOLD_MS);
  arm.write(180);
  Serial.println("Servo at 180");
}

void loop() {
  // The servo holds its last angle on its own.
}
