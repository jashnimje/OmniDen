// ESP32 lesson 02, exercise 2: a note on the buzzer.
//
// Wiring:
//   IO18 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   IO19 -> passive buzzer + ; buzzer - -> GND

const int LED_PIN = 18;
const int BUZZER_PIN = 19;
const uint32_t PWM_HZ = 5000;
const uint8_t PWM_BITS = 8;
const int MAX_DUTY = (1 << PWM_BITS) - 1;
const unsigned long STEP_MS = 4;
const uint32_t LOW_A_HZ = 440;
const uint32_t HIGH_A_HZ = 880;
const unsigned long NOTE_MS = 500;

int duty = 0;
int direction = 1;
unsigned long stepAt = 0;
bool highNote = false;
unsigned long noteAt = 0;

void setup() {
  Serial.begin(115200);
  if (!ledcAttach(LED_PIN, PWM_HZ, PWM_BITS) ||
      !ledcAttach(BUZZER_PIN, LOW_A_HZ, PWM_BITS)) {
    Serial.println("That frequency and resolution do not fit.");
    return;
  }
  ledcWriteTone(BUZZER_PIN, LOW_A_HZ);
}

void loop() {
  unsigned long now = millis();
  if (now - stepAt >= STEP_MS) {
    stepAt = now;
    ledcWrite(LED_PIN, duty);
    if (duty + direction > MAX_DUTY || duty + direction < 0) {
      direction = -direction;
    }
    duty += direction;
  }
  if (now - noteAt >= NOTE_MS) {
    noteAt = now;
    highNote = !highNote;
    ledcWriteTone(BUZZER_PIN, highNote ? HIGH_A_HZ : LOW_A_HZ);
  }
}
