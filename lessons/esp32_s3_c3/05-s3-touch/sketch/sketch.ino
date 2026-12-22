// ESP32-S3 lesson 05: the S3's touch pins.
//
// Wiring:
//   GPIO 4 (touch channel T4) -> a wire end or a copper pad
//   GPIO 17 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// On the S3 a finger raises the touch reading. On the ESP32 it lowers it.

const int TOUCH_PIN = 4;
const int LED_PIN = 17;
const int BASELINE_READS = 8;
const unsigned long READ_MS = 20;

uint32_t threshold = 0;
bool wasTouched = false;
bool ledOn = false;

// The reading with nothing touching the pad, averaged over a few reads.
// Keep fingers off the pad while the board starts.
uint32_t measureBaseline() {
  uint32_t sum = 0;
  for (int i = 0; i < BASELINE_READS; i++) {
    sum += touchRead(TOUCH_PIN);
    delay(READ_MS);
  }
  return sum / BASELINE_READS;
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  uint32_t baseline = measureBaseline();
  // Touched means half as much again as the baseline.
  threshold = baseline + baseline / 2;
  Serial.printf("Baseline: %lu, threshold: %lu\n", (unsigned long)baseline,
                (unsigned long)threshold);
}

void loop() {
  bool touched = touchRead(TOUCH_PIN) > threshold;
  // Act once per touch, on the way in.
  if (touched && !wasTouched) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
  wasTouched = touched;
  delay(READ_MS);
}
