---
id: uno-02
track: uno
number: 2
title: Blink and fade your own LED on pin 9
plan: 2
board: uno
goal: Wire an LED with a 220 Ohm resistor to pin 9, blink it, then fade it up and down with analogWrite.
parts:
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: Always put the 220 Ohm resistor in series with the LED. An LED wired straight from a pin to GND pulls far more than the pin's 40 mA limit, and the LED or the pin can be damaged for good.
datasheet: ATmega328P datasheet, the "16-bit Timer/Counter1 with PWM" chapter, the part on phase correct PWM mode, which is what analogWrite uses on pin 9.
check:
  kind: pin
  run_ms: 4000
  expect:
    - {pin: D9, from_ms: 0, to_ms: 1750, edges: {min: 3, max: 3}}
    - {pin: D9, at_ms: 1350, level: high}
    - {pin: D9, at_ms: 1650, level: low}
    - {pin: D9, from_ms: 1800, to_ms: 2840, duty: {min: 0.4, max: 0.6}}
    - {pin: D9, from_ms: 2000, to_ms: 2800, hz: {min: 450, max: 530}}
    - {pin: D9, at_ms: 3950, level: low}
  prompt: The LED blinks three times, then glows up from dark to full and back down over about two seconds, then starts again.
quiz:
  - question: Which leg of the LED goes toward pin 9, through the resistor?
    choices:
      - The long leg, the anode
      - The short leg, the cathode
      - Either leg, an LED works both ways
    answer: 0
    why: Current flows into an LED at the anode, the long leg, and out at the cathode. The wrong way round it does not light.
  - question: A red LED drops about 2 V. How much current flows with a 220 Ohm resistor on a 5 V pin?
    choices: [About 1.4 mA, About 13.6 mA, About 23 mA]
    answer: 1
    why: The resistor has 5 V - 2 V = 3 V across it, and 3 V / 220 Ohm = 0.0136 A, which is 13.6 mA.
  - question: What does analogWrite(9, 64) do?
    choices:
      - Puts a steady 1.25 V on pin 9
      - Switches pin 9 on about a quarter of the time, very fast
      - Turns the LED on for 64 ms
    answer: 1
    why: analogWrite makes PWM. 64 out of 255 is about 25 %, so the pin is at 5 V for a quarter of each cycle and at 0 V for the rest.
---

## Learn

An **LED** (light-emitting diode) lets current through one way only. Current goes in at the **anode**, the long leg, and out at the **cathode**, the short leg. The cathode side of the LED's plastic rim is also flat. Wired the wrong way round, an LED stays dark and comes to no harm.

An LED does not limit its own current. Once the voltage across a red LED reaches about 2 V, a little more voltage makes a lot more current flow. A pin gives 5 V, so on its own the LED would pull as much as the pin can push, well past the pin's 40 mA limit. A **resistor** in series sets the current instead. The LED takes its 2 V, the resistor gets the other 3 V, and Ohm's law (current = voltage / resistance) gives (5 V - 2 V) / 220 Ohm = 13.6 mA. That is bright, and inside the pin's rated 20 mA.

### Scene: led-resistor (ohms: 220, color: red)

The drawing works the loop out the way the simulator does. The pin's own 25 Ohm lets it sag to about 4.7 V, and the LED takes about 1.9 V, so it reads 12.5 mA, a little under the paper sum. Slide the resistor down and watch the current pass the pin's 20 mA rating.

Fading needs a trick. A digital pin is only ever at 5 V or 0 V. **PWM** (pulse-width modulation) switches the pin on and off hundreds of times a second, too fast for an eye to see, and changes how long it stays on in each cycle. That share of on time is the **duty cycle**. `analogWrite(9, level)` sets it: level 0 is always off, 255 always on, and 64 is about 25 %.

### Scene: pwm-brightness (duty: 25%, hz: 490, ohms: 220)

At 25 % duty the pin is on a quarter of each cycle, so the LED gets a quarter of the light and the eye sees it dim, not flickering. Drag the duty and watch the brightness and the average current follow.

Only some pins can do PWM. They are marked `~` on the board: 3, 5, 6, 9, 10 and 11 on the Uno.

### Good practice

- Every LED gets its own resistor, in series, even when it is only on for a moment.
- The LED's long leg goes towards the pin, the short leg towards GND.

### The deeper idea

