// ESP32-S3 and C3 lesson 01: native USB and its serial port.
//
// Wiring:
//   GPIO 4 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// Plug the cable into the socket marked USB, the S3's own USB on GPIO 19
// and 20, and turn on "USB CDC On Boot" so Serial is that port.

const int LED_PIN = 4;
const unsigned long WAIT_FOR_PORT_MS = 3000;
const unsigned long TICK_MS = 1000;

unsigned long tickedMs = 0;
int seconds = 0;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(115200);
  // The native port only opens once the computer has found the board
  // again after its reset. Wait for it, but never for ever: a board on a
  // charger has no computer at all.
  unsigned long started = millis();
  while (!Serial && millis() - started < WAIT_FOR_PORT_MS) {
    delay(10);
  }
  Serial.printf("Chip: %s, %d cores, %lu MHz\n", ESP.getChipModel(),
                ESP.getChipCores(), (unsigned long)ESP.getCpuFreqMHz());
#if ARDUINO_USB_CDC_ON_BOOT
  Serial.println("Serial: the S3's own USB, on GPIO 19 and 20");
#else
  Serial.println("Serial: the USB-to-serial chip, on GPIO 43 and 44");
#endif
}

void loop() {
  if (millis() - tickedMs >= TICK_MS) {
    tickedMs = millis();
    seconds++;
    digitalWrite(LED_PIN, seconds % 2 == 1 ? HIGH : LOW);
    Serial.printf("Seconds: %d\n", seconds);
  }
}
