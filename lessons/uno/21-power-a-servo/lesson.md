---
id: uno-21
track: uno
number: 21
title: Power a servo and a motor safely
board: uno
goal: Turn a servo to an angle with the Servo library, and power servos and motors the safe way, from their own supply with a shared ground, a capacitor across the supply and a current budget that adds up.
parts:
  - {name: Small hobby servo, kind: servo}
  - {name: 470 uF capacitor}
  - {name: "Separate 5 V or 6 V supply, such as four AA cells"}
  - {name: Jumper wires}
safety: >-
  A servo or a motor can draw far more current than the Uno's USB supply
  gives, and a stalled one pulls the most. Power it from its own supply,
  join that supply's - to the Uno's GND, and never wire a motor straight to
  a pin. An electrolytic capacitor has a + leg: wired the wrong way round
  across a supply it can burst.
check:
  kind: pin
  run_ms: 3000
  expect:
    - {pin: D9, from_ms: 0, to_ms: 2900, hz: {min: 45, max: 55}}
    - {pin: D9, from_ms: 200, to_ms: 900, duty: {min: 0.065, max: 0.085}}
    - {pin: D9, from_ms: 1200, to_ms: 1900, duty: {min: 0.02, max: 0.035}}
    - {pin: D9, from_ms: 2200, to_ms: 2900, duty: {min: 0.11, max: 0.13}}
  prompt: The arm turns to the middle, then to one end, then to the other, a second apart.
quiz:
  - question: Why does a servo get a supply of its own on the bench?
    choices:
      - It turns faster that way
      - Its current peaks can pull the Uno's 5 V down and make the board reset
      - The Uno's 5V pin is only allowed to power LEDs
    answer: 1
    why: A small servo can draw several hundred milliamps as it starts to move, more when it is stalled, and the USB supply's 500 mA has to feed the Uno too. A dip in the 5 V restarts the chip.
  - question: The servo runs from its own 6 V supply. Which wire must also join that supply to the Uno?
    choices:
      - The servo's + wire, to the Uno's 5V pin
      - A ground wire, from the supply's - to the Uno's GND
      - None, the signal wire is enough
    answer: 1
    why: The signal is a voltage measured from ground, so the servo and the Uno need the same ground to agree on what the pulse is. The two + supplies stay apart.
  - question: How long is the pulse that holds a servo at 90 degrees with the library's defaults?
    choices: [About 0.5 ms, About 1.5 ms, About 20 ms]
    answer: 1
    why: The library sends 544 us for 0 degrees and 2400 us for 180, so 90 degrees is halfway, 1472 us, about 1.5 ms. The pulses come every 20 ms.
---

## Learn

A **servo** is a small motor with a gearbox and its own controller inside. It has three wires: + (usually red), - (brown or black) and the signal (yellow or orange). The signal is a pulse every 20 ms, and its length sets the angle: about 0.5 ms for one end, 1.5 ms for the middle and 2.4 ms for the other end. The `Servo` library makes the pulses for you on any pin, so `arm.write(90)` is all it takes.

### Scene: timing (pins: D9, from_ms: 200, to_ms: 240)

Pin 9 in the lesson's run, 40 ms while the arm sits at 90 degrees. Two pulses, 20 ms apart, each about 1.5 ms long. The length of the pulse is the angle. The gap between pulses does not matter much.

The pin only carries the signal, a few microamps. The power for the motor comes through the + and - wires, and that is where care is needed. A small hobby servo draws about 10 mA standing still, a few hundred milliamps as it starts to move, and more than half an amp when it is stalled against something. A plain DC motor is the same or worse, which is why lesson 12 put a buzzer coil behind a transistor and why a motor always goes through a driver or a transistor, never straight on a pin.

The Uno on USB has a **current budget** of about 500 mA from the computer's port, and the Uno itself takes about 50 mA of it. That leaves 500 - 50 = 450 mA. Add up what everything on the 5 V rail can draw at once: two servos starting together at about 250 mA each want 2 x 250 = 500 mA, more than is left, so the 5 V sags and the chip resets. A sudden reset while a servo moves is the usual sign of this.

