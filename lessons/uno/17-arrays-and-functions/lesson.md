---
id: uno-17
track: uno
number: 17
title: Arrays and functions run a light chase
board: uno
goal: Keep five LED pins in an array, loop over it, and light one LED at a time with a function that takes the LED's index.
parts:
  - {name: LED, kind: led, count: 5}
  - {name: 220 Ohm resistor, kind: resistor, count: 5}
check:
  kind: pin
  run_ms: 1300
  expect:
    - {pin: D3, at_ms: 100, level: high}
    - {pin: D4, at_ms: 100, level: low}
    - {pin: D4, at_ms: 300, level: high}
    - {pin: D3, at_ms: 300, level: low}
    - {pin: D5, at_ms: 500, level: high}
    - {pin: D6, at_ms: 700, level: high}
    - {pin: D7, at_ms: 900, level: high}
    - {pin: D6, at_ms: 900, level: low}
    - {pin: D3, at_ms: 1100, level: high}
    - {pin: D7, at_ms: 1100, level: low}
  prompt: One LED lights at a time, from the LED on pin 3 to the one on pin 7, a fifth of a second each, then the chase starts again.
quiz:
  - question: "With const int LED_PINS[] = {3, 4, 5, 6, 7};, what is LED_PINS[4]?"
    choices: ["6", "7", "There is no LED_PINS[4]"]
    answer: 1
    why: Counting starts at 0, so LED_PINS[0] is 3 and LED_PINS[4] is the fifth number, 7.
  - question: What does the sketch get if it reads LED_PINS[5], one past the end?
    choices:
      - The compiler stops with an error
      - Whatever happens to sit in memory after the array
      - It always reads 0
    answer: 1
    why: C++ does not check an index while the program runs, so it reads the bytes after the array, which hold something else entirely.
  - question: The sketch calls showOnly(2). Which pin's LED lights?
    choices: ["Pin 2", "Pin 5", "Pin 3"]
    answer: 1
    why: The 2 is an index into the array, not a pin number, and LED_PINS[2] is 5.
---

## Learn

Five LEDs on five pins could be five variables, `LED1_PIN` to `LED5_PIN`, and five copies of every line that touches them. An **array** is the better way: one name for a list of values that sit side by side in memory.

```cpp
const int LED_PINS[] = {3, 4, 5, 6, 7};
```

Each value has an **index**, its place in the list, and counting starts at 0. `LED_PINS[0]` is 3 and `LED_PINS[4]` is 7. Because the index can be a variable, a `for` loop can visit every pin with one line of code inside it:

```cpp
for (int i = 0; i < LED_COUNT; i++) {
  pinMode(LED_PINS[i], OUTPUT);
}
```

The loop starts `i` at 0, runs its body, adds 1 (`i++`), and stops once `i < LED_COUNT` is no longer true, after the body has run for 0, 1, 2, 3 and 4.

A **function** is a named piece of code that `loop()` can call. You have called functions such as `digitalWrite()`, and met small ones of your own, such as `runCommand()` in lesson 05 and `enter()` in lesson 16. Here is how they work. A function can take **parameters**, values the caller hands it in the brackets. `showOnly(int index)` takes one: the index of the LED to light. Everything the chase needs to do at one step lives inside it, so `loop()` reads as one plain sentence: show LED 0, wait, show LED 1, wait.

### The deeper idea

An `int` on the ATmega328P takes 2 bytes, so the five pins take 10 bytes of RAM. `sizeof(LED_PINS)` gives that 10, and dividing by `sizeof(LED_PINS[0])`, the 2 bytes of one value, gives the count, 5. Add a sixth pin to the list and the count follows on its own.

C++ never checks an index while the program runs. `LED_PINS[5]` reads the 2 bytes that happen to sit after the array, and writing there overwrites some other variable. This kind of bug shows up as strange behaviour far from the line that caused it, so keep every loop inside `i < LED_COUNT`.

## Wire

- Pin 3 -> 220 Ohm resistor -> LED 1 long leg (the anode).
- Pin 4 -> 220 Ohm resistor -> LED 2 long leg.
- Pin 5 -> 220 Ohm resistor -> LED 3 long leg.
- Pin 6 -> 220 Ohm resistor -> LED 4 long leg.
- Pin 7 -> 220 Ohm resistor -> LED 5 long leg.
- Every LED short leg (the cathode) -> GND.

### Scene: pinout

Pins 3 to 7 sit side by side on the header, so the LEDs on the breadboard line up in the same order as the array. Pins 0 and 1 are left free because they carry the USB serial link.

Each LED takes (5 V - 2 V) / 220 Ohm = 13.6 mA on paper, about 12 mA on a real board, inside the pin's 20 mA rating. Only one is on at a time, so the board never gives more than that one current. Put each resistor across the middle gap of the breadboard and the LED in the strip below it, so each LED has its own path back to the GND rail.

## Code

```cpp
const int LED_PINS[] = {3, 4, 5, 6, 7};
const int LED_COUNT = sizeof(LED_PINS) / sizeof(LED_PINS[0]);
```

The empty brackets let the compiler count the values for you. `LED_COUNT` works the count out from the array's size, so no loop has a 5 written into it.

```cpp
void showOnly(int index) {
  for (int i = 0; i < LED_COUNT; i++) {
    digitalWrite(LED_PINS[i], i == index ? HIGH : LOW);
  }
}
```

`void` means the function hands nothing back. It visits every LED and turns on only the one whose index matches, so the LED from the step before always goes out.

```cpp
for (int i = 0; i < LED_COUNT; i++) {
  showOnly(i);
  delay(STEP_MS);
}
```

`loop()` walks the index from 0 to 4, giving each LED 200 ms. When the `for` ends, `loop()` starts again and so does the chase.

## Simulate

### Scene: timing (pins: D3 D4 D5 D6 D7, from_ms: 0, to_ms: 1300)

The five pins in the lesson's run, one lane each, in the array's order. Each is high for its 200 ms step, `showOnly(0)` to `showOnly(4)`, and at 1000 ms the chase starts again on pin 3. No two lanes are ever high at once.

Run it and watch the light run from the LED on pin 3 to the one on pin 7, then jump back to the start. Change `STEP_MS` to 50 and run it again to see a fast chase, then try changing the order of the numbers in `LED_PINS` without touching anything else.

The check looks at the pins in the middle of each 200 ms step: the LED whose turn it is must be on, and at most steps a neighbour must be off, including the wrap from pin 7 back to pin 3. The simulator's LEDs take (5 V - 1.8 V) / (25 + 220 + 10) Ohm = 12.5 mA, close to the 12 mA a real board gives, and a little under the 13.6 mA worked out on paper.

## Build

Wire the five LEDs on the breadboard, then flash the lesson to the board. If one LED never lights, turn it round: the long leg goes to the resistor. If two LEDs light together, look for a resistor and LED that share a strip with their neighbour's. If the order is wrong, follow each wire from the pin to its LED and match it to the list in `LED_PINS`.

## Try it

Three changes to the chase. Each keeps the same five LEDs and has its own check.

## Done

You kept five pins in one array, visited them with a `for` loop, and wrote a function that takes a parameter, so a whole step of the chase is one call. Next, interrupts let the board notice a button the moment it is pressed, even while `loop()` is busy with something else.
