// && and || stop as soon as the answer is known.
int calls = 0;

bool check(bool v) {
  calls++;
  return v;
}

void setup() {
  Serial.begin(115200);
  if (check(false) && check(true)) Serial.println("wrong");
  Serial.println(calls);
  if (check(true) || check(true)) Serial.println("first true");
  Serial.println(calls);
  bool r = check(true) && check(false);
  Serial.println(r);
  Serial.println(calls);
  int *p = 0;
  if (p != 0 && *p == 3) Serial.println("never");
  Serial.println(!0);
  Serial.println(!5);
  Serial.println(3 && 0);
  Serial.println(0 || -2);
  int n = 0;
  while (n < 10 && check(n != 4)) n++;
  Serial.println(n);
  Serial.println(calls);
}

void loop() {}