### Scene: supply-budget (supply: USB, limit_ma: 500, loads: Uno=50 servo=250, count: 2)

The Uno's 50 mA and two servos starting at 250 mA each add up to 550 mA, 50 mA more than the 500 mA the USB port gives. Slide the count down to one servo and the budget has 200 mA left.

So on the bench a servo or motor gets **its own supply**: four AA cells (about 6 V) or a 5 V adapter that can give an amp or two. Its - joins the Uno's GND, so the signal and the servo share one **ground**, and the two + supplies never touch. A **470 uF capacitor** across the servo supply, close to the servo, + leg to +, covers the short peaks as it starts.

### Good practice

- Every motor, servo and relay coil has a current budget: add up what can run at once and compare it with what the supply gives.
- A separate supply for motors and servos, with its - joined to the Uno's GND: one shared ground, two separate + supplies.
- A capacitor across the supply of anything that draws sudden current: about 470 uF by a servo, 100 nF by every chip.
- Never drive a motor or a coil straight from a pin: a transistor or a driver switches it, and a flyback diode guards the switch.
- Move a servo in small steps when it does not need to be fast, and let go of it with `detach()` when it only has to hold still: both cut the current peaks.
- Pin names as constants, `SERVO_PIN`, so the wiring and the code say the same thing.

### The deeper idea

Inside the servo, a potentiometer on the output shaft tells the controller where the arm is. It compares that with the pulse length and drives the motor until the two agree, which is why a servo pushes back when you turn it by hand, and why a stalled servo keeps drawing its full current. After `detach()` the pulses stop, most servos stop driving, and the arm can be turned freely.

## Wire

- Servo signal (yellow or orange) -> pin 9.
- Servo + (red) -> the + of its own supply, or the Uno's `5V` for one small servo with nothing on its arm.
- Servo - (brown or black) -> the - of its supply, and that - -> the Uno's `GND`.
- 470 uF capacitor across the servo supply, + leg to +, close to the servo.

In the simulator the servo runs from the Uno's `5V`, which is fine for one small servo moving nothing. The library takes one of the chip's timers for its pulses. On the Uno that is timer 1, which also runs the PWM on pins 9 and 10, so `analogWrite` stops working on those two while a servo is attached.

## Code

```cpp
#include <Servo.h>
```

Brings in the library that makes the servo pulses.

```cpp
arm.attach(SERVO_PIN);
arm.write(90);
```

`attach` starts the pulses on pin 9, and `write` sets the angle in degrees, 0 to 180. The arm then holds that angle on its own while the sketch carries on.

## Simulate

Run it and watch the arm turn to the middle, then to 0, then to 180, a second apart, with the serial monitor saying each angle. The check reads pin 9: pulses about 50 times a second, about 7.4 % of the time high at 90 degrees (1472 us of every 20 ms), 2.7 % at 0 (544 us) and 12 % at 180 (2400 us).

### Scene: timing (pins: D9, from_ms: 2200, to_ms: 2240)

The same 40 ms window after `arm.write(180)`. The pulses still come every 20 ms, but each is now 2.4 ms long, and that longer pulse is what sends the arm to the other end.

## Build

Wire the servo to its own supply first and join the two grounds, then the signal to pin 9. Plug the Uno in and flash the lesson. If the Uno resets each time the servo moves, the servo is on the Uno's 5 V and drawing too much: give it its own supply. If the servo jitters, check the ground wire between the two supplies.

## Try it

Two changes that make a servo gentler on its supply.

## Done

You turned a servo with the `Servo` library and learned why motors and servos get their own supply, one shared ground, a capacitor across the supply and a current budget that adds up. Moving in small steps and letting go with `detach()` cut the current peaks. That ends the Uno track for now.
