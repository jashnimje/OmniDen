// ESP32 lesson 08, exercise 1: a button switches the light too.
//
// Wiring:
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   IO33 -> button -> GND
//
// Topics:
//   den/light/set     the board listens: "on" or "off"
//   den/light/state   the board says what the light is, kept by the broker
//   den/light/online  "online", or "offline" from the broker if the board
//                     goes away

#include <WiFi.h>
#include <PubSubClient.h>
#include <Preferences.h>

const int LED_PIN = 23;
const int BUTTON_PIN = 33;
const unsigned long DEBOUNCE_MS = 50;
const char *BROKER = "broker.local";
const int BROKER_PORT = 1883;
const char *BROKER_USER = "den";
const char *CLIENT_ID = "den-light";
const char *TOPIC_SET = "den/light/set";
const char *TOPIC_STATE = "den/light/state";
const char *TOPIC_ONLINE = "den/light/online";
const unsigned long RETRY_MS = 5000;
const unsigned long JOIN_TIMEOUT_MS = 20000;

WiFiClient net;
PubSubClient mqtt(net);
Preferences prefs;
String brokerPassword;
bool lightOn = false;
unsigned long lastTryMs = 0;
int stableButton = HIGH;
int lastButton = HIGH;
unsigned long buttonChangedMs = 0;

// True once per press, after the reading has held for DEBOUNCE_MS.
bool buttonPressed() {
  int reading = digitalRead(BUTTON_PIN);
  if (reading != lastButton) {
    lastButton = reading;
    buttonChangedMs = millis();
  }
  if (millis() - buttonChangedMs >= DEBOUNCE_MS && reading != stableButton) {
    stableButton = reading;
    return stableButton == LOW;
  }
  return false;
}

// The broker password lives in the chip's flash, typed once on the serial
// monitor, so it is never in the sketch.
String savedPassword() {
  prefs.begin("mqtt", false);
  String password = prefs.getString("password", "");
  if (password.length() == 0) {
    Serial.println("Type the broker password and press Enter");
    while (!Serial.available()) {
      delay(10);
    }
    password = Serial.readStringUntil('\n');
    password.trim();
    prefs.putString("password", password);
    Serial.println("Password saved");
  }
  prefs.end();
  return password;
}

void publishState() {
  // Retained: the broker keeps the last state for anyone who asks later.
  mqtt.publish(TOPIC_STATE, lightOn ? "on" : "off", true);
}

void setLight(bool on) {
  lightOn = on;
  digitalWrite(LED_PIN, on ? HIGH : LOW);
  publishState();
}

void onMessage(char *topic, byte *payload, unsigned int length) {
  String text;
  for (unsigned int i = 0; i < length; i++) {
    text += (char)payload[i];
  }
  Serial.printf("%s: %s\n", topic, text.c_str());
  if (text == "on") {
    setLight(true);
  } else if (text == "off") {
    setLight(false);
  }
}

// One try, no waiting: loop() calls it again after RETRY_MS if it fails.
void connectBroker() {
  Serial.println("Connecting to the broker");
  // The last will: if the board vanishes, the broker publishes "offline".
  bool ok = mqtt.connect(CLIENT_ID, BROKER_USER, brokerPassword.c_str(),
                         TOPIC_ONLINE, 1, true, "offline");
  if (!ok) {
    Serial.printf("Broker said %d, next try in %lu s\n", mqtt.state(),
                  RETRY_MS / 1000);
    return;
  }
  Serial.println("Connected to the broker");
  mqtt.publish(TOPIC_ONLINE, "online", true);
  mqtt.subscribe(TOPIC_SET);
  publishState();
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  brokerPassword = savedPassword();
  WiFi.mode(WIFI_STA);
  WiFi.begin();
  unsigned long startMs = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - startMs < JOIN_TIMEOUT_MS) {
    delay(100);
  }
  mqtt.setServer(BROKER, BROKER_PORT);
  mqtt.setCallback(onMessage);
  lastTryMs = millis();
  connectBroker();
}

void loop() {
  if (!mqtt.connected() && millis() - lastTryMs >= RETRY_MS) {
    lastTryMs = millis();
    if (WiFi.status() == WL_CONNECTED) {
      connectBroker();
    } else {
      WiFi.begin();
    }
  }
  // The same setLight() as a message, so the state is published either way.
  if (buttonPressed()) {
    setLight(!lightOn);
  }
  // Takes in messages and keeps the connection alive.
  mqtt.loop();
  delay(2);
}
