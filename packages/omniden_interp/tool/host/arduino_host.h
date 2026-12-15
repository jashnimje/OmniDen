// A small board core for checking the conformance suite on a host build.
// It is compiled for wasm32 with no C library (int and long are 32 bits,
// like the ESP32) and run in node by run_host.mjs. Print, printFloat and
// the number-to-text helpers follow the ESP32 board core 3.3 sources so
// the output is what an ESP32 prints. Only what the host-checkable
// sketches use is here.
#pragma once

typedef signed char int8_t;
typedef unsigned char uint8_t;
typedef short int16_t;
typedef unsigned short uint16_t;
typedef int int32_t;
typedef unsigned int uint32_t;
typedef long long int64_t;
typedef unsigned long long uint64_t;
typedef unsigned long size_t;
typedef uint8_t byte;
typedef uint16_t word;
typedef bool boolean;
#define NULL nullptr

extern "C" {
void host_write(int c);
double host_math(int op, double a, double b);
}

#define HIGH 0x1
#define LOW 0x0
#define INPUT 0x01
#define OUTPUT 0x03
#define INPUT_PULLUP 0x05
#define DEC 10
#define HEX 16
#define OCT 8
#define BIN 2
#define PI 3.1415926535897932384626433832795
#define PROGMEM
#define F(x) (x)
#define min(a, b) ((a) < (b) ? (a) : (b))
#define max(a, b) ((a) > (b) ? (a) : (b))
#define abs(x) ((x) > 0 ? (x) : -(x))
#define constrain(amt, low, high) ((amt) < (low) ? (low) : ((amt) > (high) ? (high) : (amt)))
#define sq(x) ((x) * (x))
#define bitRead(value, bit) (((value) >> (bit)) & 0x01)
#define bitSet(value, bit) ((value) |= (1UL << (bit)))
#define bitClear(value, bit) ((value) &= ~(1UL << (bit)))
#define bitWrite(value, bit, bitvalue) ((bitvalue) ? bitSet(value, bit) : bitClear(value, bit))
#define bit(b) (1UL << (b))
#define lowByte(w) ((uint8_t)((w) & 0xff))
#define highByte(w) ((uint8_t)((w) >> 8))
#define pgm_read_byte(addr) (*(const unsigned char *)(addr))
#define pgm_read_word(addr) (*(const unsigned short *)(addr))
#define strcpy_P strcpy
#define strlen_P strlen

static inline uint16_t makeWord(uint8_t h, uint8_t l) { return (h << 8) | l; }
#define word(...) makeWord(__VA_ARGS__)

// ------------------------------------------------------------------ math
static inline double sqrt(double x) { return __builtin_sqrt(x); }
static inline float sqrt(float x) { return __builtin_sqrtf(x); }
static inline double sqrt(int x) { return __builtin_sqrt(x); }
static inline double fabs(double x) { return __builtin_fabs(x); }
static inline float fabs(float x) { return __builtin_fabsf(x); }
static inline double floor(double x) { return __builtin_floor(x); }
static inline double ceil(double x) { return __builtin_ceil(x); }
static inline double pow(double a, double b) { return host_math(0, a, b); }
static inline double sin(double a) { return host_math(1, a, 0); }
static inline double cos(double a) { return host_math(2, a, 0); }
static inline double atan2(double a, double b) { return host_math(3, a, b); }
static inline double exp(double a) { return host_math(4, a, 0); }
static inline double log(double a) { return host_math(5, a, 0); }
static inline double fmod(double a, double b) { return host_math(6, a, b); }
static inline bool isnan(double x) { return x != x; }
static inline bool isnan(float x) { return x != x; }
static inline bool isinf(double x) { return x == __builtin_inf() || x == -__builtin_inf(); }

