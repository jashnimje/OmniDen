// Lesson 01: blink the built-in LED and count the blinks on the serial monitor.
//
// Wiring: none. The Uno has its own LED on pin 13, marked L on the board.

const int LED_PIN = LED_BUILTIN;  // pin 13 on the Uno and the Nano
const unsigned long ON_MS = 500;
const unsigned long OFF_MS = 500;

// Declared outside loop() so the count survives from one loop() to the next.
unsigned long blinks = 0;

void setup() {
  // A pin starts as an input. It has to be an output to drive the LED.
  pinMode(LED_PIN, OUTPUT);
  // 9600 baud: the serial monitor must be set to the same speed.
  Serial.begin(9600);
  Serial.println("Hello from the Uno.");
}

void loop() {
  digitalWrite(LED_PIN, HIGH);
  delay(ON_MS);
  digitalWrite(LED_PIN, LOW);
  delay(OFF_MS);

  blinks++;
  Serial.print("Blink ");
  Serial.println(blinks);
}
