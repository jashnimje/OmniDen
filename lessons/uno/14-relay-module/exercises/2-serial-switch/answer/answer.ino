// Lesson 14, exercise 2: switch the relay from the serial monitor.

const int RELAY_PIN = 7;
const int RELAY_ON = LOW;
const int RELAY_OFF = HIGH;

void setup() {
  digitalWrite(RELAY_PIN, RELAY_OFF);
  pinMode(RELAY_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Type on or off.");
}

void loop() {
  if (Serial.available() == 0) {
    return;
  }
  String command = Serial.readStringUntil('\n');
  command.trim();
  if (command == "on") {
    digitalWrite(RELAY_PIN, RELAY_ON);
    Serial.println("Relay on");
  } else if (command == "off") {
    digitalWrite(RELAY_PIN, RELAY_OFF);
    Serial.println("Relay off");
  } else {
    Serial.println("Type on or off.");
  }
}
