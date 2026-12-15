// Increment and decrement, before and after, on several types.
int counter = 0;

int next() { return ++counter; }

void setup() {
  Serial.begin(115200);
  int a = 5;
  int b = a++;
  int c = ++a;
  Serial.println(a);
  Serial.println(b);
  Serial.println(c);
  byte x = 255;
  x++;
  Serial.println(x);
  x--;
  Serial.println(x);
  int8_t s = -128;
  s--;
  Serial.println(s);
  float f = 0.5;
  f++;
  Serial.println(f);
  int arr[3] = {10, 20, 30};
  int i = 0;
  arr[i++] += 5;
  Serial.println(arr[0]);
  Serial.println(i);
  int *p = arr;
  p++;
  Serial.println(*p);
  Serial.println(*p++);
  Serial.println(*p);
  int n1 = next();
  int n2 = next();
  Serial.println(n1 + n2 * 10);
  Serial.println(counter);
}

void loop() {}
