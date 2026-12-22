// ESP32 lesson 02, exercise 3: two LEDs in turn.
//
// Wiring:
//   IO18 -> 220 Ohm resistor -> red LED long leg; short leg -> GND
//   IO21 -> 220 Ohm resistor -> green LED long leg; short leg -> GND

const int RED_PIN = 18;
const int GREEN_PIN = 21;
const uint32_t PWM_HZ = 5000;
const uint8_t PWM_BITS = 8;
const int MAX_DUTY = (1 << PWM_BITS) - 1;
const unsigned long STEP_MS = 4;

void show(int duty) {
  ledcWrite(RED_PIN, duty);
  ledcWrite(GREEN_PIN, MAX_DUTY - duty);
  delay(STEP_MS);
}

void setup() {
  Serial.begin(115200);
  if (!ledcAttach(RED_PIN, PWM_HZ, PWM_BITS) ||
      !ledcAttach(GREEN_PIN, PWM_HZ, PWM_BITS)) {
    Serial.println("That frequency and resolution do not fit.");
  }
}

void loop() {
  for (int duty = 0; duty <= MAX_DUTY; duty++) {
    show(duty);
  }
  for (int duty = MAX_DUTY; duty >= 0; duty--) {
    show(duty);
  }
}
