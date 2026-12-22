// ESP32 lesson 13, exercise 1: a version page for scripts.
//
// Wiring:
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoOTA.h>

const char *FIRMWARE_VERSION = "1.0.0";
const char *HOSTNAME = "den-light";
const char *UPDATE_PASSWORD_HASH = "6d0107a87967ea0747228a171507c6a7";
const int LED_PIN = 23;
const unsigned long JOIN_TIMEOUT_MS = 20000;

WebServer server(80);

void handleRoot() {
  String page = "<h1>Den light</h1><p>Firmware ";
  page += FIRMWARE_VERSION;
  page += "</p><p>Updates: ready</p>";
  server.send(200, "text/html", page);
}

// Plain data for a script: the version and the room for the next program.
void handleVersion() {
  String json = "{\"version\":\"";
  json += FIRMWARE_VERSION;
  json += "\",\"free\":";
  json += String((unsigned long)ESP.getFreeSketchSpace());
  json += "}";
  server.send(200, "application/json", json);
}

void startUpdates() {
  ArduinoOTA.setHostname(HOSTNAME);
  ArduinoOTA.setPasswordHash(UPDATE_PASSWORD_HASH);
  ArduinoOTA.onStart([]() {
    digitalWrite(LED_PIN, HIGH);
    Serial.println("Update starting");
  });
  ArduinoOTA.onEnd([]() {
    Serial.println("Update done, restarting");
  });
  ArduinoOTA.onError([](ota_error_t error) {
    digitalWrite(LED_PIN, LOW);
    Serial.printf("Update failed, error %u\n", error);
  });
  ArduinoOTA.begin();
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  Serial.printf("Firmware %s\n", FIRMWARE_VERSION);
  WiFi.begin();
  unsigned long started = millis();
  while (WiFi.status() != WL_CONNECTED) {
    if (millis() - started > JOIN_TIMEOUT_MS) {
      Serial.println("No Wi-Fi, restarting");
      ESP.restart();
    }
    delay(100);
  }
  startUpdates();
  server.on("/", handleRoot);
  server.on("/version", handleVersion);
  server.begin();
  Serial.printf("Ready for updates at %s.local\n", HOSTNAME);
}

void loop() {
  ArduinoOTA.handle();
  server.handleClient();
  delay(2);
}
