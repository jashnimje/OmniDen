// A DHT22 on pin 2, read with the Adafruit DHT sensor library.
#include <DHT.h>

DHT dht(2, DHT22);

void setup() {
  Serial.begin(115200);
  dht.begin();
}

void loop() {
  delay(2100);
  float h = dht.readHumidity();
  float t = dht.readTemperature();
  if (isnan(h) || isnan(t)) {
    Serial.println("read failed");
    return;
  }
  Serial.print("T=");
  Serial.print(t, 1);
  Serial.print(" H=");
  Serial.println(h, 1);
}
