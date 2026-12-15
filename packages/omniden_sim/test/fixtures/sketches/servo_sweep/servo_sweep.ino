// A servo on pin 9: 0, 90, then 180 degrees, a second each.
#include <Servo.h>

Servo arm;

void setup() {
  Serial.begin(115200);
  arm.attach(9);
}

void loop() {
  const int angles[] = {0, 90, 180};
  for (int i = 0; i < 3; i++) {
    arm.write(angles[i]);
    Serial.print("angle ");
    Serial.println(angles[i]);
    delay(1000);
  }
}
