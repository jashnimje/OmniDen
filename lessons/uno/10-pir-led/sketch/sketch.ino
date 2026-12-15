// Lesson 10: a motion sensor lights the LED.
//
// Wiring:
//   HC-SR501 VCC -> 5V, GND -> GND, OUT -> pin 2
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
// Jumper on H, time pot fully anticlockwise.

const int PIR_PIN = 2;
const int LED_PIN = 9;
const unsigned long WARM_UP_MS = 60000;

bool wasMotion = false;

void setup() {
  // The sensor drives OUT both high and low, so no pull-up.
  pinMode(PIR_PIN, INPUT);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Warming up. Keep still for 60 s.");
  // Its output cannot be trusted until it has learned the room, and
  // there is nothing else to do yet, so blocking here is fine.
  delay(WARM_UP_MS);
  Serial.println("Ready");
}

void loop() {
  // 3.3 V from the sensor is above the Uno's 3.0 V HIGH line.
  bool motion = digitalRead(PIR_PIN) == HIGH;
  digitalWrite(LED_PIN, motion ? HIGH : LOW);
  if (motion != wasMotion) {
    Serial.println(motion ? "Motion" : "Still");
    wasMotion = motion;
  }
}
