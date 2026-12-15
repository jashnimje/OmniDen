// The ternary operator takes the common type of its two choices.
int calls = 0;

int track(int v) {
  calls++;
  return v;
}

void setup() {
  Serial.begin(115200);
  int x = 7;
  Serial.println(x > 5 ? "big" : "small");
  Serial.println(x > 5 ? 1 : 2.5);
  Serial.println(x < 5 ? 1 : 2.5);
  Serial.println(x % 2 == 0 ? 'e' : 'o');
  int y = x > 3 ? x > 6 ? 3 : 2 : 1;
  Serial.println(y);
  int r = x ? track(10) : track(20);
  Serial.println(r);
  Serial.println(calls);
  int a, b;
  for (a = 0, b = 10; a < b; a += 3, b -= 3) {
  }
  Serial.println(a);
  Serial.println(b);
  int z = (a = 1, a + 5);
  Serial.println(z);
  unsigned int u = 1;
  Serial.println(x > 0 ? -1 : u);
}

void loop() {}
