---
id: foundations-02
track: foundations
number: 2
title: Which breadboard holes are joined
board: uno
goal: Build a loop on the breadboard using its strips and rails, and say which holes are joined before plugging anything in.
parts:
  - {name: 330 Ohm resistor, kind: resistor}
  - {name: Red LED, kind: led}
  - {name: Breadboard}
  - {name: Jumper wires}
  - {name: Multimeter}
safety: >-
  The current reading puts the meter's red lead in the mA socket, where the
  meter is nearly a plain wire. Never touch the probes straight across 5V
  and GND in that mode: it is a short circuit that blows the meter's fuse.
  Move the red lead back to the V socket after every current reading.
check:
  kind: meter
  run_ms: 1000
  measure: current_ma
  through: led1
  min: 7.5
  max: 11
  prompt: >-
    Set the meter to DC mA, red lead in the mA socket. Take out the wire from
    the LED's short leg strip to the GND rail and put the meter in its place.
    The LED lights. Read the current.
quiz:
  - question: A resistor leg is in hole c12. Which hole is joined to it?
    choices: [c13, a12, h12]
    answer: 1
    why: a12 to e12 are one strip of five holes. c13 has another number, so it is in another strip, and h12 is across the centre channel.
  - question: Why does a chip or a button go across the centre channel?
    choices:
      - The channel holds the part steady
      - The channel keeps its legs in different strips, so they are not joined
      - The channel is the only place that carries 5 V
    answer: 1
    why: Nothing joins across the channel, so a10 to e10 and f10 to j10 are two strips, and each leg gets a strip of its own.
  - question: Both legs of an LED are in the same strip. What does the meter read across the LED?
    choices: [About 0 V, About 2 V, About 5 V]
    answer: 0
    why: The strip's metal clip joins the two legs, and two points on one piece of metal have no voltage between them.
---
## Learn

A **breadboard** holds parts and joins them without solder. Under the plastic are strips of springy metal, and every hole over one strip is joined to every other hole on it. Knowing which holes share a strip is the whole skill.

Every hole has a letter and a number. The five holes with the same number on one side of the board, such as a10, b10, c10, d10 and e10, sit over one strip, so they are one wire. Many guides call this a row of five. f10 to j10 are another strip of five. Hole a11 has another number, so it is in another strip and is not joined to a10.

Down the middle runs the **centre channel**, a groove with no metal across it. Nothing joins across it: e10 and f10 sit either side of it and are not joined. A part whose legs must not touch, such as a chip or a button, straddles the channel so each leg gets its own strip.

### Scene: breadboard (size: half, hole: a10)

Hole a10 lights its strip: a10 to e10, and nothing past the channel. Pick f10 and the other strip of five lights instead, f10 to j10.

Along the two long edges run the **rails**: long strips marked + and -, usually with a red line by the + rail and a blue line by the - rail. Each rail runs the length of the board. One wire from the Uno's `5V` to a + rail, and one from `GND` to a - rail, give every part on the board a supply within reach.

On many full-size boards each rail is **split** in the middle: the two halves are separate strips, and a gap in the red or blue line often marks the place.

### Scene: breadboard (size: full, rails: split, hole: w5)

Hole w5 is on a rail of a full-size board, and the lit holes stop at the gap half way down. Switch the rails to continuous to see a board whose rails run end to end. Before you trust a new board, check with the meter's continuity setting whether the two ends of a rail beep, and if they do not, bridge the split with a short wire.

A **short circuit** is a path with almost no resistance. When one strip of five holds both legs of a part, the current takes the strip instead of the part, and the part is shorted out.

### Good practice

- Red + rail for the supply, blue - rail for ground, every time, so a glance tells you which is which.
- One rail pair per supply. Keep 3.3 V and 5 V on separate rail pairs, and label them on a strip of tape, so a 3.3 V part never lands on 5 V by mistake.
- Join the top and bottom - rails with a short wire, so every part shares one ground.
- Power the rails only from the board's `5V` or `3V3` pin and a `GND` pin, never from a signal pin.
- Wire colours: red for power, black or blue for ground, any other colour for signals.
- Short wires that lie flat and go round parts, not over them, so you can see every hole and pull a part out without pulling a wire.
- A chip straddles the centre channel, one row of pins on each side.
- Trim resistor and LED legs so they sit low, and push every leg in fully: a leg that only touches the top of a hole connects some of the time.
- The LED's long leg is +, the anode, and goes towards the supply. The short leg, by the flat side of the rim, goes towards ground.
- Unplug the board before you move a wire, and plug it back in only once the wiring matches the plan.

### The deeper idea

A strip is one node: every point on it is at the same voltage, because the metal between them has almost no resistance. A meter between two holes of one strip reads 0 V, whatever is plugged in. That gives a quick way to read any breadboard: list the strips that hold a leg, and each strip is one net of the circuit, the same nets the circuit file in this lesson lists.

## Wire

- `5V` -> the + rail, and `GND` -> the - rail.
- + rail -> e10, by a short wire into the a10 to e10 strip.
- 330 Ohm resistor from e10 to i10, across the centre channel.
- LED long leg in h10 (the same strip as the resistor's right leg), short leg in h11.
- The f11 to j11 strip -> the - rail.

Each pair of parts that must be joined shares a strip, and each pair that must not be joined is on different strips. The current is the same as in the last lesson: (5 V - 2 V) / 330 Ohm = 9.1 mA on a real board.

## Code

```cpp
Serial.println("Five holes in a strip are one wire. The middle gap is not.");
```

The sketch prints one line. The LED is lit by the `5V` pin, so it lights with any sketch, or none.

## Simulate

Run it and find each strip in the drawing. The resistor's left leg shares the a10 to e10 strip with the wire from the + rail. Its right leg and the LED's long leg share the f10 to j10 strip. The LED's short leg is alone in the f11 to j11 strip with the wire to the - rail. The LED lights, at about 9.4 mA in the simulator.

The check reads the meter's current through the LED and wants 7.5 to 11 mA. A real board reads about 9.1 mA.

## Build

Build it exactly hole for hole, with the Uno unplugged, then plug it in. If the LED stays dark:

- Look at the LED's legs: are they in two holes with different numbers? Both in one strip of five shorts the LED out.
- Is the resistor across the channel, or are both its legs on the same side, in one strip?
- Is the LED the right way round, long leg towards the resistor?
- On a full-size board, is the rail split in the middle?

With the power off, the meter's continuity setting beeps between two holes that are joined. Use it to learn a new breadboard before trusting it: try two holes in one strip (beep), then either side of the channel (silence), then both ends of each rail.

## Try it

Three changes to the layout. The first is the most common breadboard mistake, and the third is the most common surprise on a full-size board, so both are worth seeing on purpose.

## Done

You learned that each strip of five holes is one wire, that nothing joins across the centre channel, and that the rails carry the supply along the board, split in the middle on many full-size boards. A strip that joins both legs of a part shorts it out. You also have the habits that keep a breadboard readable: red and blue rails, one pair per supply, a shared ground, flat wires and seated legs. Next, Ohm's law, and the Uno measures the current itself.
