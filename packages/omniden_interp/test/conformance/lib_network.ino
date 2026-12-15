// Wi-Fi, HTTPClient and PubSubClient against the simulated network.
#include <WiFi.h>
#include <HTTPClient.h>
#include <PubSubClient.h>

WiFiClient net;
PubSubClient mqtt(net);
int received = 0;

void onMessage(char *topic, byte *payload, unsigned int length) {
  received++;
  Serial.print("got ");
  Serial.print(topic);
  Serial.print(" = ");
  for (unsigned int i = 0; i < length; i++) Serial.print((char)payload[i]);
  Serial.println();
}

void setup() {
  Serial.begin(115200);
  WiFi.mode(WIFI_STA);
  WiFi.begin("home", "secret");
  int tries = 0;
  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    tries++;
  }
  Serial.print("joined after ");
  Serial.println(tries);
  Serial.println(WiFi.localIP());
  HTTPClient http;
  http.begin("http://example.test/temp");
  int code = http.GET();
  Serial.println(code);
  Serial.println(http.getString());
  http.end();
  mqtt.setServer("broker.test", 1883);
  mqtt.setCallback(onMessage);
  Serial.println(mqtt.connect("board-1") ? "broker ok" : "broker refused");
  mqtt.subscribe("den/led");
  mqtt.publish("den/state", "up", true);
}

void loop() {
  mqtt.loop();
  if (received >= 2) {
    Serial.println("two messages");
    received = 0;
  }
}
