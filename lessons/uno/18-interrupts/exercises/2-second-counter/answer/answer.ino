// Lesson 18, exercise 2: two buttons, each counted by its own interrupt.

const int BUTTON1_PIN = 2;  // INT0
const int BUTTON2_PIN = 3;  // INT1
const unsigned long BUSY_MS = 500;

volatile unsigned int presses1 = 0;
volatile unsigned int presses2 = 0;
unsigned int shown1 = 0;
unsigned int shown2 = 0;

void onPress1() {
  presses1++;
}

void onPress2() {
  presses2++;
}

void setup() {
  pinMode(BUTTON1_PIN, INPUT_PULLUP);
  pinMode(BUTTON2_PIN, INPUT_PULLUP);
  Serial.begin(9600);
  Serial.println("Press either button.");
  attachInterrupt(digitalPinToInterrupt(BUTTON1_PIN), onPress1, FALLING);
  attachInterrupt(digitalPinToInterrupt(BUTTON2_PIN), onPress2, FALLING);
}

void loop() {
  // One quiet window copies both, so the two counts belong to the same moment.
  noInterrupts();
  unsigned int count1 = presses1;
  unsigned int count2 = presses2;
  interrupts();

  if (count1 != shown1) {
    Serial.print("button 1: ");
    Serial.println(count1);
    shown1 = count1;
  }
  if (count2 != shown2) {
    Serial.print("button 2: ");
    Serial.println(count2);
    shown2 = count2;
  }

  delay(BUSY_MS);
}
