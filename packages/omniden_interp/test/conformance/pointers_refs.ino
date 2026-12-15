// Pointers and references to the degree sketches use them.
void swap(int &a, int &b) {
  int t = a;
  a = b;
  b = t;
}

void swapPtr(int *a, int *b) {
  int t = *a;
  *a = *b;
  *b = t;
}

int sum(const int *values, int n) {
  int s = 0;
  for (int i = 0; i < n; i++) s += values[i];
  return s;
}

void fill(byte *buf, int n, byte v) {
  while (n--) *buf++ = v;
}

void setup() {
  Serial.begin(115200);
  int x = 1, y = 2;
  swap(x, y);
  Serial.println(x);
  Serial.println(y);
  swapPtr(&x, &y);
  Serial.println(x);
  Serial.println(y);
  int data[5] = {3, 1, 4, 1, 5};
  Serial.println(sum(data, 5));
  int *p = &data[1];
  Serial.println(*(p + 2));
  Serial.println(p[3]);
  Serial.println(p - data);
  Serial.println(p > data);
  int &r = data[4];
  r = 50;
  Serial.println(data[4]);
  byte buf[4];
  fill(buf, 4, 7);
  Serial.println(buf[0] + buf[3]);
  int *none = nullptr;
  Serial.println(none == NULL);
  const char *msg = "pointer";
  Serial.println(msg + 3);
  Serial.println(*msg);
  int **pp = &p;
  **pp = 99;
  Serial.println(data[1]);
}

void loop() {}
