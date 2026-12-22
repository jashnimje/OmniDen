---
id: uno-03
track: uno
number: 3
title: On and off on pin 4
plan: 3
board: uno
goal: Switch an LED on pin 4 on and off, and know why pin 4 cannot fade it the way pin 9 can.
parts:
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: Keep the 220 Ohm resistor in series with the LED. Without it the LED pulls more than the pin's 40 mA limit and the LED or the pin can be damaged.
datasheet: ATmega328P datasheet, "Pin Configurations" and "Alternate Functions of Port D". Pin 4 is PD4, and none of its other jobs is a timer output, so no hardware can make PWM on it.
check:
  kind: pin
  run_ms: 3000
  expect:
    - {pin: D4, at_ms: 500, level: high}
    - {pin: D4, from_ms: 100, to_ms: 900, duty: {min: 0.99, max: 1.0}}
    - {pin: D4, at_ms: 1500, level: low}
    - {pin: D4, at_ms: 2500, level: high}
  prompt: The LED is on for one second and off for one second, and the serial monitor at 9600 baud prints LED on and LED off in turn.
quiz:
  - question: On the Uno, what does analogWrite(4, 100) do?
    choices:
      - Lights the LED at about 40 % brightness
      - Leaves pin 4 LOW, so the LED is off
      - Puts pin 4 HIGH, so the LED is fully on
    answer: 1
    why: Pin 4 has no PWM, so the core writes LOW for any level below 128 and HIGH for 128 and up.
  - question: Which of these Uno pins can fade an LED with analogWrite?
    choices: [Pin 4, Pin 7, Pin 9]
    answer: 2
    why: Pin 9 is marked ~ because a timer can drive it. Pins 4 and 7 have no timer output.
  - question: Why can pin 4 not make PWM?
    choices:
      - No timer's output is wired to it inside the chip
      - It is an input-only pin
      - The serial port uses it
    answer: 0
    why: PWM comes from the chip's timers, and each timer output is wired to one fixed pin. None goes to pin 4. It is still a full input and output pin, and the serial port uses pins 0 and 1.
---

## Learn

Every numbered pin on the Uno can be a digital output: `digitalWrite` puts it at 5 V or 0 V. Only six of them, the ones marked `~` (3, 5, 6, 9, 10, 11), can also make **PWM**, the fast on and off switching that fades an LED. The rest, such as pin 4, are **digital-only**: fully on or fully off, nothing in between.

### Scene: pinout (pins: D4)

Pin 4 is the lit one. It has no `~` beside its number on the board, so it has no PWM.

The LED from lesson 02 moves to pin 4 here. `digitalWrite(4, HIGH)` lights it and `digitalWrite(4, LOW)` puts it out, the same as on pin 9.

`analogWrite` still compiles on pin 4, and it does not fade. The board's core library checks whether the pin has a timer behind it. Pin 4 has none, so the core rounds: a level below 128 writes `LOW`, and 128 and up writes `HIGH`. So `analogWrite(4, 100)` leaves the LED off, and `analogWrite(4, 200)` turns it fully on. No error, no warning, just the wrong brightness, which is why it pays to know which pins are which.

Pins 0 and 1 are digital-only too, and they carry the USB serial link. Leave them free while you use the serial monitor.

### The deeper idea

PWM on the Uno comes from three **timers**, counters inside the ATmega328P that tick along with the clock. Each timer has two outputs, and each output is wired to one fixed pin: timer 0 to pins 6 and 5, timer 1 to pins 9 and 10, timer 2 to pins 11 and 3. The timer flips its pin by itself, with no code running, which is why PWM costs the program nothing. Pin 4 (PD4 on the chip) has no timer output, so the only way to fade it would be code that switches it on and off by hand, again and again, with nothing else running.

The core's choice is in its source: when `analogWrite` gets a pin with no timer, it does `if (val < 128) digitalWrite(pin, LOW); else digitalWrite(pin, HIGH);`.

## Wire

- Pin 4 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode, the flat side of the rim) -> GND.

This is the lesson 02 circuit with one wire moved from pin 9 to pin 4. Pin 4 is picked because it has no `~`. The current is the same as before: (5 V - 2 V) / 220 Ohm = 13.6 mA on paper, about 12 mA on a real board once the pin's own 25 Ohm is counted, and 12.5 mA in the simulator.

## Code

```cpp
const int LED_PIN = 4;  // no ~ on the board: on or off, no PWM
```

The pin number lives in one place, so moving the LED to another pin is a one-line change.

```cpp
digitalWrite(LED_PIN, HIGH);
Serial.println("LED on");
delay(ON_MS);
```

5 V on pin 4 for one second, with a line on the serial monitor so you can match what you see to what the code did. The off half is the same with `LOW`.

## Simulate

Run it. The LED is on for a second, off for a second, and the serial panel prints `LED on` and `LED off` in turn.

### Scene: timing (pins: D4, from_ms: 0, to_ms: 3000)

Pin 4 over the check's 3 s: one flat second high, one flat second low, then high again. Nothing switches inside the on time.
 Then change one `digitalWrite(LED_PIN, HIGH)` to `analogWrite(LED_PIN, 100)` and run it again: the LED never lights. Change 100 to 200 and it is fully on, not dim.

The check reads pin 4 at 0.5 s (high), 1.5 s (low) and 2.5 s (high again), and checks the pin stays high the whole time from 0.1 s to 0.9 s, with no PWM switching hidden in the on time.

## Build

Move the wire from pin 9 to pin 4 and flash the lesson. The LED blinks once every two seconds. If it does not light, check the wire is in pin 4 and the LED's long leg goes toward the resistor. Open the serial monitor at 9600 baud to see the lines.

## Try it

One change tries to fade on pin 4, and one adds a second LED. Each has its own check.

## Done

You used a digital-only pin, and saw that `analogWrite` on a pin with no timer gives only off (below 128) or on (128 and up). Next, the LED moves to pin 5, a PWM pin, to compare.
