// typedef, auto and the range for loop.
typedef unsigned long Millis;
typedef struct {
  int id;
  float level;
} Reading;

void setup() {
  Serial.begin(115200);
  Millis wait = 1500;
  Serial.println(wait * 3);
  Reading r = {7, 0.5};
  Serial.println(r.id);
  Serial.println(r.level);
  auto x = 40000;
  Serial.println(x + 1);
  auto f = 2.5f;
  Serial.println(f * 2);
  int values[] = {4, 8, 15, 16, 23, 42};
  int total = 0;
  for (int v : values) total += v;
  Serial.println(total);
  for (auto &v : values) v *= 2;
  Serial.println(values[5]);
  Reading many[2] = {{1, 1.5}, {2, 2.5}};
  float sum = 0;
  for (auto m : many) sum += m.level;
  Serial.println(sum);
  boolean ok = true;
  Serial.println(ok);
  word w = 65535;
  w++;
  Serial.println(w);
}

void loop() {}
