// int is 16 bits on the Uno, so 30000 + 10000 wraps to -25536. The
// volatile one makes the CPU do the add instead of the compiler.
volatile int b = 30000;

void setup() {
  Serial.begin(9600);
  int a = 30000;
  a = a + 10000;
  Serial.println(a);
  b = b + 10000;
  Serial.println(b);
}

void loop() {
}
