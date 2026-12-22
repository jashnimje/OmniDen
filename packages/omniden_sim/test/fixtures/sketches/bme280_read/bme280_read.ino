// A BME280 at 0x76, read with the Adafruit BME280 library.
#include <Wire.h>
#include <Adafruit_BME280.h>

Adafruit_BME280 bme;

void setup() {
  Serial.begin(115200);
  if (!bme.begin(0x76)) {
    Serial.println("no sensor");
    while (true) {
    }
  }
  Serial.println("found");
}

void loop() {
  Serial.print("T=");
  Serial.print(bme.readTemperature(), 2);
  Serial.print(" H=");
  Serial.print(bme.readHumidity(), 1);
  Serial.print(" P=");
  Serial.println(bme.readPressure(), 0);
  delay(500);
}
