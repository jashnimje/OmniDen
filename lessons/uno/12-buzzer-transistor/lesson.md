---
id: uno-12
track: uno
number: 12
title: Drive a buzzer through a transistor
plan: 12
board: uno
goal: Switch a magnetic buzzer from pin 8 through an NPN transistor with a 1 kOhm base resistor and a flyback diode, so the pin carries only a few milliamps.
parts:
  - {name: NPN transistor (PN2222A or 2N2222), kind: npn_transistor}
  - {name: Magnetic buzzer, kind: buzzer}
  - {name: 1 kOhm resistor, kind: resistor}
  - {name: 1N4148 diode, kind: diode}
safety: >-
  Never wire a magnetic buzzer, a siren, a motor or a relay coil straight to a
  pin: it can pull well over the pin's 40 mA limit and destroy that pin or the
  chip. Fit the flyback diode before you power the buzzer, stripe toward the
  supply; the wrong way round it is a short from the supply to GND whenever
  the transistor is on. A 12 V siren needs its own 12 V supply, and its
  negative joined to the Uno's GND, never to a board pin.
datasheet: PN2222A datasheet, the absolute maximum ratings (collector current and collector-emitter voltage) and the DC current gain (hFE) table.
check:
  kind: serial
  lines: ["Buzzer on pin 8, through the transistor.", Beep, Beep]
  prompt: Open the serial monitor at 9600 baud. A loud beep sounds once a second, and each one prints Beep.
quiz:
  - question: Pin 8 goes high. How much current flows into the base through the 1 kOhm resistor?
    choices: [About 4.3 mA, About 5 mA, About 0.7 mA]
    answer: 0
    why: The base sits about 0.7 V above the emitter, so the resistor has 5 - 0.7 = 4.3 V across it, and 4.3 V / 1000 Ohm = 4.3 mA.
  - question: What is the flyback diode for?
    choices:
      - It makes the buzzer louder
      - It gives the coil's current a path when the transistor turns off, so no voltage spike hits the transistor
      - It stops current from flowing backwards into the pin
    answer: 1
    why: A coil keeps its current flowing for a moment after it is switched off. With no path it makes a spike of tens of volts. The diode lets that current circle back to 5 V harmlessly.
  - question: Which way round does the flyback diode go?
    choices:
      - Stripe (cathode) to the supply, other end to the collector
      - Stripe to the collector, other end to the supply
      - Either way, a diode works both ways
    answer: 0
    why: While the buzzer is on, the diode must block, so its stripe faces the supply. Only the reverse kick from the coil turns it on.
---

## Learn

A pin can give 20 mA, 40 mA at the very most. Many loads want more. A **magnetic buzzer** is a small coil of about 16 Ohm that pulls a metal disc back and forth, and it is much louder than a piezo. Straight on a pin, with the pin's own resistance of about 25 Ohm in the way, it would try to pull 5 V / (25 Ohm + 16 Ohm) = 122 mA, three times the absolute limit. A 12 V siren needs both more current and a voltage the pin cannot give at all.

The answer is a **transistor** used as a switch. An NPN transistor has three legs:

- **Collector (C):** where the load's current comes in.
- **Emitter (E):** where it leaves, to GND.
- **Base (B):** the control. A small current into the base lets a much larger current flow from collector to emitter.

The ratio between them is the transistor's **gain**, called hFE, around 100 for a PN2222A. The pin now only feeds the base. The buzzer's current comes from the 5V pin, which the board's regulator or the USB port supplies, through the transistor to GND, and never passes through the pin.

The base needs a **base resistor**. The base behaves like a diode to the emitter: once it is about 0.7 V above GND, it takes as much current as it is given, so without a resistor the pin would be shorted to GND through the base. With 1 kOhm, the current is (5 V - 0.7 V) / 1000 Ohm = 4.3 mA, well inside the pin's 20 mA.

### Scene: transistor (base: 1k, load: 16)

The drawing has this lesson's 1 kOhm base resistor and the buzzer's 16 Ohm coil. Turn the pin off and watch the load current drop to zero. Turn it on again: the pin gives only the base current, 4.2 mA here because the pin's own 25 Ohm takes about 0.1 V, and the coil's 282 mA comes from the 5 V supply.

A coil adds one more problem. Current in a coil does not like to stop. When the transistor switches off, the coil pushes its current on for a moment, and with nowhere to go it raises the collector to tens of volts, beyond the 40 V a PN2222A can take. A **flyback diode** across the coil gives that current a path back round to 5 V. Its stripe (the cathode) faces the supply, so while the buzzer is on the diode blocks and does nothing. Only the kick at switch-off passes through it, and the collector never goes more than about 0.7 V above 5 V.

### Good practice

