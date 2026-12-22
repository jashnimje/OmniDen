// ESP32 lesson 04, exercise 2: an on pad and an off pad.
//
// Wiring:
//   on pad -> IO4 (T0), off pad -> IO27 (T7)
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int ON_PAD_PIN = 4;
const int OFF_PAD_PIN = 27;
const int LED_PIN = 23;
const int BASELINE_READS = 8;
const unsigned long POLL_MS = 20;

int onThreshold = 0;
int offThreshold = 0;

// Two thirds of the pad's reading with nothing touching it.
int thresholdFor(int pin) {
  long sum = 0;
  for (int i = 0; i < BASELINE_READS; i++) {
    sum += touchRead(pin);
    delay(10);
  }
  return sum / BASELINE_READS * 2 / 3;
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  onThreshold = thresholdFor(ON_PAD_PIN);
  offThreshold = thresholdFor(OFF_PAD_PIN);
  Serial.printf("Thresholds: on %d, off %d\n", onThreshold, offThreshold);
}

void loop() {
  if (touchRead(ON_PAD_PIN) < onThreshold) {
    digitalWrite(LED_PIN, HIGH);
  }
  if (touchRead(OFF_PAD_PIN) < offThreshold) {
    digitalWrite(LED_PIN, LOW);
  }
  delay(POLL_MS);
}
