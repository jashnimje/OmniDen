---
id: uno-07
track: uno
number: 7
title: A button toggles the LED
plan: 7
board: uno
goal: Make each press of the button on pin 2 switch the LED on pin 9 on or off, by catching the moment it goes down and ignoring the contacts bouncing.
parts:
  - {name: Push button, kind: button}
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: Keep the 220 Ohm resistor in series with the LED. Without it the LED pulls more than the pin's 40 mA limit and the LED or the pin can be damaged.
datasheet: ATmega328P datasheet, the "Electrical Characteristics" chapter, the input low and input high voltages. A bouncing contact crosses between them several times before it settles.
check:
  kind: pin
  run_ms: 3000
  steps:
    - {at_ms: 500, press: btn}
    - {at_ms: 900, release: btn}
    - {at_ms: 1700, press: btn}
    - {at_ms: 2100, release: btn}
  expect:
    - {pin: D9, at_ms: 400, level: low}
    - {pin: D9, at_ms: 700, level: high}
    - {pin: D9, at_ms: 1300, level: high}
    - {pin: D9, from_ms: 400, to_ms: 1600, edges: {min: 1, max: 1}}
    - {pin: D9, at_ms: 1900, level: low}
    - {pin: D9, at_ms: 2600, level: low}
  prompt: Press the button and let go. The LED comes on as you press and stays on. Press again and it goes off. Each press changes it exactly once.
quiz:
  - question: Why does a plain toggle, with no debounce, go wrong on a real button?
    choices:
      - The pull-up is too weak to read the button
      - The contacts bounce, so one press looks like several
      - loop() runs too slowly to see the press
    answer: 1
    why: The metal contacts spring apart and back for a few milliseconds. loop() is fast enough to see every touch, and toggles on each one.
  - question: In this sketch, what is an edge?
    choices:
      - The moment the reading changes from up to down, or back
      - The leg of the button that goes to GND
      - The highest voltage the pin can read
    answer: 0
    why: A level is what the pin reads now. An edge is the change from one level to the other, and a toggle acts once per edge, not for as long as the level lasts.
  - question: Why are ledOn and wasPressed declared outside loop()?
    choices:
      - To save memory
      - So setup() cannot change them
      - So they keep their values from one pass of loop() to the next
    answer: 2
    why: A variable declared inside loop() starts fresh on every pass. Toggling needs to remember what the LED and the button were doing last time.
---

## Learn

In lesson 06 the LED followed the button: on while held, off when let go. A **toggle** is different. Each press flips the LED, and it stays that way after you let go. So the sketch has to remember two things: whether the LED is on, and whether the button was down last time. Remembered values like these are the sketch's **state**.

A toggle must act once per press, not for as long as the button is held. `loop()` runs thousands of times a second, so "if pressed, flip the LED" would flip it thousands of times during one press. The sketch has to catch the **edge**: the one pass of `loop()` where the reading changes from up to down. It does that by keeping the last reading in `wasPressed` and comparing each new one with it.

That still is not enough on a real button. Its contacts are two springy pieces of metal. When they meet, they bounce apart and back several times in a few milliseconds before they stay closed, and they do the same when they part. This is **contact bounce**. To the board, one press looks like several quick presses.

The simulator's button here bounces for 10 ms on every press and release. A press closes the contacts four times before they settle, and letting go closes them three more times. This is the toggle with edge detection and no debounce:

```cpp
bool pressed = digitalRead(BUTTON_PIN) == LOW;
if (pressed && !wasPressed) {
  ledOn = !ledOn;
  digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
}
wasPressed = pressed;
```

Run it on this circuit and each press flips the LED seven times. Four flips while pressing leave the LED where it was, and three more when you let go change it. The LED seems to switch on release instead of on press, and a real button, which bounces a different number of times each press, makes it look random.

**Debouncing** is the fix: when the reading changes, wait until the contacts have settled, then read again and trust only that. This sketch waits 30 ms, three times the simulator's 10 ms of bounce.

### Scene: bounce (bounce_ms: 10, debounce_ms: 30)

