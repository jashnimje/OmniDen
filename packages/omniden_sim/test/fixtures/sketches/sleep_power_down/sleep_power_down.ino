// Sleeps in power-down mode, woken by the watchdog about once a second,
// and prints each wake. Power-down stops the timers, so only the watchdog
// ends each sleep.
#include <avr/interrupt.h>
#include <avr/sleep.h>
#include <avr/wdt.h>

volatile unsigned int wakes = 0;

ISR(WDT_vect) { wakes++; }

void setup() {
  Serial.begin(115200);
  Serial.println("start");
  Serial.flush();
  cli();
  wdt_reset();
  // Interrupt only, about 1 s: WDP2 | WDP1.
  WDTCSR = _BV(WDCE) | _BV(WDE);
  WDTCSR = _BV(WDIE) | _BV(WDP2) | _BV(WDP1);
  sei();
  set_sleep_mode(SLEEP_MODE_PWR_DOWN);
}

void loop() {
  sleep_mode();
  Serial.print("wake ");
  Serial.println(wakes);
  Serial.flush();
}
