// ESP32-S3 lesson 05, exercise 1: one pad for on, one for off.
//
// Wiring:
//   GPIO 4 -> the on pad, GPIO 5 -> the off pad
//   GPIO 17 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int ON_PIN = 4;
const int OFF_PIN = 5;
const int LED_PIN = 17;
const int BASELINE_READS = 8;
const unsigned long READ_MS = 20;

uint32_t onThreshold = 0;
uint32_t offThreshold = 0;
bool onWasTouched = false;
bool offWasTouched = false;

// Half as much again as the pad reads with nothing on it.
uint32_t thresholdFor(int pin) {
  uint32_t sum = 0;
  for (int i = 0; i < BASELINE_READS; i++) {
    sum += touchRead(pin);
    delay(READ_MS);
  }
  uint32_t baseline = sum / BASELINE_READS;
  return baseline + baseline / 2;
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  onThreshold = thresholdFor(ON_PIN);
  offThreshold = thresholdFor(OFF_PIN);
}

void loop() {
  bool onTouched = touchRead(ON_PIN) > onThreshold;
  bool offTouched = touchRead(OFF_PIN) > offThreshold;
  if (onTouched && !onWasTouched) {
    digitalWrite(LED_PIN, HIGH);
    Serial.println("LED on");
  }
  if (offTouched && !offWasTouched) {
    digitalWrite(LED_PIN, LOW);
    Serial.println("LED off");
  }
  onWasTouched = onTouched;
  offWasTouched = offTouched;
  delay(READ_MS);
}
