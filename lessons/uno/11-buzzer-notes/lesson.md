---
id: uno-11
track: uno
number: 11
title: A buzzer beeps and plays notes
plan: 11
board: uno
goal: Tell an active buzzer from a passive one, and play notes and a short tune on a passive piezo buzzer on pin 8 with tone().
parts:
  - {name: Passive piezo buzzer, kind: buzzer}
safety: >-
  Put only a piezo buzzer straight on a pin. A magnetic buzzer is a coil of
  about 16 Ohm and would pull over 100 mA from the pin, and an active buzzer
  can draw 30 mA; both need the transistor from the next lesson. When you test
  a buzzer on the 5V pin to find out which kind it is, keep it to one second.
datasheet: ATmega328P datasheet, section 18 "8-bit Timer/Counter2 with PWM and Asynchronous Operation", the clear timer on compare match mode that tone() uses.
check:
  kind: pin
  run_ms: 2000
  expect:
    - {pin: D8, from_ms: 50, to_ms: 250, hz: {min: 430, max: 450}}
    - {pin: D8, from_ms: 450, to_ms: 650, hz: {min: 544, max: 566}}
    - {pin: D8, from_ms: 850, to_ms: 1050, hz: {min: 649, max: 671}}
    - {pin: D8, from_ms: 1250, to_ms: 1450, hz: {min: 865, max: 895}}
    - {pin: D8, from_ms: 1650, to_ms: 1950, hz: {min: 0, max: 0}}
  prompt: The buzzer plays four rising notes, starting on an A, then rests for a second and plays them again.
quiz:
  - question: You hold a buzzer on 5V and GND for a second and it gives one click. What kind is it?
    choices: [Active, Passive, Broken]
    answer: 1
    why: A passive buzzer moves once when the voltage arrives and once when it goes. Only an active one has its own oscillator to keep sounding on plain DC.
  - question: What does tone(8, 440) do to pin 8?
    choices:
      - Holds it at 4.4 V
      - Switches it on and off 440 times a second until noTone(8)
      - Switches it on and off 440 times, then stops
    answer: 1
    why: tone() makes a square wave at the frequency you give it. Without a duration it keeps going until noTone() stops it.
  - question: The sketch calls tone(8, 440, 300). When does the next line run?
    choices: [At once, After 300 ms, After 440 ms]
    answer: 0
    why: tone() starts a timer and returns. The timer makes the sound and stops it after 300 ms on its own, so the sketch has to wait itself if it wants the note to finish first.
---

## Learn

A **buzzer** turns an electrical signal into sound: something inside pushes the air back and forth, and each push is part of a sound wave. How many pushes a second is the **frequency**, in hertz (Hz), and frequency is what the ear hears as pitch. 440 Hz is the A above middle C, the note an orchestra tunes to.

Buzzers come in two kinds that look almost the same:

- An **active** buzzer has a small oscillator inside. Give it plain DC, 5 V that just stays on, and it beeps at its own fixed pitch, often around 2.3 kHz. `digitalWrite(pin, HIGH)` makes it sound, through a transistor when it draws more than a pin should give. It cannot play a tune.
- A **passive** buzzer has no oscillator. Plain DC moves it once and it clicks. To hear a note, the pin has to switch it on and off at that note's frequency. It can play any note.

To tell them apart, touch the buzzer's legs to 5V and GND for one second, long leg (or the + mark) to 5V. A steady beep means active, a single click means passive. An active one is often sealed with black resin underneath, and a passive one usually shows a green circuit board.

This lesson uses a passive **piezo** buzzer: a thin disc of crystal that bends when a voltage is across it. It takes almost no current, so it can go straight on a pin.

`tone(pin, frequency)` switches the pin on and off at that frequency, as a **square wave**: high for half of each cycle, low for the other half. `noTone(pin)` stops it. `tone(pin, frequency, duration)` stops by itself after `duration` milliseconds.

### The deeper idea

`tone()` runs on Timer2, one of the chip's three hardware timers. It sets the timer to count to a number and flip the pin each time it gets there. For 440 Hz the pin has to flip 880 times a second. With the 16 MHz clock divided by 128, the timer counts 142 steps per flip: 16,000,000 / (2 x 128 x 142) = 440.1 Hz. Because the timer does the work, `tone()` returns straight away and the rest of the sketch keeps running.

Using Timer2 has a cost: while a tone plays, PWM with `analogWrite` on pins 3 and 11 stops working, because those two pins run on the same timer. Only one tone can play at a time, and the lowest note it can make is 31 Hz.

A piezo is loudest near its own **resonant** frequency, usually 2 to 4 kHz. Low notes come out much quieter than high ones.

## Wire

- Pin 8 -> buzzer + (the long leg, or the leg by the + mark).
- Buzzer - -> GND.

`tone()` works on any pin. Pin 8 is a plain digital pin, which leaves the PWM pins free for LEDs. A piezo takes well under 1 mA, so it needs no resistor in the simulator. On a real board, some builders put a 100 Ohm resistor in series to soften the small current spike each time the pin flips. It makes the sound a little quieter.

## Code

```cpp
const unsigned int NOTE_A4 = 440;
const unsigned int NOTE_CS5 = 554;
const unsigned int NOTE_E5 = 659;
const unsigned int NOTE_A5 = 880;
```

Note names as constants make the tune readable. A5 is twice A4's frequency: going up one octave always doubles it.

### Scene: timing (pins: D8, from_ms: 100, to_ms: 110)

10 ms of pin 8 during the first note, A4 at 440 Hz: about four and a half cycles, each high for half the cycle and low for the other half.

### Scene: timing (pins: D8, from_ms: 1300, to_ms: 1310)

10 ms of the last note, A5 at 880 Hz. Twice as many cycles fit in the same time: one octave up.

```cpp
tone(BUZZER_PIN, NOTE_A4, NOTE_MS);
delay(STEP_MS);
```

Starts a 300 ms note and waits 400 ms, so each note has 100 ms of quiet after it and the notes do not blur together. The `delay()` is here on purpose: the tune is the only thing this sketch does. Lesson 08's pattern takes over as soon as it has to do something else at the same time.

```cpp
delay(REST_MS);
```

A one-second rest after the four notes, before the tune plays again.

## Simulate

Run it and listen: four rising notes, A, C sharp, E and the A above, then a rest. Change a number in a note and run again to hear it move. Set the buzzer's type to active in the circuit and run again: it sounds at its own fixed pitch whenever the pin is high, whatever note the sketch asks for.

The check counts how often pin 8 rises in the middle of each note: about 440, 554, 659 and 880 times a second, and not at all during the rest.

## Build

Wire the buzzer, flash the lesson and listen. If every note sounds like the same rough buzz, the buzzer is active: swap it for a passive one. If you hear nothing, turn the buzzer round, then check that pin 8 really goes to its + leg. If it is very quiet, try a higher note: a piezo is loudest at 2 to 4 kHz.

## Try it

Two ways to make more sound from the same buzzer: a siren that does not block, and a tune stored in an array.

## Done

You told an active buzzer from a passive one, played notes with `tone()`, and know it runs on Timer2, so it does not block. Next, a transistor lets the board drive a buzzer far louder than a pin could.
