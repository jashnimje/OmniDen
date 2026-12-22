// ESP32-S3 and C3 lesson 01, exercise 1: echo what you type.
//
// Wiring:
//   GPIO 4 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 4;
const unsigned long WAIT_FOR_PORT_MS = 3000;
const unsigned long TICK_MS = 1000;

unsigned long tickedMs = 0;
int seconds = 0;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(115200);
  unsigned long started = millis();
  while (!Serial && millis() - started < WAIT_FOR_PORT_MS) {
    delay(10);
  }
  Serial.printf("Chip: %s, %d cores, %lu MHz\n", ESP.getChipModel(),
                ESP.getChipCores(), (unsigned long)ESP.getCpuFreqMHz());
}

void loop() {
  if (Serial.available()) {
    String line = Serial.readStringUntil('\n');
    line.trim();
    Serial.print("You typed: ");
    Serial.println(line);
  }
  if (millis() - tickedMs >= TICK_MS) {
    tickedMs = millis();
    seconds++;
    digitalWrite(LED_PIN, seconds % 2 == 1 ? HIGH : LOW);
    Serial.printf("Seconds: %d\n", seconds);
  }
}
