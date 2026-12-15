// Recursion, default arguments, overloading and prototypes.
long factorial(int n);

int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }

int scale(int v, int by = 10) { return v * by; }

int pick(int v) { return 1; }
int pick(long v) { return 2; }
int pick(float v) { return 3; }
int pick(const char *v) { return 4; }

void noReturn(int &out) {
  out = 9;
  return;
}

void setup() {
  Serial.begin(115200);
  Serial.println(factorial(10));
  Serial.println(factorial(13));
  Serial.println(fib(15));
  Serial.println(scale(4));
  Serial.println(scale(4, 3));
  Serial.println(pick(1));
  Serial.println(pick(1L));
  Serial.println(pick(1.5f));
  Serial.println(pick("x"));
  int v = 0;
  noReturn(v);
  Serial.println(v);
}

long factorial(int n) {
  if (n <= 1) return 1;
  return n * factorial(n - 1);
}

void loop() {}
