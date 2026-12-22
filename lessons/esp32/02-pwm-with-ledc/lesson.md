---
id: esp32-02
track: esp32
number: 2
title: PWM with LEDC, at the frequency you pick
plan: 22
board: esp32
goal: Fade an LED with the ESP32's LEDC PWM, choosing its frequency and resolution, and work out which pairs of the two fit.
parts:
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: Keep the 220 Ohm resistor in series with the LED. A 3.3 V pin with no resistor still drives far more current than the LED or the pin is rated for.
datasheet: ESP32 Technical Reference Manual, the "LED PWM Controller (LEDC)" chapter, the parts on timers, the duty cycle and the clock sources.
check:
  kind: pin
  run_ms: 1300
  expect:
    - {pin: IO18, from_ms: 100, to_ms: 300, duty: {min: 0.05, max: 0.35}}
    - {pin: IO18, from_ms: 800, to_ms: 1200, duty: {min: 0.7, max: 1}}
    - {pin: IO18, from_ms: 400, to_ms: 600, hz: {min: 4900, max: 5100}}
  prompt: The LED on IO18 fades up over about a second and back down over the next, over and over, with no flicker you can see.
quiz:
  - question: The LEDC clock is 80 MHz and you want 5 kHz. What is the most resolution you can have?
    choices: [8 bits, 13 bits, 16 bits]
    answer: 1
    why: 80 MHz / 5 kHz = 16000 clock ticks in each period. 2 to the 13 is 8192, which fits, and 2 to the 14 is 16384, which does not.
  - question: With 8 bits of resolution, which duty gives a quarter of the time high?
    choices: [25, 64, 192]
    answer: 1
    why: 8 bits count 0 to 255, so one period is 256 steps. A quarter of 256 is 64.
  - question: Why run a small motor's PWM at 20 kHz rather than 1 kHz?
    choices:
      - The motor turns faster
      - 20 kHz is above hearing, so the motor does not whine
      - The pin gives more current
    answer: 1
    why: A motor's coil hums at its PWM frequency. People hear up to about 20 kHz, so 20 kHz and above is silent, and the average voltage, which sets the speed, is the same.
---

## Learn

On the Uno, `analogWrite` gives PWM at a fixed 490 or 980 Hz with 8 bits of resolution: the pin switches on and off that many times a second, and the duty, 0 to 255, says how much of each period it stays on. Lesson 2 of the Uno track faded an LED that way.

The ESP32 has a PWM block of its own, **LEDC** (named for LED control, though it drives anything). It has 16 **channels**, each an output with its own duty, and 8 **timers** that set the frequency. Two things are yours to choose:

- The **frequency**: how many periods a second. Above about 100 Hz an LED looks steady to the eye, 1 kHz or more keeps it steady on a phone camera too, and 20 kHz or more is above hearing, which matters for a motor or a coil that hums.
- The **resolution**: how many steps the duty has. 8 bits give 256 steps, 10 bits give 1024, and 13 bits give 8192 for the smoothest fade.

### Scene: pwm (duty: 25, hz: 5000, board: esp32)

This is the lesson's 5 kHz: one period every 200 us (microseconds, millionths of a second). At 25 % duty the pin is high for the first 50 us of each one, and the average is 3.3 V x 0.25 = 0.82 V. Slide the duty and watch the high time grow.

The two pull against each other. The timer counts an 80 MHz clock, and each period needs a full count of the steps. At 5 kHz there are 80,000,000 / 5,000 = 16,000 ticks in a period, so the steps must fit in 16,000: 13 bits (8192) do and 14 bits (16,384) do not. In general the most bits is the largest whole number of bits whose steps fit in 80 MHz divided by the frequency. 1 kHz fits 16 bits, 20 kHz fits 11.

In the ESP32 boards package from version 3, one call sets it all up: `ledcAttach(pin, frequency, bits)` picks a free channel, sets its timer and joins it to the pin. It returns false when the pair does not fit. `ledcWrite(pin, duty)` then sets the duty, from 0 to 2 to the power of bits. `analogWrite` still works too, at 1 kHz and 8 bits, for sketches carried over from the Uno.

