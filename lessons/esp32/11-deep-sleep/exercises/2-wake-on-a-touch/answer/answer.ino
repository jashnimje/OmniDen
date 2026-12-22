// ESP32 lesson 11, exercise 2: wake on a touch as well.
//
// Wiring:
//   IO33 -> button -> GND
//   IO23 -> 220 Ohm resistor -> green LED long leg; LED short leg -> GND
//   IO4 (touch pin T0) -> a bare wire end or copper pad
//
// Each wake starts the sketch again from setup(). It does its short job,
// lights the LED while it is awake, and goes back to sleep. Only the
// RTC_DATA_ATTR variable remembers anything between wakes.

#include <driver/rtc_io.h>

const int BUTTON_PIN = 33;
const gpio_num_t BUTTON_GPIO = GPIO_NUM_33;
const int LED_PIN = 23;
const uint64_t SLEEP_SECONDS = 5;
const uint64_t US_PER_SECOND = 1000000ULL;
const int AWAKE_MS = 200;
const int TOUCH_PIN = T0;
const int TOUCH_THRESHOLD = 40;

// Kept in the RTC memory, which stays powered in deep sleep. A plain
// variable starts again at 0 on every wake.
RTC_DATA_ATTR int bootCount = 0;

const char *wakeWords(esp_sleep_wakeup_cause_t cause) {
  switch (cause) {
    case ESP_SLEEP_WAKEUP_TIMER:
      return "the timer";
    case ESP_SLEEP_WAKEUP_EXT0:
      return "the button";
    case ESP_SLEEP_WAKEUP_TOUCHPAD:
      return "a touch";
    default:
      return "power on";
  }
}

void setup() {
  Serial.begin(115200);
  bootCount++;
  Serial.printf("Boot %d: woke by %s\n", bootCount,
                wakeWords(esp_sleep_get_wakeup_cause()));

  // The job: here only the LED, lit while the board is awake.
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, HIGH);
  delay(AWAKE_MS);
  digitalWrite(LED_PIN, LOW);

  // A button still held would wake the board again at once.
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  while (digitalRead(BUTTON_PIN) == LOW) {
    delay(10);
  }
  // The same for a finger still on the pad: a touch reads below the
  // threshold on the ESP32.
  while (touchRead(TOUCH_PIN) < TOUCH_THRESHOLD) {
    delay(10);
  }

  // In deep sleep the normal pull-up is off, so turn on the RTC one, and
  // wake when IO33 goes low (pressed) or the timer runs out.
  rtc_gpio_pullup_en(BUTTON_GPIO);
  rtc_gpio_pulldown_dis(BUTTON_GPIO);
  esp_sleep_enable_ext0_wakeup(BUTTON_GPIO, 0);
  esp_sleep_enable_timer_wakeup(SLEEP_SECONDS * US_PER_SECOND);
  touchSleepWakeUpEnable(TOUCH_PIN, TOUCH_THRESHOLD);
  esp_sleep_enable_touchpad_wakeup();

  Serial.printf("Sleeping for %d s\n", (int)SLEEP_SECONDS);
  Serial.flush();
  esp_deep_sleep_start();
}

void loop() {
  // Never reached: deep sleep ends with a fresh start in setup().
}
