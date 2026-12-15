// Functions passed and stored as values. The typedef comes first because
// the sketch builder puts function prototypes above the first function.
typedef int (*Op)(int);

int addOne(int v) { return v + 1; }
int twice(int v) { return v * 2; }
int square(int v) { return v * v; }

Op ops[] = {addOne, twice, square};

int apply(Op f, int v) { return f(v); }

void hello() { Serial.println("hello"); }

void setup() {
  Serial.begin(115200);
  int v = 3;
  for (int i = 0; i < 3; i++) v = ops[i](v);
  Serial.println(v);
  Serial.println(apply(twice, 21));
  int (*fp)(int) = square;
  Serial.println(fp(9));
  fp = &addOne;
  Serial.println((*fp)(9));
  void (*greet)() = hello;
  greet();
  Op none = nullptr;
  Serial.println(none == nullptr);
}

void loop() {}