- Never drive a coil, a motor or a magnetic buzzer straight from a pin: a transistor switches it.
- A flyback diode across every coil, stripe towards the supply.
- Feel the transistor after a minute of running, with the board unplugged first: warm is fine, too hot to touch means a wiring fault.

### The deeper idea

A transistor used as a switch should be fully on, **saturated**, so it drops only about 0.2 V and stays cool. With a gain of 100, 4.3 mA could in theory pass 430 mA, but gain falls at high current and varies from part to part, so designers give the base a tenth to a twentieth of the load current. 4.3 mA covers a load up to about 85 mA. A small magnetic buzzer playing a tone near its resonance draws far less than its 16 Ohm suggests, often about 30 mA, because the coil resists the fast on-off changes, so 4.3 mA suits it. A heavier load, such as a 300 mA siren, would want 15 to 30 mA by that rule, more than a pin should give. A 470 Ohm base resistor gives (5 V - 0.7 V) / 470 Ohm = 9.1 mA, still inside the pin's rating but only a thirty-third of 300 mA. That works because a PN2222A's gain stays above 40 at that current, so check the gain table before you rely on it.

Check the transistor's own limits too. A PN2222A takes up to 600 mA on its collector and 40 V across it. A BC547 takes only 100 mA, which is enough for this buzzer and too little for a siren. Saturated at 300 mA, a PN2222A turns 0.2 V x 0.3 A = 60 mW into heat, a tenth of what its small package can lose.

A 12 V siren is wired the same way with three changes: its + goes to the 12 V supply instead of 5V, the diode's stripe goes to 12 V, and the 12 V supply's negative joins the Uno's GND so the base current has a way home. An active siren sounds on plain DC, so the sketch uses `digitalWrite` instead of `tone()`.

## Wire

- Pin 8 -> 1 kOhm resistor -> transistor base.
- Transistor emitter -> GND.
- 5V -> buzzer +.
- Buzzer - -> transistor collector.
- 1N4148 diode across the buzzer: stripe (cathode) -> 5V, other end -> the collector.

Find the legs in the transistor's datasheet before wiring, because they differ: a PN2222A held with its flat face toward you and legs down is E, B, C from left to right, and a BC547 is C, B, E. A 10 kOhm resistor from the base to GND is a good extra: it holds the transistor off while the pin floats during a reset or an upload.

The 1N4148 is a fast diode, which matters here because a tone switches the coil thousands of times a second. A 1N4007 is fine for a relay, which switches far less often.

## Code

```cpp
tone(BUZZER_PIN, BEEP_HZ, BEEP_MS);
```

The code is lesson 11's: the pin makes the square wave and the transistor copies it onto the buzzer at a much higher current. 2700 Hz sits near a small magnetic buzzer's resonance, where it is loudest.

### Scene: timing (pins: D8, from_ms: 195, to_ms: 205)

Pin 8 in the lesson's own run, 10 ms around the end of the first beep. Each period of a 2700 Hz tone lasts 1 / 2700 = 0.37 ms. At 200 ms the beep ends and the pin stays low.

```cpp
Serial.println("Beep");
delay(BEEP_MS + GAP_MS);
```

Prints a line for each beep, then waits for the beep and the gap after it, one beep a second.

## Simulate

The circuit has every part: pin 8 drives the transistor's base through the 1 kOhm resistor, the buzzer sits between 5V and the collector, and the flyback diode lies across the buzzer. Run it and tap the transistor: while the pin is high its base takes about 4.3 mA and it is saturated, fully on, with about 0.5 V from collector to emitter. The simulator treats the coil as its plain 16 Ohm, so it shows the worst case, about 4.5 V / 16 Ohm = 280 mA, far more than a real buzzer on a tone draws. The pin's own current stays near 4.3 mA, well under its 20 mA rating.

To see why the transistor is needed, move the buzzer's - leg to GND and its + leg to pin 8 in the circuit: the simulator flags a coil straight on a pin. Take the base resistor out and join pin 8 to the base directly, and it flags the pin's current instead.

The check reads the serial port for the start line and two `Beep` lines.

## Build

Wire it with the board unplugged, check the diode's stripe faces 5V, then plug in and flash the lesson. It should be much louder than lesson 11's piezo.

If there is no sound, the transistor is probably the wrong way round: look up its legs again. If the transistor gets hot, the diode is probably backwards, which joins 5V to GND through the transistor whenever it is on: unplug at once. If it is quiet, try a `BEEP_HZ` between 2000 and 4000 to find your buzzer's loudest note.

## Try it

Two changes: an alarm sounded from the serial monitor, and an active buzzer that only needs on and off.

## Done

You switched a load the pin could never carry with an NPN transistor, worked out its base current, and protected it from the coil's kick with a flyback diode. Next, text on a 16x2 screen over I2C.
