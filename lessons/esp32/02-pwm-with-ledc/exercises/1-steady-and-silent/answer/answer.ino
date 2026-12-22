// ESP32 lesson 02, exercise 1: steady, at a quarter, above hearing.
//
// Wiring:
//   IO18 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// 80 MHz / 20 kHz = 4000 ticks a period, so 11 bits (2048) fit and 10
// bits (1024 steps) do. A quarter of 1024 is 256.

const int LED_PIN = 18;
const uint32_t PWM_HZ = 20000;
const uint8_t PWM_BITS = 10;
const int QUARTER_DUTY = (1 << PWM_BITS) / 4;

void setup() {
  Serial.begin(115200);
  if (!ledcAttach(LED_PIN, PWM_HZ, PWM_BITS)) {
    Serial.println("That frequency and resolution do not fit.");
    return;
  }
  ledcWrite(LED_PIN, QUARTER_DUTY);
  Serial.printf("IO%d at %d of %d\n", LED_PIN, QUARTER_DUTY, 1 << PWM_BITS);
}

void loop() {}
