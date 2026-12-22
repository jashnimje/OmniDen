// ESP32 lesson 02: PWM with LEDC.
//
// Wiring:
//   IO18 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// LEDC counts an 80 MHz clock. At 5 kHz a period is 16000 ticks, so up
// to 13 bits fit; this sketch uses 8.

const int LED_PIN = 18;
const uint32_t PWM_HZ = 5000;
const uint8_t PWM_BITS = 8;
const int MAX_DUTY = (1 << PWM_BITS) - 1;
const unsigned long STEP_MS = 4;

void setup() {
  Serial.begin(115200);
  if (!ledcAttach(LED_PIN, PWM_HZ, PWM_BITS)) {
    Serial.println("That frequency and resolution do not fit.");
    return;
  }
  Serial.printf("PWM on IO%d: %lu Hz, %d bits\n", LED_PIN,
                (unsigned long)PWM_HZ, PWM_BITS);
}

void loop() {
  for (int duty = 0; duty <= MAX_DUTY; duty++) {
    ledcWrite(LED_PIN, duty);
    delay(STEP_MS);
  }
  for (int duty = MAX_DUTY; duty >= 0; duty--) {
    ledcWrite(LED_PIN, duty);
    delay(STEP_MS);
  }
}
