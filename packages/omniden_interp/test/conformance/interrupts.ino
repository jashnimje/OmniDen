// An interrupt handler counts rising edges on pin 2 while loop() waits.
// The test sends five pulses during the first second.
volatile int edges = 0;
volatile unsigned long lastEdge = 0;

void onEdge() {
  edges++;
  lastEdge = millis();
}

void setup() {
  Serial.begin(115200);
  pinMode(2, INPUT);
  attachInterrupt(digitalPinToInterrupt(2), onEdge, RISING);
  delay(1000);
  noInterrupts();
  int seen = edges;
  unsigned long at = lastEdge;
  interrupts();
  Serial.print("edges: ");
  Serial.println(seen);
  Serial.print("last at: ");
  Serial.println(at);
  detachInterrupt(digitalPinToInterrupt(2));
  delay(1000);
  Serial.print("after detach: ");
  Serial.println(edges);
}

void loop() {}