// ---------------------------------------------------------- C strings
static inline size_t strlen(const char *s) {
  size_t n = 0;
  while (s[n]) n++;
  return n;
}
static inline char *strcpy(char *d, const char *s) {
  char *o = d;
  while ((*d++ = *s++)) {
  }
  return o;
}
static inline char *strncpy(char *d, const char *s, size_t n) {
  size_t i = 0;
  for (; i < n && s[i]; i++) d[i] = s[i];
  for (; i < n; i++) d[i] = 0;
  return d;
}
static inline char *strcat(char *d, const char *s) {
  strcpy(d + strlen(d), s);
  return d;
}
static inline int strcmp(const char *a, const char *b) {
  while (*a && *a == *b) {
    a++;
    b++;
  }
  return (unsigned char)*a - (unsigned char)*b;
}
static inline int strncmp(const char *a, const char *b, size_t n) {
  for (size_t i = 0; i < n; i++) {
    if (a[i] != b[i] || !a[i]) return (unsigned char)a[i] - (unsigned char)b[i];
  }
  return 0;
}
static inline const char *strchr(const char *s, int c) {
  for (; *s; s++)
    if (*s == (char)c) return s;
  return c == 0 ? s : nullptr;
}
static inline const char *strstr(const char *h, const char *n) {
  size_t len = strlen(n);
  for (; *h; h++)
    if (strncmp(h, n, len) == 0) return h;
  return len == 0 ? h : nullptr;
}
static inline void *memset(void *p, int v, size_t n) {
  unsigned char *b = (unsigned char *)p;
  for (size_t i = 0; i < n; i++) b[i] = v;
  return p;
}
static inline int toupper(int c) { return c >= 'a' && c <= 'z' ? c - 32 : c; }
static inline long atol(const char *s) {
  while (*s == ' ' || (*s >= 9 && *s <= 13)) s++;
  bool neg = false;
  if (*s == '-' || *s == '+') neg = *s++ == '-';
  long v = 0;
  while (*s >= '0' && *s <= '9') v = v * 10 + (*s++ - '0');
  return neg ? -v : v;
}
static inline int atoi(const char *s) { return (int)atol(s); }
static inline double atof(const char *s) {
  while (*s == ' ') s++;
  bool neg = false;
  if (*s == '-' || *s == '+') neg = *s++ == '-';
  double v = 0;
  while (*s >= '0' && *s <= '9') v = v * 10 + (*s++ - '0');
  if (*s == '.') {
    s++;
    double scale = 0.1;
    while (*s >= '0' && *s <= '9') {
      v += (*s++ - '0') * scale;
      scale /= 10;
    }
  }
  return neg ? -v : v;
}

static void reverse(char *b, char *e) {
  for (char *i = b, *j = e - 1; i < j; i++, j--) {
    char t = *i;
    *i = *j;
    *j = t;
  }
}
// newlib: negative numbers only for base 10, otherwise the unsigned bits.
static inline char *utoa(unsigned v, char *s, int base) {
  char *o = s;
  do {
    *s++ = "0123456789abcdefghijklmnopqrstuvwxyz"[v % base];
    v /= base;
  } while (v);
  *s = 0;
  reverse(o, s);
  return o;
}
static inline char *itoa(int v, char *s, int base) {
  if (base == 10 && v < 0) {
    s[0] = '-';
    utoa((unsigned)-v, s + 1, base);
    return s;
  }
  return utoa((unsigned)v, s, base);
}
// ESP32 stdlib_noniso.c ltoa: a minus sign in every base.
static inline char *ltoa(long value, char *result, int base) {
  char *out = result;
  long quotient = value < 0 ? -value : value;
  do {
    const long tmp = quotient / base;
    *out = "0123456789abcdef"[quotient - (tmp * base)];
    ++out;
    quotient = tmp;
  } while (quotient);
  if (value < 0) *out++ = '-';
  reverse(result, out);
  *out = 0;
  return result;
}
static inline char *ultoa(unsigned long value, char *result, int base) { return utoa(value, result, base); }

// ESP32 stdlib_noniso.c dtostrf, verbatim.
static inline char *dtostrf(double number, signed int width, unsigned int prec, char *s) {
  bool negative = false;
  if (isnan(number)) {
    strcpy(s, "nan");
    return s;
  }
  if (isinf(number)) {
    strcpy(s, "inf");
    return s;
  }
  char *out = s;
  int fillme = width;
  if (prec > 0) fillme -= (prec + 1);
  if (number < 0.0) {
    negative = true;
    fillme--;
    number = -number;
  }
  double rounding = 2.0;
  for (unsigned int i = 0; i < prec; ++i) rounding *= 10.0;
  rounding = 1.0 / rounding;
  number += rounding;
  double tenpow = 1.0;
  unsigned int digitcount = 1;
  while (number >= 10.0 * tenpow) {
    tenpow *= 10.0;
    digitcount++;
  }
  number /= tenpow;
  fillme -= digitcount;
  while (fillme-- > 0) *out++ = ' ';
  if (negative) *out++ = '-';
  digitcount += prec;
  int8_t digit = 0;
  while (digitcount-- > 0) {
    digit = (int8_t)number;
    if (digit > 9) digit = 9;
    *out++ = (char)('0' | digit);
    if ((digitcount == prec) && (prec > 0)) *out++ = '.';
    number -= digit;
    number *= 10.0;
  }
  *out = 0;
  return s;
}