### Good practice

- Keep the pin, the frequency and the resolution as named constants at the top, so the duty sums and the comments always match the settings.
- Check what `ledcAttach` answers. False means the frequency and resolution do not fit, and the pin stays dark with no other sign.
- Pick the frequency for the load: 1 kHz or more for an LED, 20 kHz or more for a motor or anything that whines, and 50 Hz for a servo.
- Keep PWM outputs off the strapping pins 0, 2, 5, 12 and 15. The free pins from lesson 1 all do PWM.

### The deeper idea

The eye does not see brightness in a straight line: going from duty 10 to 20 looks like a big jump, and 200 to 210 looks like nothing. That is why a fade with even steps seems to rush through the dim end and hang at the bright end. A smoother fade squares the step: `duty = step * step / 255` with `step` going 0 to 255. More resolution helps at the dim end most, where 8 bits have only a few steps to show and 13 bits have many.

Channels share timers in pairs, so two channels on one timer have one frequency. `ledcAttach` looks after that for you and picks a timer with the frequency you asked for or a free one. Running out only happens with more than eight different frequencies at once.

## Wire

- IO18 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.

IO18 is one of the free pins from lesson 1. At full duty the LED takes about 5.7 mA in the simulator, (3.3 V - 1.8 V) / (220 + 33 Ohm) = 5.9 mA on paper.

### Scene: pwm-brightness (duty: 50, hz: 5000, ohms: 220, board: esp32)

At half duty the LED is on half of each 200 us period, so its average current is half the full 5.7 mA, 2.9 mA. Slide the duty to see the average follow.

## Code

```cpp
const int LED_PIN = 18;
const uint32_t PWM_HZ = 5000;
const uint8_t PWM_BITS = 8;
const int MAX_DUTY = (1 << PWM_BITS) - 1;
```

`1 << PWM_BITS` is 2 to the power of 8, 256, so `MAX_DUTY` is 255. Change `PWM_BITS` and the fade still runs end to end.

```cpp
if (!ledcAttach(LED_PIN, PWM_HZ, PWM_BITS)) {
  Serial.println("That frequency and resolution do not fit.");
}
```

One call joins the pin to a channel at 5 kHz with 8 bits, and the sketch says so plainly when it fails.

```cpp
for (int duty = 0; duty <= MAX_DUTY; duty++) {
  ledcWrite(LED_PIN, duty);
  delay(STEP_MS);
}
```

256 steps of 4 ms take 1024 ms, so the fade up lasts about a second, and the loop down mirrors it.

## Simulate

Run it and the LED fades up and down. Open the logic view on IO18 and zoom in: the pin switches 5000 times a second, and the share of each period it spends high grows and shrinks. Then set `PWM_BITS` to 14 and run it again: `ledcAttach` says no, as the sum above says, and the LED stays dark.

### Scene: timing (pins: IO18, from_ms: 250, to_ms: 260)

Ten milliseconds of the check's run, a quarter of a second into the fade up: 50 periods of 200 us, each high about a quarter of the time, as the duty has climbed to about 62 of 255.

The check reads IO18 three times: dim (high less than a third of the time) from 0.1 to 0.3 s, bright (more than 70 %) from 0.8 to 1.2 s near the top of the fade, and 5000 Hz in between.

## Build

Wire the LED and resistor, flash the lesson and open the serial monitor at 115200 baud. It prints the frequency and resolution, then the LED breathes. If it stays dark, check the LED's long leg goes to the resistor, and that the serial monitor does not say the settings do not fit.

## Try it

Three changes to what the PWM drives and how. The second adds a buzzer and the third a second LED, so each has a circuit of its own.

## Done

You set up PWM with a frequency and a resolution of your choosing, worked out which pairs fit the 80 MHz clock, and checked the answer of the call that can fail. Next, the ESP32's analog input, which reads 12 bits over a range you set.
