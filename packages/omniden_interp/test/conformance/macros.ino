// Object-like and function-like macros, # and ##, and #if.
#define LED_COUNT 8
#define HALF (LED_COUNT / 2)
#define SQUARE(x) ((x) * (x))
#define BAD_SQUARE(x) x * x
#define LABEL(name) Serial.println(#name)
#define JOIN(a, b) a##b
#define MAX3(a, b, c) max(max(a, b), c)
#define VERSION 3

#if VERSION >= 3
const char *mode = "new";
#else
const char *mode = "old";
#endif

#ifdef UNDEFINED_THING
#error "this should be skipped"
#endif

#ifndef HALF
#error "HALF should be defined"
#endif

void setup() {
  Serial.begin(115200);
  Serial.println(LED_COUNT);
  Serial.println(HALF);
  Serial.println(SQUARE(3 + 1));
  Serial.println(BAD_SQUARE(3 + 1));
  LABEL(hello_world);
  int JOIN(my, Var) = 42;
  Serial.println(myVar);
  Serial.println(MAX3(4, 9, 2));
  Serial.println(mode);
  int i = 2;
  Serial.println(sq(i));
  Serial.println(constrain(15, 0, 10));
  Serial.println(min(3, -3));
  Serial.println(abs(-7));
#undef VERSION
#if defined(VERSION)
  Serial.println("still defined");
#else
  Serial.println("undefined now");
#endif
  Serial.println(__LINE__);
}

void loop() {}
