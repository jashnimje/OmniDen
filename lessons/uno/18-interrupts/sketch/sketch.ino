// Lesson 18: an interrupt counts button presses while loop() is busy.
//
// Wiring:
//   pin 2 -> button -> GND

const int BUTTON_PIN = 2;  // pin 2 is interrupt 0 (INT0) on the Uno
const unsigned long BUSY_MS = 500;

// volatile: the interrupt routine changes it behind loop()'s back, so the
// compiler must read it from memory every time instead of keeping a copy.
volatile unsigned int presses = 0;
unsigned int shown = 0;

// Runs the moment pin 2 falls. It only counts: anything slow here holds up
// every other interrupt, including the one that keeps millis() ticking.
void onPress() {
  presses++;
}

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  Serial.begin(9600);
  Serial.println("Press the button.");
  attachInterrupt(digitalPinToInterrupt(BUTTON_PIN), onPress, FALLING);
}

void loop() {
  // presses is two bytes and the CPU reads one at a time. With interrupts
  // off, the routine cannot change it halfway through the copy.
  noInterrupts();
  unsigned int count = presses;
  interrupts();

  if (count != shown) {
    Serial.print("presses: ");
    Serial.println(count);
    shown = count;
  }

  // Stands in for slow work. A press that comes and goes in here is still
  // counted, because the interrupt does not wait for loop().
  delay(BUSY_MS);
}
