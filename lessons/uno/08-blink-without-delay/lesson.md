---
id: uno-08
track: uno
number: 8
title: Blink without delay
plan: 8
board: uno
goal: Blink two LEDs at two different rates at once by checking millis() instead of waiting with delay().
parts:
  - {name: Red LED, kind: led}
  - {name: Green LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor, count: 2}
datasheet: ATmega328P datasheet, section 15 "8-bit Timer/Counter0 with PWM", the overflow interrupt that millis() counts.
check:
  kind: pin
  run_ms: 4500
  expect:
    - {pin: D9, from_ms: 250, to_ms: 4250, hz: {min: 0.7, max: 1.3}}
    - {pin: D10, from_ms: 250, to_ms: 4250, hz: {min: 2.2, max: 2.8}}
  prompt: The red LED blinks once a second. The green one blinks about two and a half times a second, and neither waits for the other.
quiz:
  - question: What does delay(1000) do to the rest of loop()?
    choices:
      - Nothing, the rest of loop() keeps running
      - It stops everything for one second
      - It slows loop() down by a thousandth
    answer: 1
    why: delay() waits in place. Until it returns, no other line runs, so a button press or a second LED has to wait.
  - question: Why is the time kept in an unsigned long?
    choices:
      - It is the type millis() returns, and it counts up to about 49.7 days
      - It is faster than an int
      - An int cannot hold a negative time
    answer: 0
    why: millis() returns an unsigned long, 32 bits from 0 to 4294967295 ms. An int is 16 bits on the Uno and runs out after 32.8 seconds.
  - question: millis() has just rolled over from 4294967000 to 200. A task last ran at 4294967000. What is millis() - last?
    choices: [496, A huge number, so the task runs at once, A negative number]
    answer: 0
    why: Unsigned subtraction wraps the same way the counter did, so 200 - 4294967000 comes out as 496, the real time that passed.
---

## Learn

`delay(500)` waits half a second, and while it waits the board does nothing else. One blinking LED does not mind. Two LEDs at two rates, or an LED and a button, do: whichever line is waiting blocks every other line. Code that waits like this is called **blocking**.

The way out is to stop waiting and start checking. `millis()` gives the number of milliseconds since the board started. Each time round `loop()`, ask: has enough time passed since I last toggled this LED? If yes, toggle it and note the time. If no, move on straight away. `loop()` now runs thousands of times a second, and each LED changes only when its own time is up.

```cpp
if (millis() - last >= interval) {
  last = millis();
  // do the task
}
```

This pattern is the base of every sketch that does more than one thing: two LEDs, a button and a buzzer, a sensor read every second while the screen updates.

### Good practice

- Use `millis()` rather than `delay()` for anything that must keep responding: a button, the serial monitor, a sensor.
- Compare a time difference, `millis() - last >= INTERVAL`, never a time against a deadline, so the sketch keeps working when the counter rolls over.

### The deeper idea

`millis()` returns an **unsigned long**: a 32-bit number that is never negative, from 0 to 4,294,967,295. That is 4,294,967,296 ms, about 49.7 days. After that the counter **rolls over**: it goes back to 0 and counts up again. Store times in `unsigned long` too. An `int` on the Uno is only 16 bits and tops out at 32,767 ms, about 33 seconds.

Writing the test as `millis() - last >= interval` keeps working across the roll-over, because unsigned subtraction wraps the same way the counter does. Say `last` is 4,294,967,000 and the counter has rolled over to 200. The real gap is 296 ms to the top plus 200 ms after it, 496 ms, and `200 - 4294967000` in unsigned long arithmetic comes out as exactly 496.

The other way to write it, `millis() >= last + interval`, breaks. With `last` at 4,294,967,000 and a 500 ms interval, `last + interval` wraps to 204. On the very next pass `millis()` is still about 4,294,967,000, which is above 204, so the task fires at once, a full 500 ms early, and keeps firing on every pass until the counter rolls over too. Always subtract, then compare.

`millis()` is counted by Timer0, which overflows every 1.024 ms on a 16 MHz Uno. The interrupt that counts the overflows adds up the extra 0.024 ms and moves the count on by one more now and then, so it stays on time.

## Wire

- Pin 9 -> 220 Ohm resistor -> red LED long leg (the anode).
- Red LED short leg -> GND.
- Pin 10 -> 220 Ohm resistor -> green LED long leg.
- Green LED short leg -> GND.

Any two output pins would work, because nothing here uses PWM. Pins 9 and 10 sit side by side, which keeps the wires short.

A real red LED drops about 2.0 V, so it takes (5 V - 2.0 V) / 220 Ohm = 13.6 mA. A green one drops about 2.2 V: (5 V - 2.2 V) / 220 Ohm = 12.7 mA. Both are under the pin's 20 mA rating, and the two together are 26.4 mA from the chip.

## Code

```cpp
const unsigned long RED_MS = 500;
const unsigned long GREEN_MS = 200;
unsigned long redLast = 0;
```

Each LED has its own interval and its own time it last changed. The red one toggles every 500 ms, so it is on half a second and off half a second: one blink a second. The green one toggles every 200 ms: a full on-off takes 400 ms, which is 2.5 blinks a second.

```cpp
unsigned long now = millis();
if (now - redLast >= RED_MS) {
  redLast = now;
  redOn = !redOn;
  digitalWrite(RED_PIN, redOn ? HIGH : LOW);
}
```

Read the clock once at the top of `loop()`, so both tests use the same time. When the red LED's time is up, note the time, flip its state and write it. The green LED has the same block with its own names. Neither block ever waits.

## Simulate

Run it and watch both LEDs blink at their own rates. Then see what blocking does: add `delay(500);` as the last line of `loop()` and run it again. The green LED slows down to the red one's pace, because its test now only gets a turn once every half second.

The check runs for 4.5 s and counts how often each pin goes high between 0.25 s and 4.25 s: pin 9 should rise about once a second and pin 10 about 2.5 times a second.

### Scene: timing (pins: D9 D10, from_ms: 0, to_ms: 2000)

The first 2 s of the run. Pin 9 changes every 500 ms and pin 10 every 200 ms, each on its own clock, and neither waits for the other.

## Build

Wire both LEDs, flash the lesson and watch them. If one LED never lights, turn it round: the long leg goes to the resistor. If one blinks at the wrong rate, check which pin its resistor is on.

## Try it

Three more tasks on the same loop, each without a single `delay()`. The second one adds a button.

## Done

You replaced waiting with checking, so one `loop()` runs several tasks at their own rates, and you know why times live in `unsigned long` and why the test subtracts first. Next, the board measures a voltage with its analog input.
