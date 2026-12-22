---
id: foundations-08
track: foundations
number: 8
title: Mains safety rules
board: uno
goal: Explain why mains electricity can kill, using Ohm's law on the body, and keep the four rules before any project comes near it.
parts: []
safety: >-
  Mains electricity (230 V, or 120 V in some countries) can kill through a
  single touch, and it starts fires. Nothing in these lessons is connected to
  mains, and nothing should be until the capstone stage, with every one of
  the four rules below kept. Never open a mains plug, socket, appliance or
  power supply to practise on. All the measuring here is on the Uno's 5 V.
check:
  kind: manual
  prompt: >-
    Read the four rules and the sums behind them. Tick this when you will
    keep all four: nothing on mains until the capstone stage, every relay
    build proved on a 12 V load first, an enclosure, a fuse and rated wire for
    any mains build, and a check by an electrician before it is switched on.
quiz:
  - question: What does the harm in an electric shock?
    choices:
      - The voltage alone, whatever current flows
      - The current through the body, which the voltage drives
      - Only the heat of the wire
    answer: 1
    why: Current through the body's nerves and heart does the harm. A higher voltage drives more current through the same body, by Ohm's law.
  - question: Why is dry skin no protection at 230 V?
    choices:
      - At mains voltage the skin's outer layer breaks down, leaving about 1 to 2 kOhm, so 115 to 230 mA flows
      - Dry skin makes the current larger
      - Dry skin is protection; only wet skin is a problem
    answer: 0
    why: Dry skin only holds at low voltages. At 230 V it breaks through in moments, and 230 V / 2000 Ohm = 115 mA is still far past the 30 mA at which the heart is at risk.
  - question: Why prove a relay build on a 12 V load first?
    choices:
      - Relays only work on 12 V
      - A wiring mistake at 12 V does no harm to you, and the same mistake on mains can kill
      - 12 V makes the relay click louder
    answer: 1
    why: At 12 V the skin is not broken through and only about a milliamp can flow, so mistakes are cheap. Fix them there, then the mains build changes only the load.
---

## Learn

**Mains** is the supply in the wall sockets: 230 V in most of the world, 120 V in some countries. It is AC (alternating current), so it swings from plus to minus and back 50 or 60 times a second. It can deliver far more current than a body can survive, and the sockets' fuses and breakers are there to protect the wiring from fire, not you.

What hurts is **current through the body**. These are the rough effects of a mains current flowing from hand to hand or hand to foot for a second or so:

- about 0.5 mA: just felt as a tingle
- about 10 mA: the muscles clamp, and you may not be able to let go
- about 30 mA: breathing becomes hard, and the heart is at risk; this is why a safety switch (an RCD) trips at 30 mA
- above about 50 to 100 mA: the heart can lose its rhythm (fibrillation) and stop pumping

The voltage drives that current through the body's resistance, by Ohm's law. Inside, the body is salty water, about 500 to 1000 Ohm from hand to hand. Nearly all the resistance is in the dry outer layer of skin. At 5 V or 12 V that layer holds, and a dry hand-to-hand path is many kOhm: 12 V / 10000 Ohm = 1.2 mA, barely felt. That is why 12 V is the voltage to prove a build on.

### Scene: ohms-law (volts: 12, ohms: 10k)

The resistor stands for a dry hand-to-hand path at 12 V. Slide R down to 1k, a wet or cut hand, and the current climbs tenfold at the same voltage. Mains pushes about twenty times harder again, past what this drawing goes to.

At mains voltage the skin's outer layer breaks down within moments, and sweat, a wet hand, a cut or a firm grip on metal lower it further. What is left is about 1 to 2 kOhm: 230 V / 2000 Ohm = 115 mA and 230 V / 1000 Ohm = 230 mA. Even at 120 V that is 60 to 120 mA. Every one of those is at least twice the 30 mA at which the heart is at risk, and most are past the 50 to 100 mA that can stop it. **Dry skin is not protection.**

Mains also does not need you to touch two wires. One of its wires is joined to the earth at the supply, so touching only the live wire, while standing on a floor, closes the loop through you and the ground under your feet.

### The deeper idea

Shock is one danger. Fire is the other. A mains load such as a heater draws several amps, and a loose screw terminal or a wire too thin for the current heats up by I x I x R until it melts its insulation. That is what a **fuse** is for: a thin link that melts first when the current is too high, before the wiring does. **Rated wire** is wire whose insulation and thickness are made for the voltage and the current. An **enclosure** is a closed, non-conducting box that keeps fingers, tools and loose wires away from anything live.

The rating printed on a relay, such as 10 A at 250 V AC, is for its contacts only. It says nothing about the board it is soldered on, the gaps between the tracks, or your wiring. A part rated for mains does not make a build safe for mains.

The four rules:

1. Nothing touches mains until the capstone stage.
2. Prove every relay build on a 12 V load first.
3. A mains build needs a proper enclosure, a fuse and rated wire.
4. An electrician checks it before it is switched on.

### Scene: mains-safety

The same four rules, as what never to do. The drawing has nothing to slide and no voltage to set, because nothing in this track is ever wired to mains.

## Wire

Nothing is wired. The board is alone, on USB, and the sketch prints the rules. No step in this lesson connects anything to mains, and none should.

## Code

```cpp
Serial.println("Rule 1: nothing touches mains until the capstone stage.");
```

`setup()` prints the four rules once. Press the reset button to print them again.

```cpp
void loop() {
}
```

Nothing to repeat, so `loop()` is empty.

## Simulate

Run it and open the serial monitor: the four rules appear. The simulator has no mains and never will. This lesson's check is manual: tick it with `omni learn done` when you have read the rules and will keep them.

## Build

Flash the sketch and open the serial monitor at 9600 baud. Read each rule as it appears. Then look at the relay module from the kit: find the contact rating printed on the relay, and the screw terminals marked COM, NO and NC, where a load would go.

### Scene: relay (volts: 5, on: yes, diode: yes)

The coil is the module's 5 V side: its current makes a magnet that pulls the contact closed. The contact joins COM to NO, and it is the only part the printed rating covers. For now and until the capstone stage, the only load those terminals see is a 12 V or 5 V one.

## Try it

Two exercises on 5 V, each with a resistor that stands in for a body, wet and then dry, so the sums are measured not imagined.

## Done

You learned that current through the body does the harm, that mains drives a deadly current even through dry skin, and the four rules that keep every build off mains until it can be done properly. Next, the last Foundations lesson: how to build and check any circuit well, before the Uno track starts on code.
