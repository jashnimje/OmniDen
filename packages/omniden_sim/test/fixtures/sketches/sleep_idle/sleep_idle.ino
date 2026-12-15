// Sleeps in idle mode between timer interrupts and prints the time each
// time a second has passed, so the simulator can skip the idle time.
#include <avr/sleep.h>

unsigned long next = 1000;

void setup() {
  Serial.begin(115200);
  set_sleep_mode(SLEEP_MODE_IDLE);
}

void loop() {
  sleep_mode();
  if (millis() >= next) {
    Serial.print("t=");
    Serial.println(millis());
    next += 1000;
  }
}
