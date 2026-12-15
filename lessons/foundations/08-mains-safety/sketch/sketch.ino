// Foundations 08: the mains rules.
//
// Wiring: none. Nothing in this track touches mains, so the board is alone.

void setup() {
  Serial.begin(9600);
  Serial.println("Rule 1: nothing touches mains until the capstone stage.");
  Serial.println("Rule 2: prove every relay build on a 12 V load first.");
  Serial.println("Rule 3: a mains build needs an enclosure, a fuse and rated wire.");
  Serial.println("Rule 4: an electrician checks it before it is switched on.");
}

void loop() {
  // The rules print once; press reset to see them again.
}