// ------------------------------------------------------------- String
class String {
 public:
  String() { b[0] = 0; }
  String(const char *s) { strcpy(b, s); }
  String(const String &o) { strcpy(b, o.b); }
  String(char c) {
    b[0] = c;
    b[1] = 0;
  }
  String(unsigned char v, unsigned char base = 10) { utoa(v, b, base); }
  String(int v, unsigned char base = 10) { itoa(v, b, base); }
  String(unsigned int v, unsigned char base = 10) { utoa(v, b, base); }
  String(long v, unsigned char base = 10) { ltoa(v, b, base); }
  String(unsigned long v, unsigned char base = 10) { ultoa(v, b, base); }
  String(float v, unsigned int places = 2) { dtostrf(v, places + 2, places, b); }
  String(double v, unsigned int places = 2) { dtostrf(v, places + 2, places, b); }
  String &operator=(const String &o) {
    strcpy(b, o.b);
    return *this;
  }
  unsigned int length() const { return strlen(b); }
  const char *c_str() const { return b; }
  char charAt(unsigned int i) const { return i < length() ? b[i] : 0; }
  void setCharAt(unsigned int i, char c) {
    if (i < length()) b[i] = c;
  }
  bool concat(const String &o) {
    strcat(b, o.b);
    return true;
  }
  bool concat(const char *s) {
    strcat(b, s);
    return true;
  }
  bool concat(char c) {
    char t[2] = {c, 0};
    return concat(t);
  }
  bool concat(unsigned char v) { return concat(String(v)); }
  bool concat(int v) { return concat(String(v)); }
  bool concat(unsigned int v) { return concat(String(v)); }
  bool concat(long v) { return concat(String(v)); }
  bool concat(unsigned long v) { return concat(String(v)); }
  bool concat(float v) {
    char t[20];
    return concat(dtostrf(v, 4, 2, t));
  }
  bool concat(double v) {
    char t[20];
    return concat(dtostrf(v, 4, 2, t));
  }
  template <typename T>
  String &operator+=(T v) {
    concat(v);
    return *this;
  }
  bool operator==(const char *s) const { return strcmp(b, s) == 0; }
  bool operator==(const String &s) const { return strcmp(b, s.b) == 0; }
  bool operator<(const String &s) const { return strcmp(b, s.b) < 0; }
  bool equalsIgnoreCase(const String &s) const {
    if (length() != s.length()) return false;
    for (unsigned int i = 0; i < length(); i++)
      if (toupper(b[i]) != toupper(s.b[i])) return false;
    return true;
  }
  bool startsWith(const String &p) const { return strncmp(b, p.b, p.length()) == 0; }
  bool endsWith(const String &p) const {
    unsigned int n = length(), m = p.length();
    return m <= n && strcmp(b + n - m, p.b) == 0;
  }
  int indexOf(char c) const {
    const char *f = strchr(b, c);
    return f ? f - b : -1;
  }
  int indexOf(const char *s) const {
    const char *f = strstr(b, s);
    return f ? f - b : -1;
  }
  int lastIndexOf(char c) const {
    for (int i = (int)length() - 1; i >= 0; i--)
      if (b[i] == c) return i;
    return -1;
  }
  String substring(unsigned int left, unsigned int right) const {
    if (left > right) {
      unsigned int t = left;
      left = right;
      right = t;
    }
    String out;
    if (left >= length()) return out;
    if (right > length()) right = length();
    strncpy(out.b, b + left, right - left);
    out.b[right - left] = 0;
    return out;
  }
  String substring(unsigned int left) const { return substring(left, length()); }
  void toUpperCase() {
    for (char *p = b; *p; p++) *p = toupper(*p);
  }
  void trim() {
    char *s = b;
    while (*s == ' ') s++;
    int n = strlen(s);
    while (n > 0 && s[n - 1] == ' ') n--;
    for (int i = 0; i < n; i++) b[i] = s[i];
    b[n] = 0;
  }
  void replace(const char *find, const char *with) {
    char out[128];
    out[0] = 0;
    size_t fl = strlen(find);
    for (const char *p = b; *p;) {
      if (strncmp(p, find, fl) == 0) {
        strcat(out, with);
        p += fl;
      } else {
        char t[2] = {*p++, 0};
        strcat(out, t);
      }
    }
    strcpy(b, out);
  }
  void remove(unsigned int index, unsigned int count) {
    unsigned int n = length();
    if (index >= n) return;
    if (index + count > n) count = n - index;
    for (unsigned int i = index; i + count <= n; i++) b[i] = b[i + count];
  }
  long toInt() const { return atol(b); }
  float toFloat() const { return atof(b); }
  void toCharArray(char *buf, unsigned int n) const {
    if (n == 0) return;
    unsigned int m = length() < n - 1 ? length() : n - 1;
    strncpy(buf, b, m);
    buf[m] = 0;
  }

