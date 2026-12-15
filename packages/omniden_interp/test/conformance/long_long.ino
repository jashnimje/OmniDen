// 64-bit integers, printed in parts so every board can show them.
void printU64(uint64_t v) {
  char buf[21];
  int i = 20;
  buf[i] = 0;
  do {
    buf[--i] = '0' + (v % 10);
    v /= 10;
  } while (v > 0);
  Serial.println(&buf[i]);
}

void setup() {
  Serial.begin(115200);
  int64_t a = 3000000000LL;
  a *= 3;
  printU64(a);
  uint64_t big = 18446744073709551615ULL;
  printU64(big);
  printU64(big + 2);
  int64_t neg = -5;
  Serial.println(neg < 0 ? "negative" : "positive");
  uint64_t mask = 1ULL << 40;
  printU64(mask);
  Serial.println((long)(mask >> 30));
  long long ms = 86400000LL * 365;
  printU64(ms);
  uint32_t lo = (uint32_t)(ms & 0xFFFFFFFF);
  Serial.println(lo);
  Serial.println(sizeof(a));
  int64_t q = -7000000000LL / 3;
  Serial.println((long)(q / 1000000));
}

void loop() {}
