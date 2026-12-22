---
id: uno-10
track: uno
number: 10
title: A motion sensor lights the LED
plan: 10
board: uno
goal: Read an HC-SR501 motion sensor on pin 2, light the LED on pin 9 while it sees movement, and set its jumper and pots on purpose.
parts:
  - {name: HC-SR501 motion sensor, kind: pir}
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  Read the pin names on the sensor before you power it: lift the white dome
  off and look for VCC, OUT and GND printed beside the pins, because the order
  differs between boards. VCC and GND swapped can destroy the sensor.
datasheet: HC-SR501 datasheet, the parts on the trigger modes, the delay time and block time, and the initialization time.
check:
  kind: serial
  run_ms: 70000
  steps:
    - {at_ms: 61000, set: pir, control: motion, value: true}
    - {at_ms: 62000, set: pir, control: motion, value: false}
  lines: ["Warming up. Keep still for 60 s.", Ready, Motion, Still]
  prompt: Open the serial monitor at 9600 baud and keep out of the sensor's view until it prints Ready. Wave a hand in front of it, then keep still until the LED goes out.
quiz:
  - question: The sensor's output is 3.3 V when it sees motion. Why does the Uno read that as HIGH?
    choices:
      - The Uno counts anything above 3.0 V as HIGH when it runs on 5 V
      - The pin's pull-up adds the missing 1.7 V
      - It does not, the sensor needs a level shifter
    answer: 0
    why: The ATmega328P reads HIGH from 0.6 x its supply, 0.6 x 5 V = 3.0 V, so 3.3 V is HIGH with 0.3 V to spare.
  - question: The jumper is on H and someone keeps walking about. What does the output do?
    choices:
      - It goes high once for the set time, then low even though they are still moving
      - It stays high, and its timer starts again with each new movement
      - It flips high and low with every step
    answer: 1
    why: H is retrigger mode. Each movement restarts the delay, so the output only goes low once the set time passes with no movement at all.
  - question: Why does the sensor give false alarms for the first minute after power on?
    choices:
      - The Uno has not started yet
      - The sensor is still settling on the warmth of the room it sees
      - The time pot is turned too far
    answer: 1
    why: A PIR senses changes in heat, so first it has to learn what still looks like. Until then its output can go high on its own.
---

## Learn

A **PIR** sensor (passive infrared) sees heat. People and animals give off infrared light, which the eye cannot see. The sensor has two small heat-sensing halves side by side. When a warm body moves across its view, one half warms before the other, and that difference is what it reports. It sends nothing out, which is why it is called passive, and a warm body that stays perfectly still fades from its view.

The HC-SR501 is a PIR on a small board with everything it needs. The white dome is a **Fresnel lens**: plastic cut into rings that gather heat from a wide area onto the sensor, up to about 120 degrees across and up to about 7 m away. The board turns what the sensor sees into one clean digital output, `OUT`: 3.3 V while it sees motion, 0 V when it does not. To the Uno that is a button that presses itself.

Four things on the board change how it behaves:

- **Warm-up:** for 30 to 60 s after power on, the sensor learns the room and its output can go high by itself. The sketch waits a full minute before it trusts it.
- **The trigger jumper:** with the jumper on **H** (retrigger), the output stays high while movement goes on, and each movement restarts its timer. On **L** (single trigger), it goes high once for the set time and then low, even if movement goes on. H is what a light wants.
- **The time pot** (often marked Tx): how long the output stays high after the last movement, from about 3 s up to a few minutes. Turn it fully anticlockwise for the shortest time while testing.
- **The sensitivity pot** (often marked Sx): how far away it sees, from about 3 m to about 7 m.

After the output goes low, the sensor ignores everything for about 2.5 s, its **block time**, so a light it switched off does not switch it straight back on.

### The deeper idea

The HC-SR501 takes 4.5 V to 20 V on `VCC`, and a regulator on the board makes its own 3.3 V for the chip, which is why the output is 3.3 V and not 5 V. The Uno, running on 5 V, reads any input above 0.6 x 5 V = 3.0 V as `HIGH` and anything below 0.3 x 5 V = 1.5 V as `LOW`. 3.3 V clears the 3.0 V line by 0.3 V, so it works without any extra parts. A 3.3 V board reads the same output with more margin.

The output drives the pin both high and low, so the pin needs no pull-up: `pinMode(PIR_PIN, INPUT)`.

## Wire

- Sensor `VCC` -> 5V.
- Sensor `GND` -> GND.
- Sensor `OUT` -> pin 2.
- Pin 9 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.

The sensor runs from the board's 5V pin, not from an output pin. It draws well under 1 mA. Any free digital pin would do. Pin 2 is one of the two pins (2 and 3) that can also fire an interrupt, which a later lesson uses.

The LED takes (5 V - 2.0 V) / 220 Ohm = 13.6 mA, inside the pin's 20 mA.

Set the jumper to H and turn the time pot fully anticlockwise before you start, so the LED goes out about 3 s after you stop moving.

## Code

```cpp
pinMode(PIR_PIN, INPUT);
```

The sensor drives its output both ways, so a plain input is right.

```cpp
Serial.println("Warming up. Keep still for 60 s.");
delay(WARM_UP_MS);
Serial.println("Ready");
```

Waiting with `delay()` is fine here: there is nothing else to do until the sensor has settled, and it happens once, in `setup()`.

```cpp
bool motion = digitalRead(PIR_PIN) == HIGH;
digitalWrite(LED_PIN, motion ? HIGH : LOW);
if (motion != wasMotion) {
  Serial.println(motion ? "Motion" : "Still");
  wasMotion = motion;
}
```

The LED follows the sensor, and a line is printed only when it changes, the same pattern as the button in lesson 07. The sensor is active high: `HIGH` means motion.

## Simulate

The sensor sits on the bench with its own controls. Run the simulation and watch the serial monitor: the warm-up line, then `Ready` a minute later, because the simulated sensor also holds its output low for its first minute. Then turn on Motion on the sensor. The LED lights and `Motion` appears. Turn it off, and 3 s later, the time the pot is set to, the output falls, the LED goes out and `Still` appears.

The check does the same: it waits out the warm-up, moves in front of the sensor at 61 s, keeps still from 62 s, and reads the serial port for the warm-up line, `Ready`, `Motion` and `Still`. On the real board you wave a hand instead.

### Scene: timing (pins: D2 D9, from_ms: 60000, to_ms: 67000)

Seconds 60 to 67 of the check. The sensor's output on pin 2 goes high at 61 s, when the motion starts, and stays high until 3 s after it stops at 62 s. Pin 9 follows it, so the LED is on from 61 s to 65 s.

## Build

Wire the sensor and the LED, flash the lesson and open the serial monitor. Keep out of view until it prints `Ready`, then wave a hand. The LED lights and `Motion` appears. Stand still or leave, and about 3 s later it goes out and `Still` appears.

If the LED stays on all the time, the time pot is turned up or something warm is moving in view: a heater, a sunny window, a fan blowing a curtain. Point the sensor at a plain wall. If it never lights, check `OUT` really goes to pin 2 and wait the full minute. If it lights only when you are very close, turn the sensitivity pot clockwise.

## Try it

Three changes, each run on the real sensor. The last one times the pots and the jumper for you.

## Done

You read a sensor that gives its own clean digital output, learned why 3.3 V counts as `HIGH` on a 5 V board, and set the warm-up, the trigger jumper and both pots on purpose. Next, the board makes sound with a buzzer.