The 13.6 mA is the sum on paper. A real pin is not a perfect 5 V: it has about 25 Ohm inside it, so a real board gives (5 V - 2 V) / (220 + 25) Ohm = 12.2 mA. A resistor marked 220 Ohm can be 5 % off, 209 to 231 Ohm, which moves the paper sum from 13.6 mA to anywhere between 3 V / 231 Ohm = 13.0 mA and 3 V / 209 Ohm = 14.4 mA. The simulator's red LED drops 1.8 V at low current, so it reads (5 V - 1.8 V) / (25 + 220 + 10) Ohm = 12.5 mA. All of these are well inside 20 mA.

Pin 9 runs its PWM at about 490 Hz: a cycle of about 2 ms. `analogWrite` does not make a voltage between 0 and 5 V. A meter set to volts shows the average, so 25 % duty reads about 1.25 V on a meter, while the pin itself is only ever at 0 V or 5 V.

## Wire

- Pin 9 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode, the flat side of the rim) -> GND.

Pin 9 is a PWM pin, marked `~`, so it can fade. The resistor can sit on either side of the LED: in series, the same current flows through both. It goes on the pin side here so the wiring reads in the order the current flows.

The LED takes (5 V - 2 V) / 220 Ohm = 13.6 mA on paper, about 12 mA on a real board. A 330 Ohm or 470 Ohm resistor works too: (5 V - 2 V) / 470 Ohm = 6.4 mA, dimmer but still easy to see.

## Code

```cpp
for (int i = 0; i < BLINKS; i++) {
  digitalWrite(LED_PIN, HIGH);
  delay(BLINK_MS);
  digitalWrite(LED_PIN, LOW);
  delay(BLINK_MS);
}
```

Three blinks of 300 ms on and 300 ms off, 1.8 s in all. A `for` loop counts `i` from 0 up to 2 and runs its body once for each.

```cpp
for (int level = 0; level <= 255; level += FADE_STEP) {
  analogWrite(LED_PIN, level);
  delay(FADE_STEP_MS);
}
```

Steps the duty from 0 to 255 in steps of 5. That is 52 levels, each held for 20 ms, so the fade up takes 52 x 20 ms = 1040 ms. The fade down is the same loop run backwards.

`analogWrite(LED_PIN, 0)` and `analogWrite(LED_PIN, 255)` do not use PWM at all: they set the pin fully off or fully on.

## Simulate

Run it and watch the LED: three blinks, then a smooth glow up and down.

### Scene: timing (pins: D9, from_ms: 0, to_ms: 1800)

Pin 9 over the first 1.8 s of the run: three blinks of 300 ms high and 300 ms low.

### Scene: timing (pins: D9, from_ms: 2300, to_ms: 2320)

20 ms in the middle of the fade up. The pin is still only ever high or low, about 10 cycles of 2 ms, each high for about half the cycle at this point of the fade.
 Then set the resistor to 1 Ohm in the circuit and run it again. Now (5 V - 1.8 V) / (25 + 1 + 10) Ohm = 89 mA flows, and the simulator flags the LED and the pin for too much current. Set it back to 220 Ohm before you go on.

The check counts three rising edges on pin 9 in the first 1.75 s, reads the third blink on at 1.35 s and off at 1.65 s, then reads the fade up (1.8 s to 2.84 s). It must be high about half that time, since the levels climb evenly from 0 to 255, and switch at 450 to 530 times a second, which is pin 9's 490 Hz PWM. At 3.95 s, after the fade down, the pin must be low.

## Build

Put the LED's legs in two different columns, so each leg is in a strip of its own, and run the resistor from pin 9's wire to the long leg's strip. Join the short leg to a GND pin. Flash the lesson.

If the LED stays dark, turn it round: the long leg goes toward pin 9. If it blinks but does not fade, check `LED_PIN` in the sketch is still 9: a pin with no `~` can only be fully on or off. If it stays dark the whole time, check the wire is on pin 9, not 8 or 10. If it is very dim, check the resistor's colour bands: 220 Ohm is red, red, brown.

## Try it

Two changes to the fade, on the same circuit. Each has its own check.

## Done

You wired your own LED the right way round, worked out its current with Ohm's law, and faded it with PWM through `analogWrite`. Next, the same LED moves to pin 4, a pin with no PWM, to see what changes.
