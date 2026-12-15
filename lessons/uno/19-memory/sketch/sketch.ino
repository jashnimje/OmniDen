// Lesson 19: a boot counter in EEPROM, text kept in flash, and free RAM.
//
// Wiring: none. The board alone.

#include <EEPROM.h>

const int BOOT_COUNT_ADDRESS = 0;
// A byte that was never written reads 255, so 255 means "no boots yet".
const byte ERASED = 255;

// The bytes between the top of the heap (or of the variables, when the
// heap is empty) and the stack are the RAM nobody is using yet.
int freeRam() {
  extern int __heap_start;
  extern int *__brkval;
  int heapEnd = __brkval == 0 ? (int)&__heap_start : (int)__brkval;
  // SP is the chip's stack pointer: the next free byte at the stack's end.
  return SP - heapEnd;
}

void setup() {
  Serial.begin(9600);

  byte count = EEPROM.read(BOOT_COUNT_ADDRESS);
  if (count == ERASED) {
    count = 0;
  }
  count++;
  // Every write wears the cell a little, so write once per boot, not in loop().
  EEPROM.write(BOOT_COUNT_ADDRESS, count);

  // F() leaves the text in flash, so it takes no RAM.
  Serial.print(F("Boot count: "));
  Serial.println(count);
  Serial.print(F("Free RAM: "));
  Serial.print(freeRam());
  Serial.println(F(" bytes"));
}

void loop() {
}
