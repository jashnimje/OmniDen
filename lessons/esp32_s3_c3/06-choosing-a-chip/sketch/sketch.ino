// ESP32-S3 and C3 lesson 06: choosing a chip.
//
// Wiring:
//   IO10 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// The ESP32 track's first blink, moved to the C3: it has no GPIO 23, so
// the LED moves to GPIO 10, a free pin on the C3. The same sketch runs on
// the ESP32 and the S3, and says what each chip has.

#if defined(CONFIG_IDF_TARGET_ESP32C3)
const int LED_PIN = 10;
const char *TOUCH = "no";
const char *DAC = "no";
const char *BLUETOOTH = "LE only";
const int ANALOG_PINS = 6;
#elif defined(CONFIG_IDF_TARGET_ESP32S3)
const int LED_PIN = 17;
const char *TOUCH = "yes, 14 pins, rises when touched";
const char *DAC = "no";
const char *BLUETOOTH = "LE only";
const int ANALOG_PINS = 20;
#else
const int LED_PIN = 23;
const char *TOUCH = "yes, 10 pins, falls when touched";
const char *DAC = "yes, GPIO 25 and 26";
const char *BLUETOOTH = "Classic and LE";
const int ANALOG_PINS = 18;
#endif

const unsigned long BLINK_MS = 500;

void setup() {
  Serial.begin(115200);
  int cores = ESP.getChipCores();
  Serial.printf("Chip: %s, %d %s, %lu MHz\n", ESP.getChipModel(), cores,
                cores == 1 ? "core" : "cores",
                (unsigned long)ESP.getCpuFreqMHz());
  Serial.printf("Analog pins: %d\n", ANALOG_PINS);
  Serial.printf("Touch: %s\n", TOUCH);
  Serial.printf("DAC: %s\n", DAC);
  Serial.printf("Bluetooth: %s\n", BLUETOOTH);
  uint32_t psram = ESP.getPsramSize();
  if (psram == 0) {
    Serial.println("PSRAM: none");
  } else {
    Serial.printf("PSRAM: %lu KB\n", (unsigned long)(psram / 1024));
  }
  Serial.printf("Blinking on GPIO %d\n", LED_PIN);
  pinMode(LED_PIN, OUTPUT);
}

void loop() {
  digitalWrite(LED_PIN, HIGH);
  delay(BLINK_MS);
  digitalWrite(LED_PIN, LOW);
  delay(BLINK_MS);
}
