---
id: uno-18
track: uno
number: 18
title: An interrupt counts every press
board: uno
goal: Count button presses on pin 2 with an interrupt, so no press is missed while loop() is busy, and read the count safely.
parts:
  - {name: Push button, kind: button}
datasheet: ATmega328P datasheet, the "External Interrupts" chapter, the part on the EICRA register and its four sense modes.
check:
  kind: serial
  run_ms: 1800
  steps:
    - {at_ms: 200, press: btn}
    - {at_ms: 300, release: btn}
    - {at_ms: 700, press: btn}
    - {at_ms: 800, release: btn}
    - {at_ms: 1200, press: btn}
    - {at_ms: 1300, release: btn}
  lines: [Press the button., "presses: 1", "presses: 2", "presses: 3"]
  prompt: Open the serial monitor at 9600 baud and press the button three times, slowly. The count goes up by one for each press.
quiz:
  - question: Why is the counter declared volatile?
    choices:
      - It makes the variable faster to read
      - The interrupt routine can change it at any moment, so the compiler must read it from memory every time
      - It keeps its value through a reset
    answer: 1
    why: Without volatile the compiler may keep a copy in a register and never see the change the routine made in memory.
  - question: Which Uno pins can attachInterrupt watch?
    choices: [Every digital pin, Pins 2 and 3, Only pin 13]
    answer: 1
    why: The ATmega328P has two external interrupts, INT0 on pin 2 and INT1 on pin 3.
  - question: Why does loop() copy presses with interrupts off?
    choices:
      - The count is two bytes, and the routine could change it between the two byte reads
      - Serial.print only works with interrupts off
      - It stops the button from bouncing
    answer: 0
    why: The CPU reads one byte at a time, so a press between the two reads can give a number made of half the old count and half the new one.
---

## Learn

Until now `loop()` has asked the button how it is, over and over. That is called **polling**, and it works while `loop()` is quick. Give `loop()` slow work, half a second of it here, and a press that comes and goes inside that half second is never seen.

An **interrupt** turns this round. The chip watches the pin itself, and the moment the pin changes it stops whatever it is doing, runs a short function of yours called the **interrupt routine**, and then carries on exactly where it stopped. `loop()` does not have to be looking.

```cpp
attachInterrupt(digitalPinToInterrupt(2), onPress, FALLING);
```

The Uno has two pins with this power: pin 2 is interrupt 0 (**INT0**) and pin 3 is interrupt 1 (**INT1**). `digitalPinToInterrupt(2)` turns the pin number into the interrupt number. `FALLING` means "when the pin goes from HIGH to LOW", which with `INPUT_PULLUP` is the moment the button goes down. The other choices are `RISING`, `CHANGE` (both ways) and `LOW` (over and over while it is low).

Three rules keep interrupts out of trouble:

1. **Keep the routine short.** While it runs, every other interrupt waits, including the timer one that moves `millis()` on. Count, set a flag, note a time, and leave.
2. **No `Serial.print` in the routine.** At 9600 baud each character takes about 1 ms to send. `print` puts the text in a 64-character send buffer and returns, but once that buffer is full it waits for room, about 1 ms a character. Inside a routine that wait holds every other interrupt back, and `millis()` falls behind. Let `loop()` do the printing.
3. **Mark shared variables `volatile`, and copy them with interrupts off.** More on this below.

### Good practice

- Keep an interrupt routine short: set a flag or count, and leave the printing and the waiting to `loop()`.
- Mark every variable a routine changes as `volatile`, and read a multi-byte one with interrupts paused.

### The deeper idea

The compiler likes to keep a variable in one of the chip's registers while a loop uses it. `volatile` tells it that the value can change behind its back, so every read goes to memory and sees what the routine wrote.

`presses` is an `unsigned int`, two bytes, and the ATmega328P reads memory one byte at a time. Say the count is 255 (low byte 255, high byte 0) and `loop()` reads the low byte. A press lands now and the count becomes 256 (low byte 0, high byte 1). Then `loop()` reads the high byte, 1, and puts together 1 x 256 + 255 = 511, a number the counter never held. `noInterrupts()` holds every interrupt back for the two reads, and `interrupts()` lets them in again. An edge that arrives in between is not lost: the chip sets a flag for it and runs the routine the moment `interrupts()` lets it.

## Wire

- Pin 2 -> one leg of the button.
- The button's other leg -> GND.

Pin 2 is used because it is one of the two interrupt pins. The pin's own pull-up holds it at 5 V while the button is open, so a press is a clean fall from HIGH to LOW. Put the button across the middle gap and use two legs on opposite corners, as in lesson 06.

### Scene: pull (mode: up, ohms: 35k)

The pin's own pull-up, about 35 kOhm inside the chip. Press the button: the pin falls from HIGH to LOW, the FALLING edge the interrupt waits for. Holding it costs 5 V / 35 kOhm = 0.14 mA.

## Code

```cpp
volatile unsigned int presses = 0;

void onPress() {
  presses++;
}
```

The routine takes nothing and returns nothing, as every interrupt routine must. Its whole job is one addition.

```cpp
noInterrupts();
unsigned int count = presses;
interrupts();
```

`loop()` takes a safe copy and works only with the copy afterwards, so the interrupts are off for well under a microsecond.

```cpp
if (count != shown) {
  Serial.print("presses: ");
  Serial.println(count);
  shown = count;
}
delay(BUSY_MS);
```

It prints only when the count moved, then spends half a second busy. A press during that `delay` is still counted, and shows up the next time round.

## Simulate

Run it and press the button a few times, quickly, while the sketch sits in its `delay`. Every press is counted, even though `loop()` looks at the count only twice a second. Then swap the interrupt for polling to see the difference: delete the `attachInterrupt` line, and in `loop()` add `if (digitalRead(BUTTON_PIN) == LOW) presses++;` before the copy. Quick presses go missing.

### Scene: timing (pins: D2, from_ms: 0, to_ms: 1800)

Pin 2 in the check's run. It falls at 200, 700 and 1200 ms, three presses of 100 ms each, and each fall runs `onPress()` at once. `loop()` only looks at the count every 500 ms, when its `delay` ends, so each press shows up on the serial monitor a little later.

The check presses the button three times, each for 100 ms and all of them inside a `delay`, and expects `presses: 1`, `presses: 2` and `presses: 3` in order. The simulated button has clean contacts.

## Build

Wire the button, flash the lesson, and open the serial monitor at 9600 baud. Press slowly, once a second. If nothing counts, check that the button is on pin 2, not pin 1 or 3. If one press counts as two or three, the contacts are **bouncing**: a real button's metal springs make and break contact several times in the first few milliseconds, and an interrupt is fast enough to see every one. Exercise 3 fixes that in the routine.

### Scene: bounce (bounce_ms: 20)

A button that chatters for 20 ms each way, like the one in exercise 3. Every fall in the top lane would run the routine and count a press. A 20 ms wait leaves one press and one release. Slide the wait below 20 ms and watch one press count more than once.

## Try it

Three changes. The second adds a button and the third swaps in a button that bounces, so each has its own circuit.

## Done

You let the chip watch a pin for you with `attachInterrupt`, kept the routine to one line, shared its counter through a `volatile` variable, and copied that counter with interrupts held off. Next, the board's three kinds of memory, and a counter that survives the power going off.