 private:
  char b[128];
};

template <typename T>
static inline String operator+(const String &a, T v) {
  String r(a);
  r.concat(v);
  return r;
}
static inline String operator+(const char *a, const String &v) {
  String r(a);
  r.concat(v);
  return r;
}

// -------------------------------------------------------------- Print
class Print {
 public:
  size_t write(uint8_t c) {
    host_write(c);
    return 1;
  }
  size_t write(const char *s) {
    size_t n = 0;
    while (*s) n += write((uint8_t)*s++);
    return n;
  }
  size_t print(const String &s) { return write(s.c_str()); }
  size_t print(const char s[]) { return write(s); }
  size_t print(char c) { return write((uint8_t)c); }
  size_t print(unsigned char b, int base = DEC) { return print((unsigned long)b, base); }
  size_t print(int n, int base = DEC) { return print((long)n, base); }
  size_t print(unsigned int n, int base = DEC) { return print((unsigned long)n, base); }
  size_t print(long n, int base = DEC) {
    int t = 0;
    if (base == 10 && n < 0) {
      t = print('-');
      n = -n;
    }
    return printNumber(static_cast<unsigned long>(n), base) + t;
  }
  size_t print(unsigned long n, int base = DEC) {
    if (base == 0) return write(n);
    return printNumber(n, base);
  }
  size_t print(long long n, int base = DEC) {
    int t = 0;
    if (base == 10 && n < 0) {
      t = print('-');
      n = -n;
    }
    return printNumber64(static_cast<unsigned long long>(n), base) + t;
  }
  size_t print(unsigned long long n, int base = DEC) { return printNumber64(n, base); }
  size_t print(double n, int digits = 2) { return printFloat(n, digits); }
  size_t println() { return print("\r\n"); }
  template <typename T>
  size_t println(T v) {
    size_t n = print(v);
    return n + println();
  }
  template <typename T>
  size_t println(T v, int base) {
    size_t n = print(v, base);
    return n + println();
  }

 private:
  size_t printNumber(unsigned long n, uint8_t base) {
    char buf[8 * sizeof(n) + 1];
    char *str = &buf[sizeof(buf) - 1];
    *str = '\0';
    if (base < 2) base = 10;
    do {
      char c = n % base;
      n /= base;
      *--str = c < 10 ? c + '0' : c + 'A' - 10;
    } while (n);
    return write(str);
  }
  size_t printNumber64(unsigned long long n, uint8_t base) {
    char buf[8 * sizeof(n) + 1];
    char *str = &buf[sizeof(buf) - 1];
    *str = '\0';
    if (base < 2) base = 10;
    do {
      char c = n % base;
      n /= base;
      *--str = c < 10 ? c + '0' : c + 'A' - 10;
    } while (n);
    return write(str);
  }
  size_t printFloat(double number, uint8_t digits) {
    size_t n = 0;
    if (isnan(number)) return print("nan");
    if (isinf(number)) return print("inf");
    if (number > 4294967040.0) return print("ovf");
    if (number < -4294967040.0) return print("ovf");
    if (number < 0.0) {
      n += print('-');
      number = -number;
    }
    double rounding = 0.5;
    for (uint8_t i = 0; i < digits; ++i) rounding /= 10.0;
    number += rounding;
    unsigned long int_part = (unsigned long)number;
    double remainder = number - (double)int_part;
    n += print(int_part);
    if (digits > 0) n += print(".");
    while (digits-- > 0) {
      remainder *= 10.0;
      int toPrint = int(remainder);
      n += print(toPrint);
      remainder -= toPrint;
    }
    return n;
  }
};

class HardwareSerial : public Print {
 public:
  void begin(unsigned long) {}
};

static HardwareSerial Serial;

void setup();
void loop();
