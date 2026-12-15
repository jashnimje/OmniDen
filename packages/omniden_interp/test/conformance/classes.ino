// Simple classes: constructors, initializer lists, methods, statics.
class Counter {
 public:
  Counter() : count(0), step(1) {}
  Counter(int start, int by) : count(start), step(by) {}
  void tick() { count += step; }
  int value() const { return count; }
  void reset();
  static int made;

 private:
  int count;
  int step;
};

int Counter::made = 0;

void Counter::reset() {
  count = 0;
  made++;
}

class Led {
 public:
  explicit Led(int p) : pin(p) {}
  int pin;
  bool on = false;
  int toggles = 0;
  void toggle() {
    on = !on;
    toggles++;
  }
};

class Pair {
 public:
  Pair(int a, int b) {
    first = a;
    second = b;
  }
  int first;
  int second;
  int sum() { return first + second; }
  Pair swapped() { return Pair(second, first); }
};

Counter global(100, 5);

void setup() {
  Serial.begin(115200);
  Counter c;
  for (int i = 0; i < 4; i++) c.tick();
  Serial.println(c.value());
  global.tick();
  Serial.println(global.value());
  global.reset();
  c.reset();
  Serial.println(Counter::made);
  Led led(13);
  led.toggle();
  led.toggle();
  led.toggle();
  Serial.println(led.on);
  Serial.println(led.toggles);
  Serial.println(led.pin);
  Pair p(3, 9);
  Pair q = p.swapped();
  Serial.println(q.first * 10 + q.second);
  Serial.println(Pair(4, 5).sum());
  Counter *cp = &c;
  cp->tick();
  Serial.println(cp->value());
}

void loop() {}
