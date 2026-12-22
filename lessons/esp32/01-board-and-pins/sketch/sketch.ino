// ESP32 lesson 01: the board and its pins.
//
// Wiring:
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// IO23 is a safe pin: not read at boot, not the flash, not input only.

const int LED_PIN = 23;
const unsigned long BLINK_MS = 500;

// Why the chip started, in words. A board that restarts by itself says
// why here: a crash, a watchdog or a brown-out.
const char *resetWords(esp_reset_reason_t reason) {
  switch (reason) {
    case ESP_RST_POWERON:
      return "power on";
    case ESP_RST_SW:
      return "a restart from the sketch";
    case ESP_RST_PANIC:
      return "a crash";
    case ESP_RST_DEEPSLEEP:
      return "waking from deep sleep";
    default:
      return "something else, such as a watchdog or a brown-out";
  }
}

void setup() {
  Serial.begin(115200);
  Serial.printf("Chip: %s, %d cores, %lu MHz\n", ESP.getChipModel(),
                ESP.getChipCores(), (unsigned long)ESP.getCpuFreqMHz());
  Serial.printf("Flash: %lu MB\n",
                (unsigned long)(ESP.getFlashChipSize() / (1024 * 1024)));
  Serial.printf("Started by: %s\n", resetWords(esp_reset_reason()));
  pinMode(LED_PIN, OUTPUT);
}

void loop() {
  digitalWrite(LED_PIN, HIGH);
  delay(BLINK_MS);
  digitalWrite(LED_PIN, LOW);
  delay(BLINK_MS);
}
