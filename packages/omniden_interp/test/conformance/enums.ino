// Plain enums and enum classes.
enum State { IDLE, RUNNING, DONE = 10, FAILED };
enum class Color : uint8_t { Red = 1, Green, Blue = 8 };

const char *stateName(State s) {
  switch (s) {
    case IDLE: return "idle";
    case RUNNING: return "running";
    case DONE: return "done";
    default: return "failed";
  }
}

void setup() {
  Serial.begin(115200);
  State s = IDLE;
  Serial.println(stateName(s));
  s = RUNNING;
  Serial.println(s);
  Serial.println(stateName(DONE));
  Serial.println(FAILED);
  Color c = Color::Green;
  Serial.println((int)c);
  Serial.println(c == Color::Green ? "green" : "not green");
  Serial.println((int)Color::Blue + 1);
  int steps[] = {IDLE, RUNNING, DONE};
  Serial.println(steps[2]);
  State next = (State)(s + 1);
  Serial.println(stateName(next));
}

void loop() {}
