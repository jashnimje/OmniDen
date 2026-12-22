// ESP32 lesson 14, exercise 3: a page for the station.
//
// Wiring:
//   BME280 VCC -> 3V3, GND -> GND, SDA -> IO21, SCL -> IO22
//   OLED   VCC -> 3V3, GND -> GND, SDA -> IO21, SCL -> IO22
//
// Reads the BME280, shows the reading on the OLED, and publishes it over
// MQTT. Wi-Fi comes from the network the board saved in lesson 6.

#include <WiFi.h>
#include <WebServer.h>
#include <ESPmDNS.h>
#include <PubSubClient.h>
#include <Wire.h>
#include <Adafruit_BME280.h>
#include <Adafruit_SSD1306.h>

const uint8_t BME_ADDRESS = 0x76;
const uint8_t OLED_ADDRESS = 0x3C;
const char *MQTT_HOST = "broker.local";
const int MQTT_PORT = 1883;
const char *CLIENT_ID = "den-station";
const char *ONLINE_TOPIC = "den/station/online";
const unsigned long SHOW_MS = 2000;
const unsigned long PUBLISH_MS = 10000;
const unsigned long WIFI_RETRY_MS = 15000;
const unsigned long BROKER_RETRY_MS = 5000;

Adafruit_BME280 bme;
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
WiFiClient net;
PubSubClient mqtt(net);
WebServer server(80);
bool named = false;

unsigned long shownMs = 0;
unsigned long publishedMs = 0;
unsigned long wifiTriedMs = 0;
unsigned long brokerTriedMs = 0;
bool brokerTried = false;
bool publishedOnce = false;

// Stops here with the reason on the serial port, rather than run with a
// part that is not answering.
void stop(const char *why) {
  Serial.println(why);
  for (;;) {
    delay(1000);
  }
}

// Wi-Fi and the broker, joined again whenever either drops. Each retry
// waits its turn, so the station keeps reading and showing in between.
void stayConnected() {
  if (WiFi.status() != WL_CONNECTED) {
    if (millis() - wifiTriedMs >= WIFI_RETRY_MS) {
      wifiTriedMs = millis();
      Serial.println("Joining Wi-Fi");
      WiFi.begin();
    }
    return;
  }
  if (mqtt.connected()) return;
  if (brokerTried && millis() - brokerTriedMs < BROKER_RETRY_MS) return;
  brokerTried = true;
  brokerTriedMs = millis();
  // The broker publishes "offline" for the station if it vanishes.
  if (mqtt.connect(CLIENT_ID, ONLINE_TOPIC, 1, true, "offline")) {
    mqtt.publish(ONLINE_TOPIC, "online", true);
    Serial.println("Broker joined");
  } else {
    Serial.printf("Broker said %d, trying again\n", mqtt.state());
  }
}

void show(float t, float h) {
  oled.clearDisplay();
  oled.setTextColor(SSD1306_WHITE);
  oled.setTextSize(2);
  oled.setCursor(0, 0);
  oled.printf("%.1f C", t);
  oled.setCursor(0, 24);
  oled.printf("%.0f %%", h);
  oled.display();
}

void publish(float t, float h, float hpa) {
  char text[16];
  snprintf(text, sizeof text, "%.1f", t);
  mqtt.publish("den/station/temperature", text, true);
  snprintf(text, sizeof text, "%.0f", h);
  mqtt.publish("den/station/humidity", text, true);
  snprintf(text, sizeof text, "%.1f", hpa);
  mqtt.publish("den/station/pressure", text, true);
  Serial.printf("Sent %.1f C, %.0f %%, %.1f hPa\n", t, h, hpa);
}

void handleRoot() {
  char page[160];
  snprintf(page, sizeof page,
           "<h1>Den station</h1><p>%.1f C</p><p>%.0f %%</p><p>%.1f hPa</p>",
           bme.readTemperature(), bme.readHumidity(),
           bme.readPressure() / 100.0F);
  server.send(200, "text/html", page);
}

void setup() {
  Serial.begin(115200);
  if (!bme.begin(BME_ADDRESS)) stop("No BME280 at 0x76: check SDA, SCL and power");
  if (!oled.begin(SSD1306_SWITCHCAPVCC, OLED_ADDRESS)) stop("No OLED at 0x3C");
  WiFi.begin();
  wifiTriedMs = millis();
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  server.on("/", handleRoot);
  server.begin();
  Serial.println("Station started");
}

void loop() {
  stayConnected();
  // The name can only be given out once the board is on the network.
  if (!named && WiFi.status() == WL_CONNECTED) {
    named = MDNS.begin("den-station");
  }
  server.handleClient();
  mqtt.loop();
  float t = bme.readTemperature();
  float h = bme.readHumidity();
  float hpa = bme.readPressure() / 100.0F;
  if (millis() - shownMs >= SHOW_MS) {
    shownMs = millis();
    show(t, h);
  }
  bool due = !publishedOnce || millis() - publishedMs >= PUBLISH_MS;
  if (mqtt.connected() && due) {
    publishedOnce = true;
    publishedMs = millis();
    publish(t, h, hpa);
  }
  delay(10);
}
