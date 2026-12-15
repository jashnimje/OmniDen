// INT0 on pin 2 counts falling edges; a pin-change interrupt on A0 counts
// every change. Both counts print every 100 ms.
volatile unsigned int falls = 0;
volatile unsigned int changes = 0;

void onFall() {
  falls++;
}

ISR(PCINT1_vect) {
  changes++;
}

void setup() {
  Serial.begin(115200);
  pinMode(2, INPUT_PULLUP);
  pinMode(A0, INPUT_PULLUP);
  attachInterrupt(digitalPinToInterrupt(2), onFall, FALLING);
  PCMSK1 |= _BV(PCINT8);
  PCICR |= _BV(PCIE1);
}

void loop() {
  noInterrupts();
  unsigned int f = falls, c = changes;
  interrupts();
  Serial.print("falls=");
  Serial.print(f);
  Serial.print(" changes=");
  Serial.println(c);
  delay(100);
}
