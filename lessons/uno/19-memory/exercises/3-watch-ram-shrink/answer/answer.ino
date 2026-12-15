// Lesson 19, exercise 3: a big local array takes its bytes from free RAM
// while its function runs, and gives them back when it returns.

const int BUFFER_SIZE = 500;

int freeRam() {
  extern int __heap_start;
  extern int *__brkval;
  int heapEnd = __brkval == 0 ? (int)&__heap_start : (int)__brkval;
  // SP is the chip's stack pointer: the next free byte at the stack's end.
  return SP - heapEnd;
}

void useBuffer() {
  char buffer[BUFFER_SIZE];
  // Handing the array to Serial makes the compiler keep all of it. An
  // array it can see is never read whole gets trimmed away.
  memset(buffer, '-', BUFFER_SIZE - 1);
  buffer[BUFFER_SIZE - 1] = '\0';
  Serial.print(F("Free RAM inside: "));
  Serial.println(freeRam());
  Serial.println(buffer + BUFFER_SIZE - 21);
}

void setup() {
  Serial.begin(9600);
  Serial.print(F("Free RAM before: "));
  Serial.println(freeRam());
  useBuffer();
  Serial.print(F("Free RAM after: "));
  Serial.println(freeRam());
}

void loop() {
}
