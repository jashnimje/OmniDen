// Stepper.step waits between steps, so 100 steps at 60 rpm on a
// 200-step motor take half a second.
#include <Stepper.h>

Stepper motor(200, 8, 9, 10, 11);

void setup() {
  Serial.begin(115200);
  motor.setSpeed(60);
  unsigned long start = millis();
  motor.step(100);
  unsigned long took = millis() - start;
  Serial.println(took >= 490 && took <= 510 ? "about 500 ms" : "wrong time");
  Serial.print(digitalRead(8));
  Serial.print(digitalRead(9));
  Serial.print(digitalRead(10));
  Serial.println(digitalRead(11));
  motor.step(-3);
  Serial.print(digitalRead(8));
  Serial.print(digitalRead(9));
  Serial.print(digitalRead(10));
  Serial.println(digitalRead(11));
}

void loop() {}
