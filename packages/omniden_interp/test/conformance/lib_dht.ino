// The DHT library decodes the sensor's five bytes. The test sends 65.2 %
// and 23.4 C, then -5.5 C, then a frame with a bad checksum.
#include <DHT.h>

DHT dht(7, DHT22);

void show() {
  float h = dht.readHumidity();
  float t = dht.readTemperature();
  if (isnan(h) || isnan(t)) {
    Serial.println("no reading");
    return;
  }
  Serial.print(t, 1);
  Serial.print(" C ");
  Serial.print(h, 1);
  Serial.print(" % ");
  Serial.print(dht.readTemperature(true), 2);
  Serial.println(" F");
}

void setup() {
  Serial.begin(115200);
  dht.begin();
  show();
  delay(2500);
  show();
  delay(2500);
  show();
}

void loop() {}
