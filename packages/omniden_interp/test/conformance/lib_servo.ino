// The Servo library turns angles into pulse widths.
#include <Servo.h>

Servo arm;
Servo other;

void setup() {
  Serial.begin(115200);
  Serial.println(arm.attached());
  arm.attach(9);
  Serial.println(arm.attached());
  Serial.println(arm.readMicroseconds());
  arm.write(90);
  Serial.println(arm.readMicroseconds());
  Serial.println(arm.read());
  arm.write(200);
  Serial.println(arm.read());
  arm.write(-10);
  Serial.println(arm.readMicroseconds());
  arm.writeMicroseconds(1000);
  Serial.println(arm.read());
  other.attach(10, 500, 2400);
  other.write(45);
  Serial.println(other.readMicroseconds());
  arm.detach();
  Serial.println(arm.attached());
}

void loop() {}
