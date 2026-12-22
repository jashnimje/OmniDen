// ESP32 lesson 13, exercise 2: count the starts.
//
// Wiring:
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoOTA.h>
#include <Preferences.h>

const char *FIRMWARE_VERSION = "1.0.0";
const char *HOSTNAME = "den-light";
const char *UPDATE_PASSWORD_HASH = "6d0107a87967ea0747228a171507c6a7";
const int LED_PIN = 23;
const unsigned long JOIN_TIMEOUT_MS = 20000;

WebServer server(80);
Preferences prefs;
int starts = 0;

void handleRoot() {
  String page = "<h1>Den light</h1><p>Firmware ";
  page += FIRMWARE_VERSION;
  page += "</p><p>Started ";
  page += String(starts);
  page += " times</p><p>Updates: ready</p>";
  server.send(200, "text/html", page);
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
  // One more start, kept in flash so it survives the restart.
  prefs.begin("den", false);
  starts = prefs.getInt("starts", 0) + 1;
  prefs.putInt("starts", starts);
  Serial.printf("Firmware %s, start %d\n", FIRMWARE_VERSION, starts);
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
  server.begin();
  Serial.printf("Ready for updates at %s.local\n", HOSTNAME);
}

void loop() {
  ArduinoOTA.handle();
  server.handleClient();
  delay(2);
}
