---
id: esp32-04
track: esp32
number: 4
title: A touch pin as a button
plan: 24
board: esp32
goal: Read a finger on a touch pin with touchRead, set a threshold from a reading taken at start-up, and toggle an LED with each touch.
parts:
  - {name: Touch pad (a wire end or a coin on a wire), kind: touch_pad}
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
datasheet: ESP32 Technical Reference Manual, the "Touch Sensor" section of the "On-Chip Sensors and Analog Signal Processing" chapter.
check:
  kind: pin
  run_ms: 2000
  steps:
    - {at_ms: 500, set: pad, control: touched, value: true}
    - {at_ms: 800, set: pad, control: touched, value: false}
    - {at_ms: 1300, set: pad, control: touched, value: true}
    - {at_ms: 1600, set: pad, control: touched, value: false}
  expect:
    - {pin: IO23, at_ms: 400, level: low}
    - {pin: IO23, at_ms: 1000, level: high}
    - {pin: IO23, at_ms: 1200, level: high}
    - {pin: IO23, at_ms: 1800, level: low}
  prompt: Keep your hand away while the board starts. Touch the pad and let go, and the LED comes on. Touch it again and it goes off.
quiz:
  - question: On the ESP32, what does touchRead do when a finger touches the pad?
    choices: [It goes up, It goes down, It stays the same]
    answer: 1
    why: A finger adds capacitance, so each charge and discharge of the pad takes longer, and fewer fit in the chip's measuring time. The count it gives drops.
  - question: Why does the sketch take the baseline at start-up instead of using a fixed number such as 40?
    choices:
      - The reading with nothing touching depends on the wire, the pad and the room, so a fixed number suits one build only
      - touchRead needs it before it works
      - It makes the touch faster
    answer: 0
    why: A long wire or a bigger pad reads lower with nothing on it. A threshold worked out from the board's own untouched reading fits whatever is wired.
  - question: The baseline is 70 and the threshold is two thirds of it. A light brush reads 58. Does it count as a touch?
    choices: [Yes, No]
    answer: 1
    why: Two thirds of 70 is 46. 58 is above 46, so the sketch sees no touch. A firm touch reads 12.
---

## Learn

Ten of the ESP32's pins can feel a finger with no button at all. These **touch pins**, T0 to T9, each measure the **capacitance** on the pin: how much charge it takes to bring the pin up to a set voltage. A pad of copper, a coin or the bare end of a wire on the pin has a little. A finger on it adds more, because your body is a large conductor close by.

The chip measures it by charging and discharging the pin over and over for a fixed time and counting how many times it manages. `touchRead(pin)` gives that count. More capacitance means each cycle takes longer, so on the ESP32 **the number drops when touched**. In the simulator an untouched pad reads 70 and a firm touch 12.

The count with nothing touching changes with the length of the wire, the size of the pad and the air, so a sketch that hard-codes a threshold works on one build only. This one reads the pad a few times at start-up, while nobody touches it, and takes that as the **baseline**. A touch is any reading below two thirds of it.

### Scene: touch (touched: yes, threshold: 67)

The pad reads 70 with nothing on it and 12 under a firm finger, from 1 s to 2 s. Two thirds of 70 is 47, so the touch passes the threshold. Slide the threshold down below 17 % and even a firm touch never passes it.

A touch is then handled like a button. The sketch keeps whether the pad was touched last time, and toggles the LED only on the change from not touched to touched, as lesson 7 of the Uno track did for a button.

The touch pins are:

| Touch | GPIO | Notes |
| --- | --- | --- |
| T0 | 4 | free, and used here |
| T1, T2, T3 | 0, 2, 15 | strapping pins |
| T4, T5 | 13, 12 | 12 is a strapping pin |
| T6, T7 | 14, 27 | free |
| T8, T9 | 33, 32 | free |

### Scene: pinout

IO4 (T0) and IO23 are lit. Four of the touch pins, GPIO 0, 2, 12 and 15, are marked as boot pins to leave free.

### Good practice

- Use the touch pins that are not strapping pins: T0, T4, T6, T7, T8 and T9 (GPIO 4, 13, 14, 27, 33 and 32).
- Take the baseline at start-up and set the threshold from it, never as a fixed number.
- Treat a touch like a button: act on the change, not on the level, so one touch is one toggle.
- Keep the wire to a touch pad short and away from other wires. A long wire is part of the pad, and it feels a hand nearby.

### The deeper idea

The touch block can also wake the chip and call a function by itself. `touchAttachInterrupt(T0, onTouch, threshold)` calls `onTouch` the moment the reading drops below `threshold`, with no polling in `loop()`. A touch can also wake the board from deep sleep, one of the wake sources in lesson 11. A pad under a sheet of plastic or glass still works, because the finger only has to be near: the reading drops less, so the threshold sits closer to the baseline.

## Wire

- Touch pad -> IO4 (T0).
- IO23 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.

The pad is any piece of metal on a short wire: a coin taped to the end, a square of copper tape, or the bare end of the jumper itself. Nothing else goes on IO4. A touch pin needs no pull-up and no resistor.

## Code

```cpp
for (int i = 0; i < BASELINE_READS; i++) {
  sum += touchRead(PAD_PIN);
  delay(10);
}
baseline = sum / BASELINE_READS;
threshold = baseline * 2 / 3;
```

Eight readings at start-up, 10 ms apart, averaged into the baseline. Two thirds of 70 is 46 in whole numbers.

```cpp
bool touched = touchRead(PAD_PIN) < threshold;
if (touched && !wasTouched) {
  ledOn = !ledOn;
  digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
}
wasTouched = touched;
```

The LED changes only on the edge, the moment a touch starts. Holding a finger there does nothing more.

## Simulate

Run it. The serial monitor shows `Baseline: 70, threshold: 46`. Turn on Touched on the pad and the LED comes on. Turn it off, then on again, and the LED goes off. Lower the pad's Strength to 0.5, a lighter touch: it reads 41, still under 46, so it counts. At 0.2 it reads 58, a brush that does not.

### Scene: timing (pins: IO23, from_ms: 0, to_ms: 2000)

The check touches the pad twice, at 0.5 s and 1.3 s. IO23 goes high at the first touch and low at the second, and letting go in between changes nothing. The check reads it low at 0.4 s, high at 1.0 and 1.2 s, and low at 1.8 s.

## Build

Wire the pad and the LED, and keep your hands away from the pad while you flash the lesson and the board starts, so the baseline is taken with nothing touching. Open the serial monitor at 115200 baud to see the baseline, then touch the pad.

- If the LED toggles by itself, the threshold is too close to the baseline for your wire: shorten it, or try `baseline / 2`.
- If it never toggles, print `touchRead(PAD_PIN)` in `loop()` and watch what a touch does to it.
- If it toggled while you were still plugging in, press EN to take the baseline again.

## Try it

Three changes to what a touch does. The second adds a second pad, so it has its own circuit.

## Done

You read a finger with `touchRead`, set the threshold from the board's own baseline, and turned each touch into one toggle. Next, the DAC, which makes a real voltage between 0 and 3.3 V where PWM only switches.
