// Lesson 18, exercise 3: debounce inside the interrupt routine with millis().

const int BUTTON_PIN = 2;
const unsigned long BUSY_MS = 500;
// Bounces come a few ms apart. A falling edge after this much quiet is a
// real press.
const unsigned long QUIET_MS = 30;

volatile unsigned int presses = 0;
volatile unsigned long lastEdgeMs = 0;
unsigned int shown = 0;

// Sees every edge, both ways. Letting go bounces too, and those bounces
// make falling edges, but they come right after other edges, never after
// a quiet spell.
void onEdge() {
  unsigned long now = millis();
  bool down = digitalRead(BUTTON_PIN) == LOW;
  if (down && now - lastEdgeMs >= QUIET_MS) {
    presses++;
  }
  lastEdgeMs = now;
}

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  Serial.begin(9600);
  Serial.println("Press the button.");
  attachInterrupt(digitalPinToInterrupt(BUTTON_PIN), onEdge, CHANGE);
}

void loop() {
  noInterrupts();
  unsigned int count = presses;
  interrupts();

  if (count != shown) {
    Serial.print("presses: ");
    Serial.println(count);
    shown = count;
  }

  delay(BUSY_MS);
}
