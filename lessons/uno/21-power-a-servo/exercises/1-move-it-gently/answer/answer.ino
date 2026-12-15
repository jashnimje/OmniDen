// Lesson 21, exercise 1: move the servo gently, one degree at a time.

#include <Servo.h>

const int SERVO_PIN = 9;
const unsigned long STEP_MS = 15;

Servo arm;

void setup() {
  Serial.begin(9600);
  arm.attach(SERVO_PIN);
  arm.write(0);
  for (int angle = 0; angle <= 180; angle++) {
    arm.write(angle);
    delay(STEP_MS);
  }
  Serial.println("Servo at 180");
}

void loop() {}
