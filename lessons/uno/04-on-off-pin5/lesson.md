---
id: uno-04
track: uno
number: 4
title: On and off on pin 5, a PWM pin
plan: 4
board: uno
goal: Drive an LED on pin 5 fully on, at a quarter with analogWrite, and off, and know which Uno pins can do PWM and how fast.
parts:
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: Keep the 220 Ohm resistor in series with the LED. Without it the LED pulls more than the pin's 40 mA limit and the LED or the pin can be damaged.
datasheet: ATmega328P datasheet, the "8-bit Timer/Counter0 with PWM" chapter, the part on fast PWM mode. Pin 5 is OC0B, one of timer 0's two outputs.
check:
  kind: pin
  run_ms: 3000
  expect:
    - {pin: D5, at_ms: 500, level: high}
    - {pin: D5, from_ms: 1100, to_ms: 1900, duty: {min: 0.2, max: 0.3}}
    - {pin: D5, from_ms: 1100, to_ms: 1900, hz: {min: 900, max: 1060}}
    - {pin: D5, at_ms: 2500, level: low}
  prompt: The LED is full for one second, dim for one second, then off for one second, and the serial monitor at 9600 baud prints Full, Quarter and Off.
quiz:
  - question: Which Uno pins can fade an LED with analogWrite?
    choices:
      - 2, 4, 7 and 8
      - 3, 5, 6, 9, 10 and 11
      - All of 0 to 13
    answer: 1
    why: Those six are wired to a timer output inside the chip, and they are the ones marked ~ on the board.
  - question: About how fast does analogWrite switch pin 5 on and off?
    choices: [About 490 times a second, About 980 times a second, About 16 million times a second]
    answer: 1
    why: Pins 5 and 6 run on timer 0 in fast PWM mode, 16 MHz / 64 / 256 = 977 Hz. The other PWM pins run at about 490 Hz.
  - question: About what share of the time is pin 5 high after analogWrite(5, 64)?
    choices: [About 25 %, About 6 %, About 64 %]
    answer: 0
    why: The level runs from 0 to 255, so 64 is 64 / 255, about a quarter of the time.
---

## Learn

Pin 5 has a `~` next to its number on the board. That mark means the pin can make **PWM** (pulse-width modulation): it switches between 5 V and 0 V very fast, and the share of each cycle it spends at 5 V, the **duty cycle**, sets how bright the LED looks. On the Uno the PWM pins are 3, 5, 6, 9, 10 and 11.

`digitalWrite(5, HIGH)` and `digitalWrite(5, LOW)` work on pin 5 exactly as they did on pin 4. `analogWrite(5, level)` is what pin 4 could not do: `analogWrite(5, 64)` keeps the pin high 64 / 255 of the time, about 25 %, and the LED glows at about a quarter of its full light.

### Scene: pwm (duty: 25%, hz: 977)

Three cycles of pin 5 at `analogWrite(5, 64)`. One cycle lasts about 1 ms, and the pin is high for the first quarter of it. A meter would read the average, about 1.25 V. Drag the duty to see the high time grow.

Not every PWM pin runs at the same speed. Pins 5 and 6 switch about 980 times a second, and pins 3, 9, 10 and 11 about 490 times a second. An LED looks the same at either speed, because both are far too fast for an eye to see. The speed matters later, for a buzzer or a motor.

### The deeper idea

PWM comes from the chip's three **timers**, counters that tick with the 16 MHz clock. Timer 0 drives pins 6 and 5, timer 1 drives pins 9 and 10, and timer 2 drives pins 11 and 3. The board's core library sets every timer to tick once every 64 clock cycles and count to 255. Timer 0 counts up and starts again (fast PWM): 16,000,000 / 64 / 256 = 977 Hz. Timers 1 and 2 count up and then back down (phase correct PWM), which takes twice as long: 16,000,000 / 64 / 510 = 490 Hz.

Timer 0 also keeps time for `millis()` and `delay()`, which is why the core runs it in the faster mode, and why changing timer 0's settings breaks `delay()`.

`digitalWrite` on a PWM pin first turns the timer's output off, then sets the level. That is why the sketch can go from `analogWrite` back to a plain full on or off with `digitalWrite`.

## Wire

- Pin 5 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode, the flat side of the rim) -> GND.

The circuit from lesson 03 with the wire moved from pin 4 to pin 5, which has a `~`. The current at full on is (5 V - 2 V) / 220 Ohm = 13.6 mA on paper, about 12 mA on a real board. At 25 % duty the LED gets that current a quarter of the time, so it averages about 3 mA.

## Code

```cpp
digitalWrite(LED_PIN, HIGH);
delay(STEP_MS);
```

Full on for one second, the same as on pin 4.

```cpp
analogWrite(LED_PIN, QUARTER);
delay(STEP_MS);
```

`QUARTER` is 64. From here the timer switches pin 5 by itself, about 980 times a second, while `delay` waits. No code has to run for the PWM to keep going.

```cpp
digitalWrite(LED_PIN, LOW);
```

Stops the PWM and puts the pin at 0 V.

## Simulate

Run it. The LED is full, then dim, then off, one second each, and the serial panel prints `Full`, `Quarter` and `Off`.

### Scene: timing (pins: D5, from_ms: 1500, to_ms: 1510)

10 ms of the quarter step from the run itself: about 10 short pulses, each high a quarter of its cycle. This is what the check measures.
 Try `QUARTER` at 10 and at 200 and watch the dim step change.

The check reads pin 5 high at 0.5 s and low at 2.5 s. In the quarter step, from 1.1 s to 1.9 s, the pin must be high 20 % to 30 % of the time and switch 900 to 1060 times a second, which is timer 0's 977 Hz. A 16 MHz Uno or Nano is within a fraction of a percent of that.

## Build

Move the wire from pin 4 to pin 5 and flash the lesson. The dim step should look steady, with no flicker. If the LED stays dark the whole time, check the wire is on pin 5. If it goes straight from full to off with no dim step, `LED_PIN` in the sketch names a pin with no `~`: set it back to 5. Open the serial monitor at 9600 baud to match each step to its line.

## Try it

One change moves the LED to a pin with a different PWM speed, and one shows three levels. Each has its own check.

## Done

You used a PWM pin both as a plain on and off pin and with `analogWrite`, and learned that pins 5 and 6 switch at about 980 Hz while 3, 9, 10 and 11 switch at about 490 Hz. Next, you control the LED by typing commands into the serial monitor.
