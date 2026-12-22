// Prints the firmware's pin profiles and the generated pin table as JSON,
// so test/agreement/firmware_test.dart can compare both with the
// catalogue. Built against firmware/omniden_node by that test.
#include <stdio.h>

#include "omni_boards.g.h"
#include "omni_core.h"

static void printProfile(const omni::BoardProfile& p, bool last) {
  printf("\"%s\":{\"caps\":[", p.name);
  for (int pin = 0; pin < 64; pin++) printf("%s%d", pin ? "," : "", p.caps(pin));
  printf("],\"spi\":[%d,%d,%d,%d],\"i2c\":[%d,%d]}%s", p.spi[0], p.spi[1], p.spi[2], p.spi[3], p.i2c[0], p.i2c[1],
         last ? "" : ",");
}

static void printTable(const char* name, const uint8_t* caps, int n, const int8_t* spi, const int8_t* i2c, bool last) {
  printf("\"%s\":{\"caps\":[", name);
  for (int pin = 0; pin < n; pin++) printf("%s%d", pin ? "," : "", caps[pin]);
  printf("],\"spi\":[%d,%d,%d,%d],\"i2c\":[%d,%d]}%s", spi[0], spi[1], spi[2], spi[3], i2c[0], i2c[1], last ? "" : ",");
}

#define TABLE(id, NAME, last) \
  printTable(id, omni::gen::NAME##_CAPS, omni::gen::NAME##_PINS, omni::gen::NAME##_SPI, omni::gen::NAME##_I2C, last)

int main() {
  printf("{\"firmware\":{");
  printProfile(omni::BOARD_ESP32, false);
  printProfile(omni::BOARD_ESP32S3, false);
  printProfile(omni::BOARD_ESP8266, false);
  printProfile(omni::BOARD_ESP01, false);
  printProfile(omni::BOARD_PICO_W, false);
  printProfile(omni::BOARD_UNO, false);
  printProfile(omni::BOARD_NANO, false);
  printProfile(omni::BOARD_HOST, true);
  printf("},\"generated\":{");
  TABLE("esp32", ESP32, false);
  TABLE("esp32s3", ESP32S3, false);
  TABLE("esp8266", ESP8266, false);
  TABLE("esp01", ESP01, false);
  TABLE("pico_w", PICO_W, false);
  TABLE("uno", UNO, false);
  TABLE("nano", NANO, true);
  printf("}}\n");
  return 0;
}
