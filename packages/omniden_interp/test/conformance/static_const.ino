// static locals keep their value, const globals size arrays, volatile works.
const int SIZE = 4;
const float RATIO = 0.25;
volatile int ticks = 0;
static int fileCount = 7;

int nextId() {
  static int id = 100;
  return id++;
}

int calls() {
  static int n;
  n++;
  return n;
}

void setup() {
  Serial.begin(115200);
  int buf[SIZE * 2];
  Serial.println(sizeof(buf) / sizeof(buf[0]));
  Serial.println(nextId());
  Serial.println(nextId());
  Serial.println(nextId());
  calls();
  calls();
  Serial.println(calls());
  ticks += 5;
  Serial.println(ticks);
  Serial.println(RATIO * SIZE);
  Serial.println(fileCount);
  for (int i = 0; i < 3; i++) {
    static int inLoop = 0;
    inLoop += i;
    Serial.println(inLoop);
  }
}

void loop() {}
