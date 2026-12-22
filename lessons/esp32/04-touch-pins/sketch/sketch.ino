// ESP32 lesson 04: a touch pin as a button.
//
// Wiring:
//   touch pad (a coin or a bare wire end) -> IO4 (T0)
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// Keep hands off the pad while the board starts: the baseline is taken
// then.

const int PAD_PIN = 4;
const int LED_PIN = 23;
const int BASELINE_READS = 8;
const unsigned long POLL_MS = 20;

int baseline = 0;
int threshold = 0;
bool wasTouched = false;
bool ledOn = false;

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  long sum = 0;
  for (int i = 0; i < BASELINE_READS; i++) {
    sum += touchRead(PAD_PIN);
    delay(10);
  }
  baseline = sum / BASELINE_READS;
  // On the ESP32 a touch lowers the reading.
  threshold = baseline * 2 / 3;
  Serial.printf("Baseline: %d, threshold: %d\n", baseline, threshold);
}

void loop() {
  bool touched = touchRead(PAD_PIN) < threshold;
  if (touched && !wasTouched) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
  wasTouched = touched;
  delay(POLL_MS);
}