The top line is the simulator's button chattering for 10 ms on a press and on a release. The bottom line is the debounced one: it changes once, after the contacts have held still for 30 ms. Drag the debounce below 10 ms and watch the bounces get through.

### Good practice

- Debounce every mechanical contact: a button, a switch, a reed switch. Accept a change only once it has held still for a few milliseconds.
- Act on the change, the moment the button goes down, not on the level, so one press does one thing.

### The deeper idea

The ATmega328P reads a pin as `LOW` below about 1.5 V and `HIGH` above about 3 V. A bouncing contact swings the pin across both of those, so every bounce is a real change to the chip. Most small push buttons settle in 1 to 10 ms, and a worn one can take longer. 20 to 50 ms of debounce covers them, and people do not notice a delay that short.

Waiting with `delay(30)` is the simplest debounce, and it stops the whole sketch for those 30 ms. Exercise 3 times it with `millis()` instead, the number of milliseconds since the board started, so `loop()` can keep doing other work. Lesson 08 covers `millis()` in full. A capacitor across the button can also smooth bounce out in hardware, which the code here does not need.

## Wire

- Pin 2 -> one leg of the button.
- The button's other leg -> GND.
- Pin 9 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode, the flat side of the rim) -> GND.

The same circuit as lesson 06. Pin 2 uses its own pull-up, so the open button reads `HIGH` and a press reads `LOW`, and holding it costs 5 V / 35 kOhm = 0.14 mA. The LED takes (5 V - 2 V) / 220 Ohm = 13.6 mA on paper, about 12 mA on a real board.

## Code

```cpp
bool pressed = digitalRead(BUTTON_PIN) == LOW;
if (pressed == wasPressed) {
  return;
}
```

Nothing changed since last time, so there is nothing to do. `return` ends this pass of `loop()` early, and the next pass starts straight away.

```cpp
delay(DEBOUNCE_MS);
pressed = digitalRead(BUTTON_PIN) == LOW;
if (pressed == wasPressed) {
  return;
}
wasPressed = pressed;
```

The reading changed, but the first change may be a bounce. After 30 ms the contacts have settled, so the second reading is the real one. Only then is it saved as the new `wasPressed`.

```cpp
if (pressed) {
  ledOn = !ledOn;
  digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
}
```

Only the edge from up to down flips the LED. `!ledOn` means "not ledOn", so on becomes off and off becomes on. Letting go is an edge too, and it changes nothing.

## Simulate

Run it, press the button and let go: the LED comes on and stays on. Press again and it goes off. Then paste in the version without debounce from the Learn section and run it: the LED switches when you let go, not when you press. Set the button's `bounce_ms` to 0 in the circuit and that version works, because a perfect button never bounces. Put it back to 10 before you go on.

The check presses at 0.5 s and 1.7 s, holding each press 0.4 s. The LED must be on while the first press is held (0.7 s) and after it (1.3 s), rise exactly once between 0.4 s and 1.6 s, and be off during and after the second press.

### Scene: timing (pins: D2 D9, from_ms: 0, to_ms: 3000)

The whole check: pin 2 drops for each press, and pin 9 goes high at the first press and low at the second. Letting go changes nothing.

### Scene: timing (pins: D2 D9, from_ms: 490, to_ms: 560)

The first press, close up. Pin 2 chatters for its first 10 ms, and pin 9 rises once, about 30 ms after the first change, when the sketch reads again.

## Build

Wire it as in lesson 06 and flash the lesson. Press and let go a few times, quickly and slowly: each press should flip the LED once. If it sometimes does not change, or changes twice, your button bounces for longer than 30 ms. Try `DEBOUNCE_MS` at 50. If the LED is on all the time, turn the button a quarter turn, as in lesson 06.

## Try it

Three changes to the same circuit: count the presses, tell a long press from a short one, and debounce without `delay()`. Each has its own check.

## Done

You turned a level into an edge by remembering the last reading, kept the LED's state between passes of `loop()`, and debounced the button so one press is one toggle. Next, the LED blinks without `delay()`, so the board can do two things at once.
