// ESP32-S3 and C3 lesson 02, exercise 1: a bigger screen.
//
// No wiring: the board alone, on the USB socket.
//
// Works out where a screen's frame buffer would fit: in PSRAM when the
// module has it, in the internal RAM when one free block is big enough.

const unsigned long WAIT_FOR_PORT_MS = 3000;
const unsigned long SCREEN_WIDTH = 320;
const unsigned long SCREEN_HEIGHT = 240;
const unsigned long BYTES_PER_PIXEL = 2;  // 16-bit colour
const unsigned long FRAME_BYTES = SCREEN_WIDTH * SCREEN_HEIGHT * BYTES_PER_PIXEL;
const unsigned long BIG_WIDTH = 480;
const unsigned long BIG_HEIGHT = 320;
const unsigned long BIG_FRAME_BYTES = BIG_WIDTH * BIG_HEIGHT * BYTES_PER_PIXEL;

// Where a buffer of this size can go. PSRAM first, as it has room to
// spare; then the internal RAM, but only if one block holds all of it.
const char *placeFor(unsigned long bytes) {
  if (ESP.getFreePsram() >= bytes) return "PSRAM";
  if (ESP.getMaxAllocHeap() >= bytes) return "internal RAM";
  return "too big for any free block";
}

void setup() {
  Serial.begin(115200);
  unsigned long started = millis();
  while (!Serial && millis() - started < WAIT_FOR_PORT_MS) {
    delay(10);
  }
  // Check the PSRAM is there before relying on it.
  unsigned long psram = ESP.getPsramSize();
  if (psram > 0) {
    Serial.printf("PSRAM: %lu bytes, %lu free\n", psram,
                  (unsigned long)ESP.getFreePsram());
  } else {
    Serial.println("PSRAM: 0 bytes, none found");
  }
  Serial.printf("Internal RAM: %lu bytes free, largest block %lu bytes\n",
                (unsigned long)ESP.getFreeHeap(),
                (unsigned long)ESP.getMaxAllocHeap());
  Serial.printf("Frame buffer of %lu bytes: %s\n", FRAME_BYTES,
                placeFor(FRAME_BYTES));
  Serial.printf("Frame buffer of %lu bytes: %s\n", BIG_FRAME_BYTES,
                placeFor(BIG_FRAME_BYTES));
}

void loop() {
  delay(1000);
}
