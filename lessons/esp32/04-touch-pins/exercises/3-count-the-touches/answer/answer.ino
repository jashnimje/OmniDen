// ESP32 lesson 04, exercise 3: count the touches.
//
// Wiring:
//   touch pad -> IO4 (T0)
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int PAD_PIN = 4;
const int LED_PIN = 23;
const int BASELINE_READS = 8;
const unsigned long POLL_MS = 20;

int threshold = 0;
bool wasTouched = false;
bool ledOn = false;
unsigned long touches = 0;

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  long sum = 0;
  for (int i = 0; i < BASELINE_READS; i++) {
    sum += touchRead(PAD_PIN);
    delay(10);
  }
  int baseline = sum / BASELINE_READS;
  threshold = baseline * 2 / 3;
  Serial.printf("Baseline: %d, threshold: %d\n", baseline, threshold);
}

void loop() {
  bool touched = touchRead(PAD_PIN) < threshold;
  if (touched && !wasTouched) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    touches++;
    Serial.printf("Touches: %lu\n", touches);
  }
  wasTouched = touched;
  delay(POLL_MS);
}
