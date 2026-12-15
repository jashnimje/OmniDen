// for, while and do-while, with break and continue.
void setup() {
  Serial.begin(115200);
  int sum = 0;
  for (int i = 1; i <= 100; i++) sum += i;
  Serial.println(sum);
  int n = 0;
  while (true) {
    n++;
    if (n % 2 == 0) continue;
    if (n > 9) break;
    Serial.print(n);
    Serial.print(' ');
  }
  Serial.println();
  int k = 10;
  do {
    k -= 3;
  } while (k > 0);
  Serial.println(k);
  int count = 0;
  for (int a = 0; a < 5; a++) {
    for (int b = 0; b < 5; b++) {
      if (b > a) break;
      count++;
    }
  }
  Serial.println(count);
  unsigned char c = 250;
  int steps = 0;
  while (c != 4) {
    c++;
    steps++;
  }
  Serial.println(steps);
  for (int i = 3; i--;) Serial.print(i);
  Serial.println();
  int x = 0;
  for (;;) {
    if (++x == 5) break;
  }
  Serial.println(x);
}

void loop() {}
