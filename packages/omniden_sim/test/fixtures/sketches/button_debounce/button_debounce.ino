// A button on pin 2 to ground, read with the internal pull-up and
// debounced: each press toggles the LED on pin 13 and prints the count.
const int buttonPin = 2;
const int ledPin = 13;
const unsigned long debounceMs = 50;

int stableState = HIGH;
int lastReading = HIGH;
unsigned long lastChange = 0;
int presses = 0;
bool ledOn = false;

void setup() {
  pinMode(buttonPin, INPUT_PULLUP);
  pinMode(ledPin, OUTPUT);
  Serial.begin(9600);
  Serial.println("ready");
}

void loop() {
  int reading = digitalRead(buttonPin);
  if (reading != lastReading) {
    lastChange = millis();
    lastReading = reading;
  }
  if (millis() - lastChange > debounceMs && reading != stableState) {
    stableState = reading;
    if (stableState == LOW) {
      presses++;
      ledOn = !ledOn;
      digitalWrite(ledPin, ledOn ? HIGH : LOW);
      Serial.print("presses: ");
      Serial.println(presses);
    }
  }
}
