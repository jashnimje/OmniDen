// ESP32 lesson 07, exercise 2: the knob on the page.
//
// Wiring:
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   knob: one end -> 3V3, the other -> GND, the middle -> IO34
//
// Open http://den-light.local/ from a phone or computer on the same Wi-Fi.
// Anyone on that Wi-Fi can open it too, so it switches only an LED.

#include <WiFi.h>
#include <WebServer.h>
#include <ESPmDNS.h>

const int LED_PIN = 23;
// IO34 is on ADC1, which still reads while Wi-Fi is on.
const int KNOB_PIN = 34;
const char *HOST_NAME = "den-light";
const unsigned long JOIN_TIMEOUT_MS = 20000;

WebServer server(80);
bool lightOn = false;

void setLight(bool on) {
  lightOn = on;
  digitalWrite(LED_PIN, on ? HIGH : LOW);
  Serial.printf("Light %s\n", on ? "on" : "off");
}

void showPage() {
  String page = "<!DOCTYPE html><html><head><meta name=\"viewport\" "
                "content=\"width=device-width\"><title>Den light</title>"
                "</head><body><h1>Den light</h1><p>The light is ";
  page += lightOn ? "on" : "off";
  page += ".</p><p>Knob: ";
  page += analogReadMilliVolts(KNOB_PIN);
  page += " mV</p><p><a href=\"/on\">On</a> <a href=\"/off\">Off</a></p>"
          "</body></html>";
  server.send(200, "text/html", page);
}

// After a switch, send the browser back to the page, so a refresh does not
// switch the light again.
void backToPage() {
  server.sendHeader("Location", "/");
  server.send(303);
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  analogSetPinAttenuation(KNOB_PIN, ADC_11db);
  WiFi.mode(WIFI_STA);
  WiFi.begin();
  unsigned long startMs = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - startMs < JOIN_TIMEOUT_MS) {
    delay(100);
  }
  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("No Wi-Fi: run lesson 6 first to save a network");
    return;
  }
  Serial.print("Open http://");
  Serial.println(WiFi.localIP());
  if (MDNS.begin(HOST_NAME)) {
    Serial.printf("or http://%s.local/\n", HOST_NAME);
  }
  server.on("/", showPage);
  server.on("/on", []() {
    setLight(true);
    backToPage();
  });
  server.on("/off", []() {
    setLight(false);
    backToPage();
  });
  server.onNotFound([]() { server.send(404, "text/plain", "Not found"); });
  server.begin();
}

void loop() {
  // Answers any request that has arrived. A long delay here would keep
  // every browser waiting.
  server.handleClient();
  delay(2);
}
