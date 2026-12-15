// Lesson 21, exercise 2: let the servo rest once it is in place.

#include <Servo.h>

const int SERVO_PIN = 9;
const unsigned long SETTLE_MS = 1000;

Servo arm;

void setup() {
  Serial.begin(9600);
  arm.attach(SERVO_PIN);
  arm.write(90);
  Serial.println("Servo at 90");
  delay(SETTLE_MS);
  arm.detach();
  Serial.println("Servo resting");
}

void loop() {}
