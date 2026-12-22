// ESP32-S3 lesson 05, exercise 2: touch code for both chips.
//
// Wiring:
//   GPIO 4 (touch channel T4 on the S3, T0 on the ESP32) -> a pad
//   GPIO 17 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int TOUCH_PIN = 4;
const int LED_PIN = 17;
const int BASELINE_READS = 8;
const unsigned long READ_MS = 20;

uint32_t baseline = 0;
bool wasTouched = false;
bool ledOn = false;

// The S3 counts up when a finger adds to the pad; the ESP32 counts down.
#if defined(CONFIG_IDF_TARGET_ESP32S3)
const char *TOUCH_WAY = "rises";
bool isTouched(uint32_t reading) { return reading > baseline + baseline / 2; }
#else
const char *TOUCH_WAY = "falls";
bool isTouched(uint32_t reading) { return reading < baseline * 2 / 3; }
#endif

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  uint32_t sum = 0;
  for (int i = 0; i < BASELINE_READS; i++) {
    sum += touchRead(TOUCH_PIN);
    delay(READ_MS);
  }
  baseline = sum / BASELINE_READS;
  Serial.printf("Touch %s when touched on this chip\n", TOUCH_WAY);
}

void loop() {
  bool touched = isTouched(touchRead(TOUCH_PIN));
  if (touched && !wasTouched) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
  wasTouched = touched;
  delay(READ_MS);
}
