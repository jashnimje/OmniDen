// ESP32 lesson 08, exercise 3: publish the knob when it moves.
//
// Wiring:
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   knob: one end -> 3V3, the other -> GND, the middle -> IO34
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
const char *BROKER = "broker.local";
const int BROKER_PORT = 1883;
const char *BROKER_USER = "den";
const char *CLIENT_ID = "den-light";
const char *TOPIC_SET = "den/light/set";
const char *TOPIC_STATE = "den/light/state";
const char *TOPIC_ONLINE = "den/light/online";
const char *TOPIC_KNOB = "den/knob/mv";
const int KNOB_PIN = 34;
const int KNOB_STEP_MV = 50;
const unsigned long KNOB_EVERY_MS = 200;
const unsigned long RETRY_MS = 5000;
const unsigned long JOIN_TIMEOUT_MS = 20000;

WiFiClient net;
PubSubClient mqtt(net);
Preferences prefs;
String brokerPassword;
bool lightOn = false;
unsigned long lastTryMs = 0;
int sentMv = -1000;
unsigned long knobReadMs = 0;

// Publishes the knob's voltage only when it moved by KNOB_STEP_MV or more,
// so a still knob sends nothing.
void publishKnob() {
  if (!mqtt.connected() || millis() - knobReadMs < KNOB_EVERY_MS) return;
  knobReadMs = millis();
  int mv = analogReadMilliVolts(KNOB_PIN);
  if (abs(mv - sentMv) < KNOB_STEP_MV) return;
  sentMv = mv;
  char text[8];
  snprintf(text, sizeof text, "%d", mv);
  mqtt.publish(TOPIC_KNOB, text);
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
  analogSetPinAttenuation(KNOB_PIN, ADC_11db);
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
  publishKnob();
  // Takes in messages and keeps the connection alive.
  mqtt.loop();
  delay(2);
}
