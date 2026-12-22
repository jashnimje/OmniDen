// ESP32 lesson 13, exercise 3: updates only after a button press.
//
// Wiring:
//   IO33 -> button -> GND
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoOTA.h>

const char *FIRMWARE_VERSION = "1.0.0";
const char *HOSTNAME = "den-light";
const char *UPDATE_PASSWORD_HASH = "6d0107a87967ea0747228a171507c6a7";
const int LED_PIN = 23;
const int BUTTON_PIN = 33;
const unsigned long JOIN_TIMEOUT_MS = 20000;
const unsigned long UPDATE_WINDOW_MS = 10000;

WebServer server(80);
bool updatesOpen = false;
unsigned long openedMs = 0;

void handleRoot() {
  String page = "<h1>Den light</h1><p>Firmware ";
  page += FIRMWARE_VERSION;
  page += "</p><p>Updates: ";
  page += updatesOpen ? "open" : "closed";
  page += "</p>";
  server.send(200, "text/html", page);
}

void openUpdates() {
  ArduinoOTA.setHostname(HOSTNAME);
  ArduinoOTA.setPasswordHash(UPDATE_PASSWORD_HASH);
  ArduinoOTA.onStart([]() {
    digitalWrite(LED_PIN, HIGH);
    Serial.println("Update starting");
  });
  ArduinoOTA.onError([](ota_error_t error) {
    digitalWrite(LED_PIN, LOW);
    Serial.printf("Update failed, error %u\n", error);
  });
  ArduinoOTA.begin();
  updatesOpen = true;
  openedMs = millis();
  Serial.printf("Updates open for %lu s\n", UPDATE_WINDOW_MS / 1000);
}

void closeUpdates() {
  ArduinoOTA.end();
  updatesOpen = false;
  Serial.println("Updates closed");
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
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
  server.on("/", handleRoot);
  server.begin();
  Serial.println("Updates closed");
}

void loop() {
  if (!updatesOpen && digitalRead(BUTTON_PIN) == LOW) {
    openUpdates();
  }
  if (updatesOpen) {
    ArduinoOTA.handle();
    if (millis() - openedMs >= UPDATE_WINDOW_MS) {
      closeUpdates();
    }
  }
  server.handleClient();
  delay(2);
}
